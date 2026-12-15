%% evaluate_results.m - Egységes táblázat- (.txt, .tex) és ábraexportáló (.png) dokumentációhoz

show_figures = false; % Állítsd true-ra, ha képernyőn is nyitva szeretnéd hagyni az ábrákat

% 1. Szimulációs kimenet és kísérleti azonosító feloldása
if exist('out', 'var') && isa(out, 'Simulink.SimulationOutput')
    sim_out = out;
elseif exist('ans', 'var') && isa(ans, 'Simulink.SimulationOutput')
    sim_out = ans;
else
    error('evaluate_results: Nem található Simulink kimenet (out vagy ans)!');
end

if ~exist('case_tag', 'var') || strlength(string(case_tag)) == 0
    case_tag = "eval_results";
end
if ~exist('case_subtitle', 'var')
    case_subtitle = "";
end

base_dir = fileparts(mfilename('fullpath'));
if isempty(base_dir), base_dir = pwd; end

case_str = char(case_tag);
case_dir = fullfile(base_dir, 'results', case_str);
if ~exist(case_dir, 'dir')
    mkdir(case_dir);
end

t_global = double(sim_out.tout(:));
K_sim    = numel(t_global);

% 2. Predikciós hibamutatók (MAE, RMSE, NRMSE, Hiba szórás, MAX) és kumulatív hibaszórás-görbék számítása
mae_vals     = [nan, nan, nan];
rmse_vals    = [nan, nan, nan];
nrmse_vals   = [nan, nan, nan];
sd_err_vals  = [nan, nan, nan];
max_err_vals = [nan, nan, nan];

has_pred_eval  = false;
std_err_curves = nan(K_sim, 3);

% Simulink performance mátrix kiolvasása (elsődleges referencia RMSE és NRMSE értékekhez)
if ismember('performance', sim_out.who)
    raw_perf = sim_out.performance;
    if isa(raw_perf, 'Simulink.SimulationData.Dataset')
        p_data = double(raw_perf.getElement(1).Values.Data);
    elseif isa(raw_perf, 'timeseries')
        p_data = double(raw_perf.Data);
    elseif isstruct(raw_perf) && isfield(raw_perf, 'signals')
        p_data = double(raw_perf.signals.values);
    else
        p_data = double(raw_perf);
    end

    if ndims(p_data) == 3
        p_mat = p_data(:, :, end);
    else
        p_mat = squeeze(p_data);
    end
    p_T = p_mat.'; % [2 x 3]: 1. sor RMSE [N], 2. sor NRMSE [%]; oszlopok: [net, PINN_k, PINN_u]
    rmse_vals  = p_T(1, :);
    nrmse_vals = p_T(2, :);
end

% Közvetlen kiértékelés a szimulált időpontokon a teljes hibaprofilhoz (MAE, Hiba szórás, MAX, std_err(t))
net_files_eval = {
    fullfile(base_dir, 'trained_din_v3.mat'), ...
    fullfile(base_dir, 'trained_din_PINN_v3_KNOWN.mat'), ...
    fullfile(base_dir, 'trained_din_PINN_v3_UNKNOWN.mat')
};

if exist('X_sim', 'var') && exist('Y_sim', 'var') && ...
   all(cellfun(@(f) exist(f, 'file') == 2, net_files_eval)) && K_sim > 0

    t_src = double(X_sim(:, 1));
    X_src = double(X_sim(:, 2:end));
    Y_src = double(Y_sim(:, 2:end));

    if K_sim <= size(X_src, 1) && max(abs(t_src(1:K_sim) - t_global)) < 1e-9
        X_eval = X_src(1:K_sim, :);
        Y_eval = Y_src(1:K_sim, :);
    else
        X_eval = interp1(t_src, X_src, t_global, 'linear', 'extrap');
        Y_eval = interp1(double(Y_sim(:, 1)), Y_src, t_global, 'linear', 'extrap');
    end

    max_fy_true = max(abs(Y_eval), [], 'all');
    X_eval_dl   = dlarray(single(X_eval.'), 'CB');
    cnt_vec     = (1:K_sim).' * 4; % 4 kerék időlépésenként

    for m_i = 1:3
        S_loaded = load(net_files_eval{m_i}, 'save_net');
        Y_hat_m  = double(extractdata(predict(S_loaded.save_net, X_eval_dl))); % [4 x K_sim]
        E_abs_m  = abs(Y_eval.' - Y_hat_m);                                    % [4 x K_sim]

        mae_vals(m_i)     = mean(E_abs_m, 'all');
        rmse_calc         = sqrt(mean(E_abs_m.^2, 'all'));
        sd_err_vals(m_i)  = std(E_abs_m(:), 0); % Abszolút predikciós hiba tapasztalati szórása [N]
        max_err_vals(m_i) = max(E_abs_m, [], 'all');

        if isnan(rmse_vals(m_i))
            rmse_vals(m_i) = rmse_calc;
        end
        if isnan(nrmse_vals(m_i))
            if max_fy_true > 1e-6
                nrmse_vals(m_i) = (rmse_calc / max_fy_true) * 100;
            else
                nrmse_vals(m_i) = 0;
            end
        end

        % Kumulatív predikciós hibaszórás időgörbe: std(|e|)_{1..n}
        s1_vec  = cumsum(sum(E_abs_m, 1)).';
        s2_vec  = cumsum(sum(E_abs_m.^2, 1)).';
        var_vec = max(0, (s2_vec - (s1_vec.^2) ./ cnt_vec) ./ (cnt_vec - 1));
        std_err_curves(:, m_i) = sqrt(var_vec);
    end
    has_pred_eval = true;
end

% 3. Tabulátoros (.txt) és LaTeX (.tex) táblázatok mentése
t_vals = [nan, nan, nan];
if exist('t_train_net', 'var'),    t_vals(1) = double(t_train_net);    end
if exist('t_train_PINN_k', 'var'), t_vals(2) = double(t_train_PINN_k); end
if exist('t_train_PINN_u', 'var'), t_vals(3) = double(t_train_PINN_u); end

row_names = {'t [s]', 'MAE [N]', 'RMSE [N]', 'NRMSE [%]', 'Hiba szórás [N]', 'MAX [N]'};
cur_table = [
    t_vals;
    mae_vals;
    rmse_vals;
    nrmse_vals;
    sd_err_vals;
    max_err_vals
]; % [6 x 3]

if exist('perf_history', 'var') && exist('run_idx', 'var')
    if size(perf_history, 1) ~= size(cur_table, 1)
        perf_history = nan(size(cur_table, 1), 3, max(run_idx, size(perf_history, 3)));
    end
    perf_history(:, :, run_idx) = cur_table;
    completed_runs = run_idx;
    hist_to_write  = perf_history(:, :, 1:completed_runs);
else
    completed_runs = 1;
    hist_to_write  = cur_table;
end

avg_table = mean(hist_to_write, 3, 'omitnan');
if completed_runs >= 2
    std_table = std(hist_to_write, 0, 3, 'omitnan');
else
    std_table = nan(size(avg_table));
end

% 3/A. Magyar Excel-kompatibilis .txt táblázat mentése
txt_file = fullfile(case_dir, [case_str, '.txt']);
fid = fopen(txt_file, 'w', 'n', 'UTF-8');
fprintf(fid, 'Futtatás\tMetrika\tDNN (net)\tPINN_k\tPINN_u\r\n');

for k_run = 1:completed_runs
    writePerfBlock(fid, sprintf('%d.', k_run), row_names, hist_to_write(:, :, k_run));
    fprintf(fid, '\r\n');
end

writePerfBlock(fid, 'Átlag', row_names, avg_table);
fprintf(fid, '\r\n');
writePerfBlock(fid, 'Futások szórása', row_names, std_table);
fprintf(fid, '\r\n');
writeMeanStdBlock(fid, 'Átlag ± Szórás', row_names, avg_table, std_table);
fclose(fid);

% 3/B. Szakdolgozat-kompatibilis LaTeX (booktabs) .tex táblázat mentése
tex_file = fullfile(case_dir, [case_str, '.tex']);
writeCaseLatexTable(tex_file, case_str, char(case_subtitle), row_names, hist_to_write, avg_table, std_table);

fprintf('[+] Táblázatok frissítve (%d futás + Átlag + Szórás): %s | %s\n', completed_runs, txt_file, tex_file);

% 4. Dokumentáció-minőségű Scope grafikonok (.png) mentése
do_plots = true;
if exist('export_plots', 'var')
    do_plots = logical(export_plots);
end

if do_plots
    valtozok = sim_out.who;
    vis_mode = 'off';
    if show_figures, vis_mode = 'on'; end

    palette = [
        0.000, 0.447, 0.741   % Sötétkék
        0.850, 0.325, 0.098   % Téglavörös / narancs
        0.106, 0.620, 0.467   % Smaragdzöld
        0.494, 0.184, 0.556   % Lila
        0.635, 0.078, 0.184   % Bordó
        0.000, 0.600, 0.800   % Türkizkék
    ];

    for i_var = 1:numel(valtozok)
        nev = valtozok{i_var};
        if strcmp(nev, 'tout') || strcmp(nev, 'performance')
            continue;
        end

        adat = sim_out.(nev);
        if ~(isa(adat, 'Simulink.SimulationData.Dataset') && adat.numElements > 0)
            continue;
        end

        fig = figure('Name', nev, 'Color', 'w', 'Visible', vis_mode, 'Position', [120, 120, 920, 500]);
        if exist('theme', 'file')
            theme(fig, 'light');
        end

        ax = axes(fig);
        colororder(ax, palette);
        hold(ax, 'on');

        jel_nevek = {};
        t_min = inf;  t_max = -inf;
        c_idx = 1;

        for s_el = 1:adat.numElements
            elem = adat.getElement(s_el);
            if ~isprop(elem, 'Values') || isempty(elem.Values) || ~isprop(elem.Values, 'Data')
                continue;
            end

            if isprop(elem.Values, 'Time') && ~isempty(elem.Values.Time)
                t_sig = elem.Values.Time(:);
            else
                t_sig = t_global;
            end
            N_t = numel(t_sig);
            y_sig = double(elem.Values.Data);

            if ndims(y_sig) >= 3
                if size(y_sig, ndims(y_sig)) == N_t
                    y_sig = reshape(y_sig, [], N_t).';
                else
                    y_sig = reshape(y_sig, N_t, []);
                end
            elseif size(y_sig, 1) ~= N_t && size(y_sig, 2) == N_t
                y_sig = y_sig.';
            end

            if ~isempty(elem.Name)
                alap_nev = elem.Name;
            elseif isprop(elem.Values, 'Name') && ~isempty(elem.Values.Name)
                alap_nev = elem.Values.Name;
            else
                alap_nev = sprintf('Jel %d', s_el);
            end

            for col_i = 1:size(y_sig, 2)
                if size(y_sig, 2) == 1
                    lbl = alap_nev;
                else
                    lbl = sprintf('%s (%d)', alap_nev, col_i);
                end
                jel_nevek{end+1} = lbl;

                if strcmpi(strtrim(lbl), 'real')
                    plot(ax, t_sig, y_sig(:, col_i), 'Color', [0.15 0.15 0.15], 'LineWidth', 2.0);
                else
                    col_rgb = palette(mod(c_idx - 1, size(palette, 1)) + 1, :);
                    plot(ax, t_sig, y_sig(:, col_i), 'Color', col_rgb, 'LineWidth', 1.6);
                    c_idx = c_idx + 1;
                end
            end

            t_min = min(t_min, min(t_sig));
            t_max = max(t_max, max(t_sig));
        end

        % Kumulatív predikciós hibaszórás (std_err) hozzáadása a hiba-grafikonokhoz
        err_model_idx = 0;
        if strcmp(nev, 'net')
            err_model_idx = 1;
        elseif strcmp(nev, 'PINN_known')
            err_model_idx = 2;
        elseif strcmp(nev, 'PINN_unknown')
            err_model_idx = 3;
        end

        if has_pred_eval && err_model_idx > 0 && size(std_err_curves, 1) == K_sim
            col_rgb = palette(mod(c_idx - 1, size(palette, 1)) + 1, :);
            plot(ax, t_global, std_err_curves(:, err_model_idx), 'Color', col_rgb, 'LineWidth', 1.6);
            jel_nevek{end+1} = 'std_err';
            c_idx = c_idx + 1;
            t_min = min(t_min, min(t_global));
            t_max = max(t_max, max(t_global));
        end

        hold(ax, 'off');
        grid(ax, 'on');
        grid(ax, 'minor');
        box(ax, 'on');

        ax.Color          = 'w';
        ax.XColor         = 'k';
        ax.YColor         = 'k';
        ax.LineWidth      = 1.0;
        ax.GridColor      = 'k';
        ax.GridAlpha      = 0.16;
        ax.MinorGridColor = 'k';
        ax.MinorGridAlpha = 0.06;
        ax.FontSize       = 11;

        if isfinite(t_min) && t_max > t_min
            xlim(ax, [t_min, t_max]);
        end

        nev_low = lower(nev);
        if contains(nev_low, 'force') || contains(nev_low, 'fl') || contains(nev_low, 'display')
            y_lbl = 'Oldalerő F_y [N]';
        elseif contains(nev_low, 'net') || contains(nev_low, 'pinn') || contains(nev_low, 'err')
            y_lbl = 'Becslési hiba [N]';
        else
            y_lbl = 'Érték';
        end

        xlabel(ax, 'Idő [s]', 'FontSize', 12, 'FontWeight', 'bold', 'Color', 'k');
        ylabel(ax, y_lbl,     'FontSize', 12, 'FontWeight', 'bold', 'Color', 'k');
        title(ax, strrep(nev, '_', ' '), 'FontSize', 13, 'FontWeight', 'bold', 'Color', 'k', 'Interpreter', 'none');
        if strlength(string(case_subtitle)) > 0
            subtitle(ax, char(case_subtitle), 'FontSize', 9.5, 'Color', [0.30 0.30 0.30], 'Interpreter', 'none');
        end

        if ~isempty(jel_nevek)
            if numel(jel_nevek) >= 4
                lgd = legend(ax, jel_nevek, 'Location', 'northoutside', 'Orientation', 'horizontal', ...
                    'NumColumns', min(numel(jel_nevek), 4), 'FontSize', 10, 'Interpreter', 'none');
            else
                lgd = legend(ax, jel_nevek, 'Location', 'best', 'FontSize', 10.5, 'Interpreter', 'none');
            end
            lgd.Color     = 'w';
            lgd.TextColor = 'k';
            lgd.EdgeColor = [0.2 0.2 0.2];
            lgd.LineWidth = 0.8;
        end

        safe_nev = regexprep(strtrim(nev), '[\s<>:"/\\|?*]+', '_');
        out_png  = fullfile(case_dir, sprintf('%s_%s.png', case_str, safe_nev));
        drawnow;

        try
            exportgraphics(fig, out_png, 'Resolution', 300, 'BackgroundColor', 'white');
        catch
            print(fig, out_png, '-dpng', '-r300');
        end
        fprintf('[+] Ábra mentve:     %s\n', out_png);

        if ~show_figures
            close(fig);
        end
    end
end

%% --- Segédfüggvények táblázatok kiírásához ---
function writePerfBlock(fid, run_label, row_names, tbl)
    for r = 1:size(tbl, 1)
        cells = cell(1, 3);
        for c = 1:3
            if isnan(tbl(r, c))
                cells{c} = '-';
            else
                cells{c} = strrep(sprintf('%.2f', tbl(r, c)), '.', ',');
            end
        end
        fprintf(fid, '%s\t%s\t%s\t%s\t%s\r\n', run_label, row_names{r}, cells{1}, cells{2}, cells{3});
    end
end

function writeMeanStdBlock(fid, run_label, row_names, avg_tbl, std_tbl)
    for r = 1:size(avg_tbl, 1)
        cells = cell(1, 3);
        for c = 1:3
            if isnan(avg_tbl(r, c))
                cells{c} = '-';
            elseif isnan(std_tbl(r, c))
                cells{c} = strrep(sprintf('%.2f', avg_tbl(r, c)), '.', ',');
            else
                m_str = strrep(sprintf('%.2f', avg_tbl(r, c)), '.', ',');
                s_str = strrep(sprintf('%.2f', std_tbl(r, c)), '.', ',');
                cells{c} = sprintf('%s ± %s', m_str, s_str);
            end
        end
        fprintf(fid, '%s\t%s\t%s\t%s\t%s\r\n', run_label, row_names{r}, cells{1}, cells{2}, cells{3});
    end
end

function writeCaseLatexTable(tex_path, case_str, subtitle_str, row_names, hist_tbl, avg_tbl, std_tbl)
    fid = fopen(tex_path, 'w', 'n', 'UTF-8');
    esc_tag = strrep(case_str, '_', '\_');
    short_cap = sprintf('Tanítási és predikciós hibastatisztikák (\\texttt{%s})', esc_tag);
    if ~isempty(subtitle_str)
        esc_sub = strrep(strrep(subtitle_str, '_', '\_'), '%', '\%');
        esc_sub = strrep(strrep(esc_sub, '->', '$\to$'), '<', '$<$');
        cap_txt = sprintf('Tanítási és predikciós hibastatisztikák -- \\texttt{%s} (%s)', esc_tag, esc_sub);
    else
        cap_txt = short_cap;
    end

    fprintf(fid, '%% Automatikusan generált LaTeX táblázat: %s\n', case_str);
    fprintf(fid, '\\begin{table}[htbp]\n');
    fprintf(fid, '\t\\centering\n');
    fprintf(fid, '\t\\caption[%s]{%s}\n', short_cap, cap_txt);
    fprintf(fid, '\t\\label{tab:res_%s}\n', regexprep(case_str, '[^a-zA-Z0-9_]', '_'));
    fprintf(fid, '\t\\renewcommand{\\arraystretch}{1.15}\n');
    fprintf(fid, '\t\\small\n');
    fprintf(fid, '\t\\begin{tabular}{l l r r r}\n');
    fprintf(fid, '\t\t\\toprule\n');
    fprintf(fid, '\t\t\\textbf{Futtatás} & \\textbf{Metrika} & \\textbf{DNN (\\texttt{net})} & \\textbf{\\texttt{PINN\\_KNOWN}} & \\textbf{\\texttt{PINN\\_UNKNOWN}} \\\\\n');
    fprintf(fid, '\t\t\\midrule\n');

    n_runs = size(hist_tbl, 3);
    for k_r = 1:n_runs
        writeLatexSingleBlock(fid, sprintf('%d.', k_r), row_names, hist_tbl(:, :, k_r));
        fprintf(fid, '\t\t\\midrule\n');
    end

    writeLatexSingleBlock(fid, 'Átlag', row_names, avg_tbl);
    fprintf(fid, '\t\t\\midrule\n');
    writeLatexSingleBlock(fid, 'Futások szórása', row_names, std_tbl);
    fprintf(fid, '\t\t\\midrule\n');
    writeLatexMeanStdBlock(fid, 'Átlag $\pm$ Szórás', row_names, avg_tbl, std_tbl);

    fprintf(fid, '\t\t\\bottomrule\n');
    fprintf(fid, '\t\\end{tabular}\n');
    fprintf(fid, '\\end{table}\n');
    fclose(fid);
end

function writeLatexSingleBlock(fid, block_lbl, row_names, tbl)
    n_rows = size(tbl, 1);
    for r = 1:n_rows
        if r == 1
            first_col = sprintf('\\multirow{%d}{*}{%s}', n_rows, block_lbl);
        else
            first_col = '';
        end
        m_lbl = escapeLatexMetric(row_names{r});
        c1 = formatLatexNum(tbl(r, 1));
        c2 = formatLatexNum(tbl(r, 2));
        c3 = formatLatexNum(tbl(r, 3));
        fprintf(fid, '\t\t%s & %s & %s & %s & %s \\\\\n', first_col, m_lbl, c1, c2, c3);
    end
end

function writeLatexMeanStdBlock(fid, block_lbl, row_names, avg_tbl, std_tbl)
    n_rows = size(avg_tbl, 1);
    for r = 1:n_rows
        if r == 1
            first_col = sprintf('\\multirow{%d}{*}{\\textbf{%s}}', n_rows, block_lbl);
        else
            first_col = '';
        end
        m_lbl = escapeLatexMetric(row_names{r});
        c1 = formatLatexMeanStd(avg_tbl(r, 1), std_tbl(r, 1));
        c2 = formatLatexMeanStd(avg_tbl(r, 2), std_tbl(r, 2));
        c3 = formatLatexMeanStd(avg_tbl(r, 3), std_tbl(r, 3));
        fprintf(fid, '\t\t%s & %s & %s & %s & %s \\\\\n', first_col, m_lbl, c1, c2, c3);
    end
end

function out_str = escapeLatexMetric(metric_name)
    out_str = strrep(metric_name, '%', '\%');
    out_str = strrep(out_str, '_', '\_');
end

function out_str = formatLatexNum(val)
    if isnan(val)
        out_str = '--';
    else
        out_str = ['$', strrep(sprintf('%.2f', val), '.', '{,}'), '$'];
    end
end

function out_str = formatLatexMeanStd(m_val, s_val)
    if isnan(m_val)
        out_str = '--';
    elseif isnan(s_val)
        out_str = ['$', strrep(sprintf('%.2f', m_val), '.', '{,}'), '$'];
    else
        ms = strrep(sprintf('%.2f', m_val), '.', '{,}');
        ss = strrep(sprintf('%.2f', s_val), '.', '{,}');
        out_str = sprintf('$%s \\pm %s$', ms, ss);
    end
end
