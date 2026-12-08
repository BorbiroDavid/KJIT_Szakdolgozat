%% evaluate_results.m - Egységes táblázat- (.txt) és ábraexportáló (.png) dokumentációhoz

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

% 2. Tabulátoros Excel táblázat (.txt) mentése (futásonkénti + Átlag blokkal)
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
        p = p_data(:, :, end);
    else
        p = squeeze(p_data);
    end
    p_T = p.'; % [2 x 3]: 1. sor RMSE [N], 2. sor NRMSE [%]; oszlopok: [net, PINN_k, PINN_u]

    t_vals = [nan, nan, nan];
    if exist('t_train_net', 'var'),    t_vals(1) = double(t_train_net);    end
    if exist('t_train_PINN_k', 'var'), t_vals(2) = double(t_train_PINN_k); end
    if exist('t_train_PINN_u', 'var'), t_vals(3) = double(t_train_PINN_u); end

    cur_table = [t_vals; p_T]; % [3 x 3]
    row_names = {'t [s]', 'RMSE [N]', 'NRMSE [%]'};

    if exist('perf_history', 'var') && exist('run_idx', 'var')
        perf_history(:, :, run_idx) = cur_table;
        completed_runs = run_idx;
        hist_to_write  = perf_history(:, :, 1:completed_runs);
    else
        completed_runs = 1;
        hist_to_write  = cur_table;
    end

    txt_file = fullfile(case_dir, [case_str, '.txt']);
    fid = fopen(txt_file, 'w', 'n', 'UTF-8');
    fprintf(fid, 'Futtatás\tMetrika\tDNN (net)\tPINN_k\tPINN_u\r\n');

    for k = 1:completed_runs
        writePerfBlock(fid, sprintf('%d.', k), row_names, hist_to_write(:, :, k));
        fprintf(fid, '\r\n');
    end

    avg_table = mean(hist_to_write, 3, 'omitnan');
    writePerfBlock(fid, 'Átlag', row_names, avg_table);
    fclose(fid);

    fprintf('[+] Táblázat frissítve (%d futás + Átlag): %s\n', completed_runs, txt_file);
end

% 3. Dokumentáció-minőségű Scope grafikonok (.png) mentése
do_plots = true;
if exist('export_plots', 'var')
    do_plots = logical(export_plots);
end

if do_plots
    t_global = sim_out.tout(:);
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

    for i = 1:numel(valtozok)
        nev = valtozok{i};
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

        for s = 1:adat.numElements
            elem = adat.getElement(s);
            if ~isprop(elem, 'Values') || isempty(elem.Values) || ~isprop(elem.Values, 'Data')
                continue;
            end

            if isprop(elem.Values, 'Time') && ~isempty(elem.Values.Time)
                t = elem.Values.Time(:);
            else
                t = t_global;
            end
            N_t = numel(t);
            y   = double(elem.Values.Data);

            if ndims(y) >= 3
                if size(y, ndims(y)) == N_t
                    y = reshape(y, [], N_t).';
                else
                    y = reshape(y, N_t, []);
                end
            elseif size(y, 1) ~= N_t && size(y, 2) == N_t
                y = y.';
            end

            if ~isempty(elem.Name)
                alap_nev = elem.Name;
            elseif isprop(elem.Values, 'Name') && ~isempty(elem.Values.Name)
                alap_nev = elem.Values.Name;
            else
                alap_nev = sprintf('Jel %d', s);
            end

            for col = 1:size(y, 2)
                if size(y, 2) == 1
                    lbl = alap_nev;
                else
                    lbl = sprintf('%s (%d)', alap_nev, col);
                end
                jel_nevek{end+1} = lbl;

                if strcmpi(strtrim(lbl), 'real')
                    plot(ax, t, y(:, col), 'Color', [0.15 0.15 0.15], 'LineWidth', 2.0);
                else
                    col_rgb = palette(mod(c_idx - 1, size(palette, 1)) + 1, :);
                    plot(ax, t, y(:, col), 'Color', col_rgb, 'LineWidth', 1.6);
                    c_idx = c_idx + 1;
                end
            end

            t_min = min(t_min, min(t));
            t_max = max(t_max, max(t));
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

%% --- Segédfüggvény egy táblázat-blokk kiírásához ---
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
