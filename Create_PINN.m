%% Create_PINN.m - Physics-Informed Neural Network Tanítása (KNOWN és UNKNOWN esetek)
%
% Bemenetek (8): [vy, vx, ay, ax, SteerAngle, YawRate, YawAcc, az]
% Kimenetek (4): [FyFL, FyFR, FyRL, FyRR]
% Hálózat struktúra: 8 -> 16 -> 16 -> 16 -> 4
% Mentett modellek:
%   PHYSICS_TYPE = 0 -> trained_din_PINN_v3_KNOWN.mat
%   PHYSICS_TYPE = 1 -> trained_din_PINN_v3_UNKNOWN.mat

fprintf('====================================================\n');
fprintf('  CarMaker PINN Tanítása (KNOWN & UNKNOWN)\n');
fprintf('====================================================\n');

use_gpu = canUseGPU();
if use_gpu
    gpu_info = gpuDevice();
    fprintf('--> GPU gyorsítás AKTÍV: %s (Compute Capability: %s)\n', ...
        gpu_info.Name, gpu_info.ComputeCapability);
else
    fprintf('--> GPU nem elérhető, CPU feldolgozás fut.\n');
end

run('physics_params.m');

if size(X_train, 1) > size(X_train, 2)
    X_tr_raw = X_train';
else
    X_tr_raw = X_train;
end

if size(Y_train, 1) > size(Y_train, 2)
    Y_tr_raw = Y_train';
else
    Y_tr_raw = Y_train;
end

num_features = size(X_tr_raw, 1);
num_targets  = size(Y_tr_raw, 1);
N_samples    = size(X_tr_raw, 2);

assert(num_features == 8, 'Create_PINN: X_train nem 8 bemenettel rendelkezik! Futtasd le előbb a Create_XY_interp.m vagy Create_XY_extrap.m szkriptet.');
assert(num_targets == 4,  'Create_PINN: Y_train nem 4 kimenettel rendelkezik!');

%% Tanítási hiperparaméterek
batch_size  = 512;
num_epochs  = 200;
learn_rate  = 0.002;
delta_norm  = 1.0;
lambda_dyn  = 1.0;
lambda_tire = 0.2;

physics_types = [0, 1];
mode_labels   = {'KNOWN', 'UNKNOWN'};
elapsed_times = zeros(1, 2);

%% Izolált tanítás mindkét PHYSICS_TYPE értékre
for m_idx = 1:numel(physics_types)
    p_type    = physics_types(m_idx);
    mode_name = mode_labels{m_idx};
    save_name = sprintf('trained_din_PINN_v3_%s.mat', mode_name);

    % Teljes izoláció a két futás között (GPU memória és cache törlése)
    if use_gpu
        reset(gpuDevice());
    end

    fprintf('\n----------------------------------------------------\n');
    fprintf('  [%d/2] %s modell tanítása (PHYSICS_TYPE = %d)\n', m_idx, mode_name, p_type);
    fprintf('----------------------------------------------------\n');

    t_start = tic;

    % 1. Saját példány az adatokból és statisztikákból
    X_tr = X_tr_raw;
    Y_tr = Y_tr_raw;

    mu_in = mean(X_tr, 2)';
    sigma_in = std(X_tr, 0, 2)';
    sigma_in(sigma_in < 1e-6) = 1e-4;

    mu_out = mean(Y_tr, 2);
    sigma_out = std(Y_tr, 0, 2);
    sigma_out(sigma_out < 1e-6) = 1.0;

    Y_tr_norm = (Y_tr - mu_out) ./ sigma_out;

    % 2. Fizikai gumimodell (Fy_din) számítása az adott PHYSICS_TYPE szerint
    params_cur = params;
    params_cur.PHYSICS_TYPE = p_type;
    Fy_din = physics_model(X_tr(2,:), X_tr(4,:), X_tr(1,:), X_tr(3,:), X_tr(6,:), X_tr(5,:), params_cur);
    Fy_din_norm = (Fy_din - mu_out) ./ sigma_out;

    if p_type == 0
        Fy_din_known = Fy_din;
    else
        Fy_din_unknown = Fy_din;
    end

    params_loss = rmfield(params_cur, 'p_fit');

    % 3. Adatok átvitele az eszközre és saját JIT fordítás
    if use_gpu
        X_all       = gpuArray(single(X_tr));
        Y_all       = gpuArray(single(Y_tr_norm));
        Fy_din_all  = gpuArray(single(Fy_din_norm));
        mu_out_dev  = gpuArray(single(mu_out));
        sigma_out_dev = gpuArray(single(sigma_out));
    else
        X_all       = single(X_tr);
        Y_all       = single(Y_tr_norm);
        Fy_din_all  = single(Fy_din_norm);
        mu_out_dev  = single(mu_out);
        sigma_out_dev = single(sigma_out);
    end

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

    accLossFun = dlaccelerate(@pinnLoss);

    avgGrad = [];
    avgSqGrad = [];
    num_batches = floor(N_samples / batch_size);

    % 4. Tanító ciklus (200 epoch)
    for epoch = 1:num_epochs
        perm = randperm(N_samples);
        epoch_loss      = 0;
        epoch_data_loss = 0;
        epoch_dyn_loss  = 0;
        epoch_tire_loss = 0;

        for b = 1:num_batches
            idx = perm((b-1)*batch_size + 1 : b*batch_size);

            X_batch      = dlarray(X_all(:, idx), 'CB');
            Y_batch      = dlarray(Y_all(:, idx), 'CB');
            Fy_din_batch = dlarray(Fy_din_all(:, idx), 'CB');

            [loss, loss_data, loss_dyn, loss_t, gradients] = dlfeval(accLossFun, ...
                net, X_batch, Y_batch, Fy_din_batch, mu_out_dev, sigma_out_dev, ...
                params_loss, delta_norm, lambda_dyn, lambda_tire);

            iteration = (epoch-1)*num_batches + b;
            [net, avgGrad, avgSqGrad] = adamupdate(net, gradients, avgGrad, avgSqGrad, ...
                iteration, learn_rate);

            epoch_loss      = epoch_loss      + double(extractdata(loss));
            epoch_data_loss = epoch_data_loss + double(extractdata(loss_data));
            epoch_dyn_loss  = epoch_dyn_loss  + double(extractdata(loss_dyn));
            epoch_tire_loss = epoch_tire_loss + double(extractdata(loss_t));
        end

        if mod(epoch, 20) == 0 || epoch == 1
            fprintf('       Epoch %3d/%d | L_tot: %.4e | L_data: %.4e | L_dyn: %.4e | L_tire: %.4e\n', ...
                epoch, num_epochs, epoch_loss / num_batches, epoch_data_loss / num_batches, ...
                epoch_dyn_loss / num_batches, epoch_tire_loss / num_batches);
        end
    end

    net_cpu = dlupdate(@gather, net);

    % 5. Visszaskálázás Newtonra
    w_idx = find(strcmp(net_cpu.Learnables.Parameter, 'Weights'), 1, 'last');
    b_idx = find(strcmp(net_cpu.Learnables.Parameter, 'Bias'), 1, 'last');

    net_cpu.Learnables.Value{w_idx} = single(sigma_out) .* net_cpu.Learnables.Value{w_idx};
    net_cpu.Learnables.Value{b_idx} = single(sigma_out) .* net_cpu.Learnables.Value{b_idx} + single(mu_out);

    if use_gpu
        wait(gpuDevice());
    end
    elapsed_times(m_idx) = toc(t_start);

    save_net = net_cpu;
    save(save_name, 'save_net');
    fprintf('     [+] Mentve: %s (Izolált futási idő: %.2f s)\n', save_name, elapsed_times(m_idx));
end

t_train_PINN_k = elapsed_times(1);
t_train_PINN_u = elapsed_times(2);


%% --- PINN Veszteségfüggvény (Data + Dinamikai + Gumi Loss) ---
function [loss, loss_data, loss_dyn, loss_t, gradients] = pinnLoss( ...
        net, X_batch, Y_batch, Fy_din_batch, mu_out, sigma_out, ...
        params_loss, delta, lambda_dyn, lambda_tire)

    Y_pred_norm = forward(net, X_batch);

    abs_err = abs(Y_pred_norm - Y_batch);
    step_loss = (abs_err <= delta) .* (0.5 * abs_err.^2) + ...
                (abs_err > delta) .* (delta * abs_err - 0.5 * delta^2);
    loss_data = mean(step_loss, "all");

    Fy_pred = stripdims(Y_pred_norm) .* sigma_out + mu_out;
    X_raw   = stripdims(X_batch);

    Err = physics_loss(X_raw(2,:), X_raw(3,:), X_raw(6,:), X_raw(7,:), X_raw(5,:), Fy_pred, params_loss);
    loss_dyn = mean(Err, "all");

    loss_t = tire_loss(Y_pred_norm, Fy_din_batch, delta);

    loss = loss_data + lambda_dyn * loss_dyn + lambda_tire * loss_t;
    gradients = dlgradient(loss, net.Learnables);
end
