%% RUN_ME.m - Automatizált 8-esetes tanítási, szimulációs és kiértékelési keretrendszer
clear; clc;

%% 1. Kísérleti konfiguráció
num_runs       = 3;    % Ismétlések száma esetenként (állítsd 1-re egyszeri gyors teszthez)
selected_cases = 8;  % Futtatandó esetek (1:8 = mind a 8 verzió; pl. [1, 5] vagy 8 = részhalmaz)

% A 8 kanonikus kísérleti eset definíciója:
cases_cfg = [
    struct('id', 1, 'mode', "interp", 'train', "standard", 'sim', "standard")
    struct('id', 2, 'mode', "interp", 'train', "standard", 'sim', "unstable")
    struct('id', 3, 'mode', "interp", 'train', "unstable", 'sim', "standard")
    struct('id', 4, 'mode', "interp", 'train', "unstable", 'sim', "unstable")
    struct('id', 5, 'mode', "extrap", 'train', "standard", 'sim', "standard")
    struct('id', 6, 'mode', "extrap", 'train', "standard", 'sim', "unstable")
    struct('id', 7, 'mode', "extrap", 'train', "unstable", 'sim', "standard")
    struct('id', 8, 'mode', "extrap", 'train', "unstable", 'sim', "unstable")
];

root_dir = fileparts(mfilename('fullpath'));
if isempty(root_dir), root_dir = pwd; end
cd(root_dir);

results_root = fullfile(root_dir, 'results');
if ~exist(results_root, 'dir')
    mkdir(results_root);
end

total_cases   = numel(selected_cases);
failed_cases  = {};
t_total_start = tic;

fprintf('====================================================================\n');
fprintf('  AUTOMATIZÁLT KÍSÉRLETI SOROZAT INDÍTÁSA\n');
fprintf('  Kiválasztott esetek: %d db | Ismétlések esetenként: %d | Összes futás: %d\n', ...
    total_cases, num_runs, total_cases * num_runs);
fprintf('====================================================================\n');

%% 2. Külső ciklus: kiválasztott kísérleti konfigurációk
for case_pos = 1:total_cases
    case_id = selected_cases(case_pos);
    assert(case_id >= 1 && case_id <= numel(cases_cfg), ...
        'Érvénytelen eset-azonosító a selected_cases listában: %d (1..8 megengedett)', case_id);

    cur_cfg = cases_cfg(case_id);

    % Előző eset munkatér-változóinak tisztítása az izoláció érdekében
    clear T1 T2 T_max S1 S_max X_train Y_train X_test Y_test X_sim Y_sim ...
          perf_history avg_table std_table cur_table out sim_out ...
          t_train_net t_train_PINN_k t_train_PINN_u case_tag case_subtitle exp_mode;

    train_type = cur_cfg.train;
    sim_type   = cur_cfg.sim;

    expected_tag = sprintf('%s_%s_%s', cur_cfg.mode, cur_cfg.train, cur_cfg.sim);
    fprintf('\n********************************************************************\n');
    fprintf('  [ESET %d / %d | #%d] %s (Eltelt idő: %.1f perc)\n', ...
        case_pos, total_cases, case_id, expected_tag, toc(t_total_start) / 60);
    fprintf('********************************************************************\n');

    try
        % 2/A. Adatelőkészítés (egyszer fut le az adott eset ismétlései előtt)
        if cur_cfg.mode == "interp"
            run(fullfile(root_dir, "Create_XY_interp.m"));
        else
            run(fullfile(root_dir, "Create_XY_extrap.m"));
        end

        archive_dir = fullfile(results_root, char(case_tag), 'archive');
        if ~exist(archive_dir, 'dir')
            mkdir(archive_dir);
        end

        % [t; MAE; RMSE; NRMSE; Hiba szórás; MAX] x [net, PINN_k, PINN_u] x num_runs
        perf_history = nan(6, 3, num_runs);

        % 2/B. Belső ciklus: többszörös újratanítás és szimuláció
        for run_idx = 1:num_runs
            fprintf('\n####################################################################\n');
            fprintf('  ESET %d/%d (%s) | FUTTATÁS %d / %d | Össz. idő: %.1f perc\n', ...
                case_pos, total_cases, char(case_tag), run_idx, num_runs, toc(t_total_start) / 60);
            fprintf('####################################################################\n');

            run(fullfile(root_dir, "Create_Net.m"));
            run(fullfile(root_dir, "physics_params.m"));
            run(fullfile(root_dir, "Create_PINN.m"));

            out = sim("car_net_sim.slx");

            export_plots = (run_idx == num_runs);
            run(fullfile(root_dir, "evaluate_results.m"));

            % Betanított hálózatok archiválása az adott futáshoz (viszonyítási alap)
            archiveRunModels(root_dir, archive_dir, run_idx);
        end

        % Eset statisztikáinak archiválása .mat formátumban
        save(fullfile(archive_dir, 'perf_history.mat'), ...
            'perf_history', 'avg_table', 'std_table', 'row_names', ...
            'case_tag', 'case_subtitle', 'cur_cfg', 'num_runs');
        fprintf('[+] Archívum frissítve: %s\n', archive_dir);

        % Központi összesítő fájlok (.txt, .csv, .tex) azonnali frissítése
        exportMasterSummaries(results_root, cases_cfg);

    catch ME
        fprintf(2, '\n[!] HIBA a(z) #%d (%s) eset futtatása közben: %s\n', ...
            case_id, expected_tag, ME.message);
        for st_i = 1:numel(ME.stack)
            fprintf(2, '    -> %s (sor: %d)\n', ME.stack(st_i).name, ME.stack(st_i).line);
        end
        failed_cases{end+1} = sprintf('#%d (%s): %s', case_id, expected_tag, ME.message); %#ok<SAGROW>
    end
end

%% 3. Záró összesítés
total_minutes = toc(t_total_start) / 60;
fprintf('\n====================================================================\n');
fprintf('  KÍSÉRLETI SOROZAT BEFEJEZŐDÖTT! Teljes futási idő: %.2f perc (%.2f óra)\n', ...
    total_minutes, total_minutes / 60);
if isempty(failed_cases)
    fprintf('  Státusz: Mind a(z) %d kiválasztott eset sikeresen lefutott.\n', total_cases);
else
    fprintf(2, '  Státusz: %d eset hibával zárult:\n', numel(failed_cases));
    for f_i = 1:numel(failed_cases)
        fprintf(2, '    - %s\n', failed_cases{f_i});
    end
end
fprintf('  Központi összesítők helye: %s\n', results_root);
fprintf('====================================================================\n');


%% --- Segédfüggvények archiváláshoz és a 8-esetes központi összesítőkhöz ---

function archiveRunModels(root_dir, archive_dir, run_idx)
    model_files = {
        'trained_din_v3.mat', ...
        'trained_din_PINN_v3_KNOWN.mat', ...
        'trained_din_PINN_v3_UNKNOWN.mat'
    };
    for m_i = 1:numel(model_files)
        src_f = fullfile(root_dir, model_files{m_i});
        if exist(src_f, 'file') == 2
            dst_f = fullfile(archive_dir, sprintf('run%d_%s', run_idx, model_files{m_i}));
            copyfile(src_f, dst_f);
        end
    end
end

function exportMasterSummaries(results_root, cases_cfg)
    default_rows = {'t [s]', 'MAE [N]', 'RMSE [N]', 'NRMSE [%]', 'Hiba szórás [N]', 'MAX [N]'};
    records = struct('id', {}, 'tag', {}, 'mode', {}, 'train', {}, 'sim', {}, ...
        'num_runs', {}, 'row_names', {}, 'avg_table', {}, 'std_table', {});

    for c_i = 1:numel(cases_cfg)
        cfg = cases_cfg(c_i);
        tag = sprintf('%s_%s_%s', cfg.mode, cfg.train, cfg.sim);
        hist_mat = fullfile(results_root, tag, 'archive', 'perf_history.mat');
        if exist(hist_mat, 'file') == 2
            S = load(hist_mat);
            rec.id        = cfg.id;
            rec.tag       = tag;
            rec.mode      = char(cfg.mode);
            rec.train     = char(cfg.train);
            rec.sim       = char(cfg.sim);
            rec.num_runs  = size(S.perf_history, 3);
            if isfield(S, 'row_names')
                rec.row_names = S.row_names;
            else
                rec.row_names = default_rows;
            end
            rec.avg_table = S.avg_table;
            rec.std_table = S.std_table;
            records(end+1) = rec; %#ok<AGROW>
        end
    end

    if isempty(records)
        return;
    end

    % 1. Magyar Excel-kompatibilis központi .txt összesítő
    txt_out = fullfile(results_root, 'osszesitett_eredmenyek.txt');
    fid_txt = fopen(txt_out, 'w', 'n', 'UTF-8');
    fprintf(fid_txt, 'Eset\tMód\tTanítás\tSzimuláció\tFutások száma\tStatisztika\tMetrika\tDNN (net)\tPINN_k\tPINN_u\r\n');

    for k = 1:numel(records)
        rc = records(k);
        writeSummaryTxtGroup(fid_txt, rc, 'Átlag', rc.avg_table, []);
        writeSummaryTxtGroup(fid_txt, rc, 'Futások szórása', rc.std_table, []);
        writeSummaryTxtGroup(fid_txt, rc, 'Átlag ± Szórás', rc.avg_table, rc.std_table);
        if k < numel(records)
            fprintf(fid_txt, '\r\n');
        end
    end
    fclose(fid_txt);

    % 2. Szabványos (tizedespontos) .csv összesítő gépi feldolgozáshoz
    csv_out = fullfile(results_root, 'osszesitett_eredmenyek.csv');
    fid_csv = fopen(csv_out, 'w', 'n', 'UTF-8');
    fprintf(fid_csv, 'case_id,case_tag,mode,train_type,sim_type,num_runs,metric,DNN_mean,DNN_std,PINN_KNOWN_mean,PINN_KNOWN_std,PINN_UNKNOWN_mean,PINN_UNKNOWN_std\r\n');
    for k = 1:numel(records)
        rc = records(k);
        for r = 1:numel(rc.row_names)
            fprintf(fid_csv, '%d,%s,%s,%s,%s,%d,"%s",%s,%s,%s,%s,%s,%s\r\n', ...
                rc.id, rc.tag, rc.mode, rc.train, rc.sim, rc.num_runs, rc.row_names{r}, ...
                fmtCsvNum(rc.avg_table(r,1)), fmtCsvNum(rc.std_table(r,1)), ...
                fmtCsvNum(rc.avg_table(r,2)), fmtCsvNum(rc.std_table(r,2)), ...
                fmtCsvNum(rc.avg_table(r,3)), fmtCsvNum(rc.std_table(r,3)));
        end
    end
    fclose(fid_csv);

    % 3. Közvetlenül LaTeX-be illeszthető booktabs összesítő (.tex)
    tex_out = fullfile(results_root, 'osszesitett_eredmenyek.tex');
    fid_tex = fopen(tex_out, 'w', 'n', 'UTF-8');
    fprintf(fid_tex, '%% Automatikusan generált központi LaTeX eredménytáblázatok (Interpoláció és Extrapoláció)\n');
    fprintf(fid_tex, '%% Szükséges csomagok a main.tex-ben: booktabs, multirow, graphicx\n\n');

    interp_mask = strcmp({records.mode}, 'interp');
    extrap_mask = strcmp({records.mode}, 'extrap');

    if any(interp_mask)
        writeModeLatexSummary(fid_tex, records(interp_mask), ...
            'Az interpolációs vizsgálati esetek összesített eredményei (átlag $\pm$ futások szórása)', ...
            'tab:interp_osszesitett');
        fprintf(fid_tex, '\n');
    end
    if any(extrap_mask)
        writeModeLatexSummary(fid_tex, records(extrap_mask), ...
            'Az extrapolációs vizsgálati esetek összesített eredményei (átlag $\pm$ futások szórása)', ...
            'tab:extrap_osszesitett');
    end
    fclose(fid_tex);

    fprintf('[+] Központi összesítők frissítve (%d eset): %s | .csv | .tex\n', numel(records), txt_out);
end

function writeSummaryTxtGroup(fid, rc, stat_label, tbl_main, tbl_std)
    for r = 1:numel(rc.row_names)
        cells = cell(1, 3);
        for c = 1:3
            if isempty(tbl_std)
                cells{c} = fmtHuNum(tbl_main(r, c));
            else
                if isnan(tbl_main(r, c))
                    cells{c} = '-';
                elseif isnan(tbl_std(r, c))
                    cells{c} = fmtHuNum(tbl_main(r, c));
                else
                    cells{c} = sprintf('%s ± %s', fmtHuNum(tbl_main(r, c)), fmtHuNum(tbl_std(r, c)));
                end
            end
        end
        fprintf(fid, '%s\t%s\t%s\t%s\t%d\t%s\t%s\t%s\t%s\t%s\r\n', ...
            rc.tag, rc.mode, rc.train, rc.sim, rc.num_runs, stat_label, rc.row_names{r}, ...
            cells{1}, cells{2}, cells{3});
    end
end

function writeModeLatexSummary(fid, mode_records, cap_str, lbl_str)
    fprintf(fid, '\\begin{table}[htbp]\n');
    fprintf(fid, '\t\\centering\n');
    fprintf(fid, '\t\\caption{%s}\n', cap_str);
    fprintf(fid, '\t\\label{%s}\n', lbl_str);
    fprintf(fid, '\t\\renewcommand{\\arraystretch}{1.18}\n');
    fprintf(fid, '\t\\resizebox{\\textwidth}{!}{%%\n');
    fprintf(fid, '\t\t\\begin{tabular}{l l r r r}\n');
    fprintf(fid, '\t\t\t\\toprule\n');
    fprintf(fid, '\t\t\t\\textbf{Konfiguráció (Tanítás $\\to$ Teszt)} & \\textbf{Metrika} & \\textbf{DNN (\\texttt{net})} & \\textbf{\\texttt{PINN\\_KNOWN}} & \\textbf{\\texttt{PINN\\_UNKNOWN}} \\\\\n');
    fprintf(fid, '\t\t\t\\midrule\n');

    for k = 1:numel(mode_records)
        rc = mode_records(k);
        n_rows = numel(rc.row_names);
        pair_lbl = sprintf('\\texttt{%s} $\\to$ \\texttt{%s} ($n=%d$)', ...
            strrep(rc.train, '_', '\_'), strrep(rc.sim, '_', '\_'), rc.num_runs);

        for r = 1:n_rows
            if r == 1
                col1 = sprintf('\\multirow{%d}{*}{%s}', n_rows, pair_lbl);
            else
                col1 = '';
            end
            m_lbl = strrep(strrep(rc.row_names{r}, '%', '\%'), '_', '\_');
            c1 = fmtLatexMeanStd(rc.avg_table(r, 1), rc.std_table(r, 1));
            c2 = fmtLatexMeanStd(rc.avg_table(r, 2), rc.std_table(r, 2));
            c3 = fmtLatexMeanStd(rc.avg_table(r, 3), rc.std_table(r, 3));
            fprintf(fid, '\t\t\t%s & %s & %s & %s & %s \\\\\n', col1, m_lbl, c1, c2, c3);
        end

        if k < numel(mode_records)
            fprintf(fid, '\t\t\t\\midrule\n');
        end
    end

    fprintf(fid, '\t\t\t\\bottomrule\n');
    fprintf(fid, '\t\t\\end{tabular}%%\n');
    fprintf(fid, '\t}\n');
    fprintf(fid, '\\end{table}\n');
end

function s = fmtHuNum(v)
    if isnan(v)
        s = '-';
    else
        s = strrep(sprintf('%.2f', v), '.', ',');
    end
end

function s = fmtCsvNum(v)
    if isnan(v)
        s = '';
    else
        s = sprintf('%.4f', v);
    end
end

function s = fmtLatexMeanStd(m_v, s_v)
    if isnan(m_v)
        s = '--';
    elseif isnan(s_v)
        s = ['$', strrep(sprintf('%.2f', m_v), '.', '{,}'), '$'];
    else
        ms = strrep(sprintf('%.2f', m_v), '.', '{,}');
        ss = strrep(sprintf('%.2f', s_v), '.', '{,}');
        s = sprintf('$%s \\pm %s$', ms, ss);
    end
end
