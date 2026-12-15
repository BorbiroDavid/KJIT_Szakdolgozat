%% evaluate_interp_thesis.m
% Önálló utófeldolgozó és ábrageneráló szkript a szakdolgozat Interpoláció (6.) fejezetéhez.
% Nem módosítja a meglévő tanító szkripteket és nem igényel újratanítást:
% a results/interp_*/archive/ mappákba mentett (3x3 db/eset) betanított hálókat értékeli ki.
%
% Fő funkciók:
%   1. Adathalmazok pontos mintaszám- és |YawRate|-eloszlás statisztikái (hisztogram adatokkal).
%   2. Külön hibaszámítás (MAE, RMSE, NRMSE, Szórás, MAX) a teljes szimulációra,
%      a tanítás során látott tartományra (|YawRate| < 0.10 vagy > 0.25),
%      valamint KIZÁRÓLAG a kivágott interpolációs sávra (0.10 <= |YawRate| <= 0.25).
%   3. Közös Y-skálájú, publikációs minőségű összehasonlító ábrák mentése (300 DPI .png és vektoros .pdf):
%      - Oldalerő-idősor követés (Fy_FL) kiemelt interpolációs időablakokkal + azonos skálájú hiba
%      - 2x2-es közös tengelyű kumulatív RMSE(t) konvergencia (3 futás átlaga +- 1 szórás sávval)
%      - Hibaprofil a |YawRate| tartományok függvényében

clear; clc; close all;

root_dir = fileparts(mfilename('fullpath'));
if isempty(root_dir), root_dir = pwd; end
cd(root_dir);

out_img_dir = fullfile(root_dir, '..', 'Képek', 'interp');
if ~exist(out_img_dir, 'dir')
    mkdir(out_img_dir);
end
out_res_dir = fullfile(root_dir, 'results', 'interp_thesis');
if ~exist(out_res_dir, 'dir')
    mkdir(out_res_dir);
end

T1_val   = 0.10;
T2_val   = 0.25;
Tmax_val = 0.70;
K_sim_slx = 5001; % A car_net_sim.slx 50.00 s (dt = 0.01 s) kiértékelési ablaka

% Egységes, vakbarát publikációs színpaletta (megegyezik a summary ábrák színkódjával)
col_real  = [0.150, 0.150, 0.150]; % Sötétszürke / fekete (CarMaker referencia)
col_dnn   = [0.000, 0.447, 0.741]; % Kék (DNN)
col_pinnk = [0.106, 0.620, 0.467]; % Smaragdzöld (PINN_KNOWN)
col_pinnu = [0.850, 0.325, 0.098]; % Téglavörös / narancs (PINN_UNKNOWN)
col_gap   = [1.000, 0.880, 0.650]; % Halvány borostyán a kivágott [0.10, 0.25] sávhoz

model_cols  = {col_dnn, col_pinnk, col_pinnu};
model_names = {'DNN (net)', 'PINN_KNOWN', 'PINN_UNKNOWN'};
model_files = {'trained_din_v3.mat', 'trained_din_PINN_v3_KNOWN.mat', 'trained_din_PINN_v3_UNKNOWN.mat'};

%% 1. Nyers adathalmazok eloszlásának vizsgálata (standard vs. unstable)
ds_std  = unpack_dataset("standard");
ds_unst = unpack_dataset("unstable");

yr_edges = 0:0.025:0.75;
hc_std   = histcounts(abs(ds_std.YawRate),  yr_edges, 'Normalization', 'percentage');
hc_unst  = histcounts(abs(ds_unst.YawRate), yr_edges, 'Normalization', 'percentage');
yr_centers = yr_edges(1:end-1) + 0.0125;

fid_hist = fopen(fullfile(out_res_dir, 'yawrate_hist.csv'), 'w', 'n', 'UTF-8');
fprintf(fid_hist, 'yr_center,yr_left,yr_right,pct_standard,pct_unstable\n');
for b = 1:numel(yr_centers)
    fprintf(fid_hist, '%.4f,%.4f,%.4f,%.4f,%.4f\n', ...
        yr_centers(b), yr_edges(b), yr_edges(b+1), hc_std(b), hc_unst(b));
end
fclose(fid_hist);

names_in = {'vy','vx','ay','ax','SteerAngle','YawRate','YawAcc','az'};
for s_i = 1:2
    if s_i == 1, ds_cur = ds_std; else, ds_cur = ds_unst; end
    yr_abs = abs(ds_cur.YawRate);
    fprintf('\n=== NYERS ADATSOR: %s (%s) | Összes minta: %d | max|Fy| = %.1f N ===\n', ...
        ds_cur.label, ds_cur.file, size(ds_cur.X, 1), max(abs(ds_cur.Y), [], 'all'));
    fprintf('  |YawRate| < 0.10: %d (%.1f%%) | [0.10, 0.25]: %d (%.1f%%) | (0.25, 0.70]: %d (%.1f%%) | > 0.70: %d (%.1f%%)\n', ...
        sum(yr_abs < 0.10), 100*mean(yr_abs < 0.10), ...
        sum(yr_abs >= 0.10 & yr_abs <= 0.25), 100*mean(yr_abs >= 0.10 & yr_abs <= 0.25), ...
        sum(yr_abs > 0.25 & yr_abs <= 0.70), 100*mean(yr_abs > 0.25 & yr_abs <= 0.70), ...
        sum(yr_abs > 0.70), 100*mean(yr_abs > 0.70));
    for c_i = 1:8
        v = ds_cur.X(:, c_i);
        fprintf('  %-10s: mean = %8.3f | std = %8.3f | min = %9.3f | max = %9.3f\n', ...
            names_in{c_i}, mean(v), std(v), min(v), max(v));
    end
end

%% 2. A 4 interpolációs eset részletes kiértékelése (Teljes vs. Tanult vs. Kivágott sáv)
cases = [
    struct('id', 1, 'train', "standard", 'sim', "standard", 'title_hu', '1. eset: standard \rightarrow standard')
    struct('id', 2, 'train', "standard", 'sim', "unstable", 'title_hu', '2. eset: standard \rightarrow unstable')
    struct('id', 3, 'train', "unstable", 'sim', "standard", 'title_hu', '3. eset: unstable \rightarrow standard')
    struct('id', 4, 'train', "unstable", 'sim', "unstable", 'title_hu', '4. eset: unstable \rightarrow unstable')
];

bin_edges = [0, 0.05, 0.10, 0.15, 0.20, 0.25, 0.35, 0.45, 0.55, 0.70];
n_bins    = numel(bin_edges) - 1;
bin_ctrs  = 0.5 * (bin_edges(1:end-1) + bin_edges(2:end));

results_data = struct();

fid_split = fopen(fullfile(out_res_dir, 'interp_split_metrics.csv'), 'w', 'n', 'UTF-8');
fprintf(fid_split, ['case_id,case_tag,N_train,N_test_full,N_sim,N_sim_known,N_sim_gap,pct_sim_gap,max_Fy_N,' ...
    'model,rmse_all_mean,rmse_all_std,nrmse_all_mean,nrmse_all_std,' ...
    'rmse_known_mean,rmse_known_std,nrmse_known_mean,nrmse_known_std,' ...
    'rmse_gap_mean,rmse_gap_std,nrmse_gap_mean,nrmse_gap_std,' ...
    'mae_gap_mean,mae_gap_std,max_gap_mean,max_gap_std\n']);

for c_idx = 1:4
    clear train_type sim_type;
    train_type = cases(c_idx).train;
    sim_type   = cases(c_idx).sim;
    run(fullfile(root_dir, 'Create_XY_interp.m'));

    tag = sprintf('interp_%s_%s', train_type, sim_type);
    arch_dir = fullfile(root_dir, 'results', tag, 'archive');

    N_tr_cur   = size(X_train, 1);
    N_te_full  = size(X_test, 1);
    K_eval     = min(K_sim_slx, N_te_full);

    X_ev = double(X_test(1:K_eval, :));
    Y_ev = double(Y_test(1:K_eval, :));
    t_ev = (0:K_eval-1).' * 0.01;
    yr_ev = abs(X_ev(:, 6));

    yr_tr_abs  = abs(X_train(:, 6));
    yr_full_te = abs(X_test(:, 6));

    mask_gap   = (yr_ev >= T1_val) & (yr_ev <= T2_val);
    mask_known = ~mask_gap;

    max_fy_ev = max(abs(Y_ev), [], 'all');
    X_ev_dl   = dlarray(single(X_ev.'), 'CB');

    fprintf('\n--------------------------------------------------------------------\n');
    fprintf('ESET #%d (%s): Train = %d (alsó=%d, felső=%d) | FullTest = %d (gap=%d, %.1f%%) | Sim50s = %d (known=%d, gap=%d [%.1f%%], max|Fy|=%.1f N)\n', ...
        c_idx, tag, N_tr_cur, sum(yr_tr_abs < T1_val), sum(yr_tr_abs > T2_val), ...
        N_te_full, sum(yr_full_te >= T1_val & yr_full_te <= T2_val), 100*mean(yr_full_te >= T1_val & yr_full_te <= T2_val), ...
        K_eval, sum(mask_known), sum(mask_gap), 100*mean(mask_gap), max_fy_ev);

    % Ellenőrzés a perf_history.mat-tal
    S_hist = load(fullfile(arch_dir, 'perf_history.mat'));

    cum_rmse_runs = zeros(K_eval, 3, 3); % [time x model x run]
    Y_hat_runs    = zeros(4, K_eval, 3, 3); % [4 x time x model x run]
    bin_rmse_runs = nan(n_bins, 3, 3);

    cnt_vec = (1:K_eval).' * 4;

    for m_i = 1:3
        rmse_all = zeros(1,3); nrmse_all = zeros(1,3);
        rmse_kn  = zeros(1,3); nrmse_kn  = zeros(1,3);
        rmse_gp  = zeros(1,3); nrmse_gp  = zeros(1,3);
        mae_gp   = zeros(1,3); max_gp    = zeros(1,3);

        for r_i = 1:3
            m_path = fullfile(arch_dir, sprintf('run%d_%s', r_i, model_files{m_i}));
            S_net  = load(m_path, 'save_net');
            Yh     = double(extractdata(predict(S_net.save_net, X_ev_dl))); % [4 x K_eval]
            Y_hat_runs(:, :, m_i, r_i) = Yh;

            E_abs = abs(Y_ev.' - Yh);
            E_sq  = E_abs.^2;

            rmse_all(r_i)  = sqrt(mean(E_sq, 'all'));
            nrmse_all(r_i) = (rmse_all(r_i) / max_fy_ev) * 100;

            rmse_kn(r_i)   = sqrt(mean(E_sq(:, mask_known), 'all'));
            nrmse_kn(r_i)  = (rmse_kn(r_i) / max_fy_ev) * 100;

            rmse_gp(r_i)   = sqrt(mean(E_sq(:, mask_gap), 'all'));
            nrmse_gp(r_i)  = (rmse_gp(r_i) / max_fy_ev) * 100;
            mae_gp(r_i)    = mean(E_abs(:, mask_gap), 'all');
            max_gp(r_i)    = max(E_abs(:, mask_gap), [], 'all');

            % Kumulatív RMSE(t) görbe
            cum_sq = cumsum(sum(E_sq, 1)).';
            cum_rmse_runs(:, m_i, r_i) = sqrt(cum_sq ./ cnt_vec);

            % Sávos (bin) RMSE a |YawRate| mentén
            for b_i = 1:n_bins
                if b_i < n_bins
                    b_mask = (yr_ev >= bin_edges(b_i)) & (yr_ev < bin_edges(b_i+1));
                else
                    b_mask = (yr_ev >= bin_edges(b_i)) & (yr_ev <= bin_edges(b_i+1));
                end
                if any(b_mask)
                    bin_rmse_runs(b_i, m_i, r_i) = sqrt(mean(E_sq(:, b_mask), 'all'));
                end
            end
        end

        fprintf('  %-12s | ALL: RMSE=%6.2f+-%5.2f (hist:%6.2f) NRMSE=%5.2f%% | KNOWN: RMSE=%6.2f+-%5.2f (%5.2f%%) | GAP[0.10,0.25]: RMSE=%6.2f+-%5.2f (%5.2f%%), MAE=%6.2f, MAX=%7.2f\n', ...
            model_names{m_i}, ...
            mean(rmse_all), std(rmse_all), S_hist.avg_table(3, m_i), mean(nrmse_all), ...
            mean(rmse_kn), std(rmse_kn), mean(nrmse_kn), ...
            mean(rmse_gp), std(rmse_gp), mean(nrmse_gp), mean(mae_gp), mean(max_gp));

        fprintf(fid_split, '%d,%s,%d,%d,%d,%d,%d,%.2f,%.2f,%s,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f\n', ...
            c_idx, tag, N_tr_cur, N_te_full, K_eval, sum(mask_known), sum(mask_gap), 100*mean(mask_gap), max_fy_ev, ...
            model_names{m_i}, ...
            mean(rmse_all), std(rmse_all), mean(nrmse_all), std(nrmse_all), ...
            mean(rmse_kn), std(rmse_kn), mean(nrmse_kn), std(nrmse_kn), ...
            mean(rmse_gp), std(rmse_gp), mean(nrmse_gp), std(nrmse_gp), ...
            mean(mae_gp), std(mae_gp), mean(max_gp), std(max_gp));
    end

    results_data(c_idx).tag           = tag;
    results_data(c_idx).title_hu      = cases(c_idx).title_hu;
    results_data(c_idx).t             = t_ev;
    results_data(c_idx).X             = X_ev;
    results_data(c_idx).Y             = Y_ev;
    results_data(c_idx).yr            = yr_ev;
    results_data(c_idx).mask_gap      = mask_gap;
    results_data(c_idx).cum_rmse_runs = cum_rmse_runs;
    results_data(c_idx).Y_hat_runs    = Y_hat_runs;
    results_data(c_idx).bin_rmse_runs = bin_rmse_runs;
end
fclose(fid_split);

% Bin-RMSE mentése CSV-be pgfplots-hoz is
fid_bins = fopen(fullfile(out_res_dir, 'interp_yawrate_bins.csv'), 'w', 'n', 'UTF-8');
fprintf(fid_bins, 'case_id,bin_idx,yr_left,yr_right,yr_center,n_samples,DNN_mean,DNN_std,PINNK_mean,PINNK_std,PINNU_mean,PINNU_std\n');
for c_idx = 1:4
    yr_ev = results_data(c_idx).yr;
    br    = results_data(c_idx).bin_rmse_runs;
    for b_i = 1:n_bins
        if b_i < n_bins
            b_mask = (yr_ev >= bin_edges(b_i)) & (yr_ev < bin_edges(b_i+1));
        else
            b_mask = (yr_ev >= bin_edges(b_i)) & (yr_ev <= bin_edges(b_i+1));
        end
        fprintf(fid_bins, '%d,%d,%.3f,%.3f,%.3f,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f\n', ...
            c_idx, b_i, bin_edges(b_i), bin_edges(b_i+1), bin_ctrs(b_i), sum(b_mask), ...
            mean(br(b_i,1,:),3,'omitnan'), std(br(b_i,1,:),0,3,'omitnan'), ...
            mean(br(b_i,2,:),3,'omitnan'), std(br(b_i,2,:),0,3,'omitnan'), ...
            mean(br(b_i,3,:),3,'omitnan'), std(br(b_i,3,:),0,3,'omitnan'));
    end
end
fclose(fid_bins);

%% 3. Legjobb 14 másodperces reprezentatív időablak keresése az idősoros követési ábrákhoz
% Olyan összefüggő manőverablakot keresünk, ahol a jármű sokat tartózkodik a kivágott [0.10, 0.25] rad/s sávban.
win_len = 1400; % 14.0 s
for c_idx = [1, 2, 4]
    yr_ev = results_data(c_idx).yr;
    best_score = -inf;
    best_start = 1;
    for s0 = 1:50:(numel(yr_ev) - win_len)
        seg = yr_ev(s0 : s0 + win_len - 1);
        frac_low  = mean(seg < T1_val);
        frac_gap  = mean(seg >= T1_val & seg <= T2_val);
        frac_high = mean(seg > T2_val);
        % Elvárjuk, hogy legyen legalább 20% tanult és legalább 25% kivágott sávbeli szakasz
        if frac_gap < 0.18 || (frac_low + frac_high) < 0.20
            continue;
        end
        fy_span = max(results_data(c_idx).Y(s0:s0+win_len-1, 1)) - min(results_data(c_idx).Y(s0:s0+win_len-1, 1));
        score = 2.5 * frac_gap + 0.8 * min(frac_low, 0.35) + 0.8 * min(frac_high, 0.25) + 0.0001 * fy_span;
        if score > best_score
            best_score = score;
            best_start = s0;
        end
    end
    t0 = results_data(c_idx).t(best_start);
    t1 = results_data(c_idx).t(best_start + win_len - 1);
    seg = yr_ev(best_start : best_start + win_len - 1);
    fprintf('Javasolt 14s ablak Eset #%d (%s): [%.1f, %.1f] s (low=%.0f%%, gap=%.0f%%, high=%.0f%%)\n', ...
        c_idx, results_data(c_idx).tag, t0, t1, ...
        100*mean(seg<T1_val), 100*mean(seg>=T1_val & seg<=T2_val), 100*mean(seg>T2_val));
    results_data(c_idx).win_idx = best_start : (best_start + win_len - 1);
end

%% 4. ÁBRA 1 & 2: Idősoros oldalerő-követés (Fy_FL) és közös skálájú hiba kiemelt interpolációs sávokkal
% 1. eset (standard -> standard) és 2. eset (standard -> unstable)
plot_cases_ts = [1, 2];
ts_filenames  = {'interp_kovetes_std_std', 'interp_kovetes_std_unst'};
ts_subtitles  = {
    'Homogén interpoláció: standard \rightarrow standard (kivágott tanítási sáv: [0,10; 0,25] rad/s)', ...
    'Kereszt-tartományú interpoláció: standard \rightarrow unstable (kivágott tanítási sáv: [0,10; 0,25] rad/s)'
};

for p_i = 1:numel(plot_cases_ts)
    c_idx = plot_cases_ts(p_i);
    rd    = results_data(c_idx);
    w_idx = rd.win_idx;

    t_w   = rd.t(w_idx);
    yr_w  = rd.yr(w_idx);
    fy_fl = rd.Y(w_idx, 1); % Bal első kerék oldalerő [N]
    gap_w = rd.mask_gap(w_idx);

    % A 3 futás átlagos predikciója (hogy az együttes viselkedést tükrözze, ne egyetlen kiragadott futást)
    Yh_mean = mean(rd.Y_hat_runs(:, w_idx, :, :), 4); % [4 x win_len x 3]
    fy_dnn   = squeeze(Yh_mean(1, :, 1)).';
    fy_pinnk = squeeze(Yh_mean(1, :, 2)).';
    fy_pinnu = squeeze(Yh_mean(1, :, 3)).';

    % 4 kerékre átlagolt pillanatnyi abszolút hiba (3 futás átlaga) [N]
    Y_true_4 = rd.Y(w_idx, :).'; % [4 x win_len]
    err_t = zeros(numel(w_idx), 3);
    for m_i = 1:3
        e_runs = zeros(numel(w_idx), 3);
        for r_i = 1:3
            e_runs(:, r_i) = mean(abs(Y_true_4 - rd.Y_hat_runs(:, w_idx, m_i, r_i)), 1).';
        end
        err_t(:, m_i) = mean(e_runs, 2);
    end

    fig = figure('Color', 'w', 'Visible', 'off', 'Position', [80, 80, 980, 680]);
    if exist('theme', 'file'), theme(fig, 'light'); end
    tl = tiledlayout(fig, 4, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

    % --- Felső sáv (1 egység magas): |YawRate| és kivágott sáv ---
    ax1 = nexttile(tl, 1);
    hold(ax1, 'on');
    yr_ymax = max(0.35, min(0.72, max(yr_w) * 1.15));
    drawGapPatches(ax1, t_w, gap_w, [0, yr_ymax], col_gap);
    yline(ax1, T1_val, '--', 'Color', [0.45 0.30 0.05], 'LineWidth', 1.1);
    yline(ax1, T2_val, '--', 'Color', [0.45 0.30 0.05], 'LineWidth', 1.1);
    plot(ax1, t_w, yr_w, 'Color', [0.20 0.20 0.20], 'LineWidth', 1.7);
    hold(ax1, 'off');
    ylim(ax1, [0, yr_ymax]);
    xlim(ax1, [t_w(1), t_w(end)]);
    ylabel(ax1, '|d\psi/dt| [rad/s]', 'FontWeight', 'bold', 'FontSize', 10.5);
    title(ax1, ts_subtitles{p_i}, 'FontWeight', 'bold', 'FontSize', 12);
    styleAxesClean(ax1);
    ax1.XTickLabel = [];
    text(ax1, t_w(1) + 0.15, (T1_val + T2_val)/2, 'Kivágott sáv [0,10; 0,25]', ...
        'FontSize', 9, 'FontWeight', 'bold', 'Color', [0.50 0.30 0.00], ...
        'BackgroundColor', [1 1 1 0.75], 'Margin', 2);

    % --- Középső főpanel (2 egység magas): Fy_FL(t) oldalerő követés ---
    ax2 = nexttile(tl, 2, [2, 1]);
    hold(ax2, 'on');
    all_fy = [fy_fl; fy_dnn; fy_pinnk; fy_pinnu];
    fy_pad = 0.12 * (max(all_fy) - min(all_fy) + 100);
    fy_lims = [min(all_fy) - fy_pad, max(all_fy) + fy_pad];
    h_patch = drawGapPatches(ax2, t_w, gap_w, fy_lims, col_gap);
    h_real  = plot(ax2, t_w, fy_fl,    'Color', col_real,  'LineWidth', 2.2);
    h_dnn   = plot(ax2, t_w, fy_dnn,   '--', 'Color', col_dnn,   'LineWidth', 1.7);
    h_pinnk = plot(ax2, t_w, fy_pinnk, '-',  'Color', col_pinnk, 'LineWidth', 1.8);
    h_pinnu = plot(ax2, t_w, fy_pinnu, '-.', 'Color', col_pinnu, 'LineWidth', 1.6);
    hold(ax2, 'off');
    ylim(ax2, fy_lims);
    xlim(ax2, [t_w(1), t_w(end)]);
    ylabel(ax2, 'Bal első oldalerő F_{y,FL} [N]', 'FontWeight', 'bold', 'FontSize', 11);
    styleAxesClean(ax2);
    ax2.XTickLabel = [];

    if ~isempty(h_patch)
        lgd = legend(ax2, [h_real, h_dnn, h_pinnk, h_pinnu, h_patch(1)], ...
            {'CarMaker referencia', 'DNN (net)', 'PINN\_KNOWN', 'PINN\_UNKNOWN', 'Interpolációs sáv'}, ...
            'Location', 'northoutside', 'Orientation', 'horizontal', 'FontSize', 9.5);
    else
        lgd = legend(ax2, [h_real, h_dnn, h_pinnk, h_pinnu], ...
            {'CarMaker referencia', 'DNN (net)', 'PINN\_KNOWN', 'PINN\_UNKNOWN'}, ...
            'Location', 'northoutside', 'Orientation', 'horizontal', 'FontSize', 9.5);
    end
    lgd.Color = 'w'; lgd.TextColor = 'k'; lgd.EdgeColor = [0.25 0.25 0.25];

    % --- Alsó panel (1 egység magas): Közös Y-skálájú pillanatnyi abszolút hiba ---
    ax3 = nexttile(tl, 4);
    hold(ax3, 'on');
    err_ymax = max(err_t, [], 'all') * 1.15;
    drawGapPatches(ax3, t_w, gap_w, [0, err_ymax], col_gap);
    plot(ax3, t_w, err_t(:, 1), '--', 'Color', col_dnn,   'LineWidth', 1.5);
    plot(ax3, t_w, err_t(:, 2), '-',  'Color', col_pinnk, 'LineWidth', 1.7);
    plot(ax3, t_w, err_t(:, 3), '-.', 'Color', col_pinnu, 'LineWidth', 1.5);
    hold(ax3, 'off');
    ylim(ax3, [0, err_ymax]);
    xlim(ax3, [t_w(1), t_w(end)]);
    ylabel(ax3, 'Átl. |hiba| [N]', 'FontWeight', 'bold', 'FontSize', 10.5);
    xlabel(ax3, 'Szimulációs idő [s]', 'FontWeight', 'bold', 'FontSize', 11);
    styleAxesClean(ax3);

    linkaxes([ax1, ax2, ax3], 'x');
    savePubFig(fig, out_img_dir, ts_filenames{p_i});
    close(fig);
end

%% 5. ÁBRA 3: 2x2-es közös tengelyű kumulatív RMSE(t) konvergencia (Átlag +- 1 szórás sávval)
fig_cum = figure('Color', 'w', 'Visible', 'off', 'Position', [80, 80, 1020, 640]);
if exist('theme', 'file'), theme(fig_cum, 'light'); end
tl_cum = tiledlayout(fig_cum, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

line_styles = {'--', '-', '-.'};
h_leg_cum = gobjects(1, 3);

for c_idx = 1:4
    ax = nexttile(tl_cum, c_idx);
    hold(ax, 'on');
    t_ev = results_data(c_idx).t;
    cr   = results_data(c_idx).cum_rmse_runs; % [K x 3 x 3]

    % Először a szórás-sávokat rajzoljuk, utána az átlaggörbéket
    ymax_sub = 0;
    for m_i = 1:3
        m_curve = mean(cr(:, m_i, :), 3);
        s_curve = std(cr(:, m_i, :), 0, 3);
        lo_c = max(0, m_curve - s_curve);
        hi_c = m_curve + s_curve;
        ymax_sub = max(ymax_sub, max(hi_c));
        fill(ax, [t_ev; flipud(t_ev)], [lo_c; flipud(hi_c)], model_cols{m_i}, ...
            'FaceAlpha', 0.16, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    end
    for m_i = 1:3
        m_curve = mean(cr(:, m_i, :), 3);
        h_l = plot(ax, t_ev, m_curve, line_styles{m_i}, 'Color', model_cols{m_i}, 'LineWidth', 1.9);
        if c_idx == 1
            h_leg_cum(m_i) = h_l;
        end
    end
    hold(ax, 'off');
    xlim(ax, [t_ev(1), t_ev(end)]);
    ylim(ax, [0, ceil((ymax_sub * 1.12) / 50) * 50]);
    title(ax, results_data(c_idx).title_hu, 'FontWeight', 'bold', 'FontSize', 11.5);
    if mod(c_idx, 2) == 1
        ylabel(ax, 'Kumulatív RMSE [N]', 'FontWeight', 'bold', 'FontSize', 10.5);
    end
    if c_idx >= 3
        xlabel(ax, 'Szimulációs idő [s]', 'FontWeight', 'bold', 'FontSize', 10.5);
    end
    styleAxesClean(ax);
end

lgd_c = legend(h_leg_cum, {'DNN (net) — Átlag \pm 1\sigma', 'PINN\_KNOWN — Átlag \pm 1\sigma', 'PINN\_UNKNOWN — Átlag \pm 1\sigma'}, ...
    'Orientation', 'horizontal', 'FontSize', 10);
lgd_c.Layout.Tile = 'north';
lgd_c.Color = 'w'; lgd_c.TextColor = 'k'; lgd_c.EdgeColor = [0.25 0.25 0.25];

savePubFig(fig_cum, out_img_dir, 'interp_kumulativ_rmse_4eset');
close(fig_cum);

fprintf('\n[+] Minden interpolációs elemzés és ábra sikeresen elkészült!\n');

%% --- Segédfüggvények ---
function h_patches = drawGapPatches(ax, t_vec, mask_vec, y_lims, patch_col)
    h_patches = gobjects(0);
    % Rövid (< 0.08 s) határközeli vibrálás összezárása a tiszta vizuális sávokért
    m_clean = double(mask_vec(:));
    for pass = 1:2
        d0 = diff([1; m_clean; 1]);
        z_s = find(d0 == -1);
        z_e = find(d0 == 1) - 1;
        for z_i = 1:numel(z_s)
            if (z_e(z_i) - z_s(z_i) + 1) <= 8 && z_s(z_i) > 1 && z_e(z_i) < numel(m_clean)
                m_clean(z_s(z_i):z_e(z_i)) = 1;
            end
        end
    end
    d = diff([0; m_clean; 0]);
    starts = find(d == 1);
    ends   = find(d == -1) - 1;
    for k = 1:numel(starts)
        t_s = t_vec(starts(k));
        t_e = t_vec(ends(k));
        if t_e - t_s < 0.03
            continue;
        end
        hp = patch(ax, [t_s, t_e, t_e, t_s], [y_lims(1), y_lims(1), y_lims(2), y_lims(2)], ...
            patch_col, 'FaceAlpha', 0.42, 'EdgeColor', 'none');
        h_patches(end+1) = hp; %#ok<AGROW>
    end
end

function styleAxesClean(ax)
    grid(ax, 'on');
    grid(ax, 'minor');
    box(ax, 'on');
    ax.Color          = 'w';
    ax.XColor         = 'k';
    ax.YColor         = 'k';
    ax.LineWidth      = 0.9;
    ax.GridColor      = 'k';
    ax.GridAlpha      = 0.14;
    ax.MinorGridColor = 'k';
    ax.MinorGridAlpha = 0.05;
    ax.FontSize       = 10;
end

function savePubFig(fig, out_dir, base_name)
    png_path = fullfile(out_dir, [base_name, '.png']);
    drawnow;
    exportgraphics(fig, png_path, 'Resolution', 350, 'BackgroundColor', 'white');
    fprintf('[+] Mentve (350 DPI): %s\n', png_path);
end
