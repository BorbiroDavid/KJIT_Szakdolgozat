function Fy_din = physics_model(vx, ax, vy, ay, psi_p, SteerAngle, params)
    m = params.m; g = params.g; hCoG = params.hCoG; Fz_0 = params.Fz_0;
    axle_dist_F = params.axle_dist_F; axle_dist_R = params.axle_dist_R; axle_dist = params.axle_dist;
    w_F = params.w_F; w_R = params.w_R; r_rollF = params.r_rollF; r_rollR = params.r_rollR;
    C_f = params.C_f;

    Fz_FL = 0.5 .* (m .* g .* (axle_dist_R ./ axle_dist) ...
        - m .* ax .* (hCoG ./ axle_dist)) - m .* ay .* (hCoG ./ w_F) .* r_rollF;
    Fz_FR = 0.5 .* (m .* g .* (axle_dist_R ./ axle_dist) ...
        - m .* ax .* (hCoG ./ axle_dist)) + m .* ay .* (hCoG ./ w_F) .* r_rollF;
    Fz_RL = 0.5 .* (m .* g .* (axle_dist_F ./ axle_dist) ...
        + m .* ax .* (hCoG ./ axle_dist)) - m .* ay .* (hCoG ./ w_R) .* r_rollR;
    Fz_RR = 0.5 .* (m .* g .* (axle_dist_F ./ axle_dist) ...
        + m .* ax .* (hCoG ./ axle_dist)) + m .* ay .* (hCoG ./ w_R) .* r_rollR;

    low_speed = abs(vx) < 1.0;
    vx_safe   = max(vx, 1.0);

    alpha_FL = SteerAngle - atan((vy + axle_dist_F .* psi_p) ./ max(vx_safe - (w_F / 2) .* psi_p, 1.0));
    alpha_FR = SteerAngle - atan((vy + axle_dist_F .* psi_p) ./ max(vx_safe + (w_F / 2) .* psi_p, 1.0));
    alpha_RL =            - atan((vy - axle_dist_R .* psi_p) ./ max(vx_safe - (w_R / 2) .* psi_p, 1.0));
    alpha_RR =            - atan((vy - axle_dist_R .* psi_p) ./ max(vx_safe + (w_R / 2) .* psi_p, 1.0));

    Fz_vec    = [Fz_FL;    Fz_FR;    Fz_RL;    Fz_RR];
    alpha_vec = [alpha_FL; alpha_FR; alpha_RL; alpha_RR];
    alpha_vec(:, low_speed) = 0;

    if params.PHYSICS_TYPE == 0
        N = numel(vx);
        Vx_vec = repmat(vx_safe, 4, 1);
        z = zeros(4 * N, 1);
        inputs = [Fz_vec(:), z, params.mf_sign .* alpha_vec(:), z, z, Vx_vec(:)];
        out_F = mfeval(params.p_fit, inputs, 111);
        Fy_din = reshape(out_F(:, 2), 4, N);
    elseif params.PHYSICS_TYPE == 1
        Fy_din = C_f .* (Fz_vec ./ Fz_0) .* alpha_vec;
    else
        error("Nem megfelelő PHYSICS_TYPE érték");
    end

    Fy_din(:, low_speed) = 0;
end
