clear; clc;

num_runs = 3; % Ismétlések száma (állítsd 1-re egyszeri gyors futtatáshoz)

% Adat-előkészítés választása (egyszer fut le a ciklus előtt):
% run("Create_XY_interp.m");
run("Create_XY_extrap.m");

perf_history = nan(3, 3, num_runs); % [t; RMSE; NRMSE] x [net, PINN_k, PINN_u] x num_runs

for run_idx = 1:num_runs
    fprintf('\n####################################################\n');
    fprintf('  FUTTATÁS %d / %d (%s)\n', run_idx, num_runs, case_tag);
    fprintf('####################################################\n');

    run("Create_Net.m");
    run("physics_params.m");
    run("Create_PINN.m");

    out = sim("car_net_sim.slx");

    export_plots = (run_idx == num_runs);
    run("evaluate_results.m");
end
