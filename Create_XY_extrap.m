%% Create_XY_extrap.m - Extrapolációs tanító és szimulációs adatsor előállítása

% --- 1. Adatsorok kiválasztása ("standard" vagy "unstable") ---
if ~exist('train_type', 'var') || strlength(string(train_type)) == 0
    train_type = "standard";
end
if ~exist('sim_type', 'var') || strlength(string(sim_type)) == 0
    sim_type = "standard";
end

% --- 2. Szűrési korlátok |YawRate| [rad/s] alapján ---
T1 = 0.20;   % [T1, inf) eltávolítva a tanító adatokból
S1 = 0.70;   % [S1, inf) eltávolítva a szimulációs adatokból (abs(S1) > abs(T1))

assert(T1 > 0 && S1 > T1, 'Hibás korlátok: abs(S1) > abs(T1) > 0 szükséges!');

% Simulink domain-vizualizáló Constant blokkokkal való kompatibilitás (a < T1)
T2    = 1e6;
T_max = T1;

% --- 3. Betöltés és garantált szétválasztás ---
ds_tr  = unpack_dataset(train_type);
ds_sim = unpack_dataset(sim_type);

if strcmp(ds_tr.file, ds_sim.file)
    N_half = floor(size(ds_tr.X, 1) / 2);
    X_tr_cand  = ds_tr.X(1:N_half, :);
    Y_tr_cand  = ds_tr.Y(1:N_half, :);
    yr_tr_cand = abs(ds_tr.YawRate(1:N_half));

    X_sim_cand  = ds_tr.X(N_half+1:end, :);
    Y_sim_cand  = ds_tr.Y(N_half+1:end, :);
    yr_sim_cand = abs(ds_tr.YawRate(N_half+1:end));
else
    X_tr_cand  = ds_tr.X;   Y_tr_cand  = ds_tr.Y;   yr_tr_cand  = abs(ds_tr.YawRate);
    X_sim_cand = ds_sim.X;  Y_sim_cand = ds_sim.Y;  yr_sim_cand = abs(ds_sim.YawRate);
end

% --- 4. Extrapolációs szűrés ---
keep_train = (yr_tr_cand < T1);
keep_sim   = (yr_sim_cand < S1);

X_train = X_tr_cand(keep_train, :);
Y_train = Y_tr_cand(keep_train, :);

X_test  = X_sim_cand(keep_sim, :);
Y_test  = Y_sim_cand(keep_sim, :);

assert(size(X_train, 1) >= 512, 'Túl kevés tanítóminta maradt (%d < 512)! Növeld a T1 korlátot.', size(X_train, 1));
assert(~isempty(X_test), 'Nem maradt szimulációs minta az S1 szűrés után!');

N_test    = size(X_test, 1);
t_sim     = (0:0.01:(N_test - 1)*0.01)';
T_sim_end = t_sim(end);

X_sim = [t_sim, X_test];
Y_sim = [t_sim, Y_test];

% Simulink Selector3 bemeneti szélesség szinkronizálása az X_test méretéhez (YawRate = 6. elem)
slx_dir  = fileparts(mfilename('fullpath'));
if isempty(slx_dir), slx_dir = pwd; end
slx_file = fullfile(slx_dir, 'car_net_sim.slx');
if isfile(slx_file)
    if bdIsLoaded('car_net_sim') && ~strcmpi(get_param('car_net_sim', 'FileName'), slx_file)
        close_system('car_net_sim', 0);
    end
    if ~bdIsLoaded('car_net_sim')
        load_system(slx_file);
    end
    req_width = num2str(size(X_test, 2));
    if ~strcmp(get_param('car_net_sim/Selector3', 'InputPortWidth'), req_width)
        set_param('car_net_sim/Selector3', 'InputPortWidth', req_width, 'Indices', '6');
        save_system('car_net_sim', slx_file);
        clear mex; %#ok<CLMEX>
    end
end

exp_mode      = "extrap";
case_tag      = sprintf('%s_%s_%s', exp_mode, ds_tr.label, ds_sim.label);
case_subtitle = sprintf('Extrapoláció | Tanítás: %s -> Szimuláció: %s (|YawRate| < %.2f -> %.2f rad/s)', ...
    ds_tr.label, ds_sim.label, T1, S1);

fprintf('[EXTRAP | %s] Train: %d minta | Sim: %d minta (ebből extrapoláció: %d, T_sim_end = %.2f s)\n', ...
    case_tag, size(X_train,1), N_test, sum(yr_sim_cand(keep_sim) >= T1), T_sim_end);
