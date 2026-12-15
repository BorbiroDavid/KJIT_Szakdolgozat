%% Create_Net.m - Deep Neural Network Multi-Step Horizont Tanítása (CarMaker Adatok)
%
% Bemenetek (8): [vy, vx, ay, ax, SteerAngle, YawRate, YawAcc, az]
% Kimenetek (4): [FyFL, FyFR, FyRL, FyRR]
% Hálózat struktúra: 8 -> 16  -> 16 -> 16 -> 4
% Beépített Target Scaling (Simulink kompatibilis Newton kimenet)
% Mentett modellek: 
     % trained_din_PINN_v3.mat

fprintf('====================================================\n');
fprintf('  CarMaker Deep Neural Network Tanítása (-> 16 -> 16 -> 16 ->)\n');
fprintf('====================================================\n');

%% 1. Hardveres környezet ellenőrzése (GPU detektálás)
use_gpu = canUseGPU();
if use_gpu
    gpu_info = gpuDevice();
    fprintf('--> GPU gyorsítás AKTÍV: %s (Compute Capability: %s)\n', ...
        gpu_info.Name, gpu_info.ComputeCapability);
else
    fprintf('--> GPU nem elérhető, CPU többmagos feldolgozás fut.\n');
end

%% 2. Adatok formázása [Features x Samples] formátumra
if size(X_train, 1) > size(X_train, 2)
    X_tr = X_train';
else
    X_tr = X_train;
end

if size(Y_train, 1) > size(Y_train, 2)
    Y_tr = Y_train';
else
    Y_tr = Y_train;
end

X_te = X_test;
Y_te = Y_test;

num_features = size(X_tr, 1);
num_targets  = size(Y_tr, 1);
N_samples    = size(X_tr, 2);

assert(num_features == 8, 'Create_Net: X_train nem 8 bemenettel rendelkezik! Futtasd le előbb a Create_XY_interp.m vagy Create_XY_extrap.m szkriptet.');
assert(num_targets == 4,   'Create_Net: Y_train nem 4 kimenettel rendelkezik!');

%% 3. Bemeneti ÉS Kimeneti Statisztikák (Z-score Normalizáció)
% Bemeneti statisztikák (8 bemenet)
mu_in = mean(X_tr, 2)';            % [1 x 8]
sigma_in = std(X_tr, 0, 2)';       % [1 x 8]
sigma_in(sigma_in < 1e-6) = 1e-4;  % Zéróosztás elleni védelem

% Kimeneti statisztikák (Target Scaling a fizikai tartomány kezeléséhez)
mu_out = mean(Y_tr, 2);            % [4 x 1] Newton
sigma_out = std(Y_tr, 0, 2);       % [4 x 1] Newton
sigma_out(sigma_out < 1e-6) = 1.0;

% Célváltozók normalizálása a stabil, gyors tanításhoz
Y_tr_norm = (Y_tr - mu_out) ./ sigma_out;


%% 4. Tanítási paraméterek

batch_size = 512;             % Kötegméret
num_epochs = 200;             % Korszakok száma

learn_rate = 0.002;           % Adam tanulási ráta
delta_norm = 1.0;             % Huber loss delta a normalizált térben

fprintf('--> Beállítások: Bemenetek: %d | Batch: %d | Epochs: %d\n', ...
    num_features, batch_size, num_epochs);
test_eval_results = struct();

% Egyszer fordítjuk a függvényt, hogy a sokszori meghívás is gyors maradjon
accLossFun = dlaccelerate(@vectorizedHuberLoss);

%% 5. Hálózatok betanítása

save_name = sprintf('trained_din_v3.mat');

% Adatok átvitele a GPU-ra
if use_gpu
    X_all = gpuArray(single(X_tr));
    Y_all = gpuArray(single(Y_tr_norm));
else
    X_all = single(X_tr);
    Y_all = single(Y_tr_norm);
end

% Hálózati architektúra definiálása
layers = [
    featureInputLayer(num_features, 'Normalization', 'zscore', 'Mean', mu_in, 'StandardDeviation', sigma_in)
    fullyConnectedLayer(16)
    leakyReluLayer(0.1)
    fullyConnectedLayer(16)
    leakyReluLayer(0.1)
    fullyConnectedLayer(16)
    leakyReluLayer(0.1)
    fullyConnectedLayer(num_targets)
];
net = dlnetwork(layers);

% Adam optimalizáló állapotai
avgGrad = [];
avgSqGrad = [];
num_batches = floor(N_samples / batch_size);
t_start = tic;

for epoch = 1:num_epochs
    perm = randperm(N_samples);
    epoch_loss = 0;
    
    for b = 1:num_batches
        idx = perm((b-1)*batch_size + 1 : b*batch_size);
        
        % Vektorizált köteg kinyerése: [Features x (Batch*H)]
        X_batch_slice = X_all(:, idx, :);
        Y_batch_slice = Y_all(:, idx, :);
        
        X_batch_flat = dlarray(reshape(X_batch_slice, num_features, []), 'CB');
        Y_batch_flat = dlarray(reshape(Y_batch_slice, num_targets, []),  'CB');
        
        % Gradiens és loss számítás a már lefordított függvénnyel
        [loss, gradients] = dlfeval(accLossFun, net, X_batch_flat, Y_batch_flat, delta_norm);
        
        % Súlyok frissítése Adam algoritmussal
        iteration = (epoch-1)*num_batches + b;
        [net, avgGrad, avgSqGrad] = adamupdate(net, gradients, avgGrad, avgSqGrad, ...
            iteration, learn_rate);
        
        epoch_loss = epoch_loss + double(extractdata(loss));
    end
    
    avg_epoch_loss = epoch_loss / num_batches;
    if mod(epoch, 20) == 0 || epoch == 1
        fprintf('       Epoch %3d/%d | Átlagos Normalizált Huber Loss: %.4e\n', ...
            epoch, num_epochs, avg_epoch_loss);
    end
end

if use_gpu
    wait(gpuDevice());
end
elapsed = toc(t_start);
t_train_net = elapsed;
    
% Modell visszahozatala CPU-ra
net_cpu = dlupdate(@gather, net);
    
    %% 6. Visszaskálázás
w_idx = find(strcmp(net_cpu.Learnables.Parameter, 'Weights'), 1, 'last');
b_idx = find(strcmp(net_cpu.Learnables.Parameter, 'Bias'), 1, 'last');

net_cpu.Learnables.Value{w_idx} = single(sigma_out) .* net_cpu.Learnables.Value{w_idx};
net_cpu.Learnables.Value{b_idx} = single(sigma_out) .* net_cpu.Learnables.Value{b_idx} + single(mu_out);

save_net = net_cpu;
save(save_name, 'save_net');
fprintf('     [+] Sikeresen betanítva és visszaskálázva: %s (Időtartam: %.2f s)\n', save_name, elapsed);

fprintf('\n====================================================\n');
fprintf('  A tanítás befejeződött!\n');
fprintf('====================================================\n');


%% --- Teljesen Vektorizált Huber Veszteségfüggvény ---
function [loss, gradients] = vectorizedHuberLoss(net, X_flat, Y_flat, delta)
    Y_pred = forward(net, X_flat);
    abs_err = abs(Y_pred - Y_flat);
    step_loss = (abs_err <= delta) .* (0.5 * abs_err.^2) + ...
                (abs_err > delta) .* (delta * abs_err - 0.5 * delta^2);
    loss = mean(step_loss, "all");
    gradients = dlgradient(loss, net.Learnables);
end
