function ds = unpack_dataset(source_id)
    switch lower(string(source_id))
        case {"standard", "cm_data_standard.mat"}
            mat_file = "CM_data_standard.mat";
            ds_label = "standard";
        case {"unstable", "cm_data_unstable.mat"}
            mat_file = "CM_data_unstable.mat";
            ds_label = "unstable";
        otherwise
            error('Ismeretlen adathalmaz-azonosító: %s ("standard" vagy "unstable" megengedett)', string(source_id));
    end

    base_dir = fileparts(mfilename('fullpath'));
    if isempty(base_dir), base_dir = pwd; end
    mat_path = fullfile(base_dir, mat_file);

    assert(isfile(mat_path), 'Nem található a fájl: %s', mat_path);
    loaded = load(mat_path, 'data');
    data   = loaded.data;

    assert(size(data, 1) == 24, ...
        'Váratlan csatornaszám a(z) %s fájlban: %d (elvárt: 24 sor).', mat_path, size(data, 1));

    fprintf('   [unpack_dataset] Betöltve: %s (%d csatorna x %d minta)\n', ...
        mat_path, size(data, 1), size(data, 2));

    % Egységes 24 csatornás CarMaker kimeneti struktúra:
    %  1: t | 2: vx | 3: vy | 4: ax | 5: ay | 6: az
    %  7..10: FyFL..FyRR | 11..14: SlipAngleFL..RR | 15..16: SideSlip, SideSlipVel
    %  17: YawVel | 18: YawRate | 19: YawAcc | 20: SteerAngle | 21..24: FzFL..FzRR
    t  = data(1, :)';
    vx = data(2, :)';
    vy = data(3, :)';
    ax = data(4, :)';
    ay = data(5, :)';
    az = data(6, :)';

    FyFL = data(7,  :)';
    FyFR = data(8,  :)';
    FyRL = data(9,  :)';
    FyRR = data(10, :)';

    YawRate    = data(18, :)';
    YawAcc     = data(19, :)';
    SteerAngle = data(20, :)';

    ds.file    = mat_file;
    ds.label   = ds_label;
    ds.t       = t;
    ds.az      = az;
    ds.YawRate = YawRate;
    ds.X       = [vy, vx, ay, ax, SteerAngle, YawRate, YawAcc, az];
    ds.Y       = [FyFL, FyFR, FyRL, FyRR];
end
