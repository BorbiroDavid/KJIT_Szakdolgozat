function ds = unpack_dataset(source_id, ay_max)
    if nargin < 2
        ay_max = 8.0; % Maximálisan megengedett |ay| [m/s^2]
    end

    switch lower(string(source_id))
        case {"standard", "neu", "cm_data_neu_v3.mat", "cm_data_standard.mat"}
            mat_file = "CM_data_neu_v3.mat";
            ds_label = "standard";
        case {"unstable", "own", "cm_data_own-v2.mat", "cm_data_unstable.mat"}
            mat_file = "CM_data_own-v2.mat";
            ds_label = "unstable";
        otherwise
            mat_file = string(source_id);
            ds_label = erase(mat_file, ".mat");
    end

    assert(exist(mat_file, 'file') == 2, 'Nem található a fájl: %s', mat_file);
    loaded = load(mat_file);
    data = loaded.data;
    n_rows = size(data, 1);

    t  = data(1,:)';
    vx = data(2,:)';  vy = data(3,:)';
    ax = data(4,:)';  ay = data(5,:)';

    FyFL = data(6,:)'; FyFR = data(7,:)';
    FyRL = data(8,:)'; FyRR = data(9,:)';

    if n_rows == 23
        % CM_data_neu_v3.mat (standard)
        YawRate    = data(17,:)';
        YawAcc     = data(18,:)';
        SteerAngle = data(19,:)';
    elseif n_rows == 21
        % CM_data_own-v2.mat (unstable)
        YawRate    = data(15,:)';
        YawAcc     = data(16,:)';
        SteerAngle = data(17,:)';
    else
        error('Ismeretlen adatformátum (%d sor): %s', n_rows, mat_file);
    end

    X = [vy, vx, ay, ax, SteerAngle, YawRate, YawAcc];
    Y = [FyFL, FyFR, FyRL, FyRR];

    keep = abs(ay) <= abs(ay_max);

    ds.file    = mat_file;
    ds.label   = ds_label;
    ds.t       = t(keep);
    ds.YawRate = YawRate(keep);
    ds.X       = X(keep, :);
    ds.Y       = Y(keep, :);
end
