function Err = physics_loss(vx, ay, psi_p, psi_pp, SteerAngle, Fy_in, params)
    m = params.m; Iz = params.Iz; g = params.g;
    axle_dist_F = params.axle_dist_F; axle_dist_R = params.axle_dist_R;
    axle_dist = params.axle_dist; w_F = params.w_F;

    c_d = cos(SteerAngle);
    s_d = sin(SteerAngle);

    Fy_F_sum = Fy_in(1, :) + Fy_in(2, :);
    Fy_R_sum = Fy_in(3, :) + Fy_in(4, :);

    % CarMaker ay már a teljes oldalgyorsulás (tartalmazza a vx * psi_p tagot)
    R1 = m .* ay - (Fy_F_sum .* c_d + Fy_R_sum);

    R2 = Iz .* psi_pp - axle_dist_F .* (Fy_F_sum .* c_d) ...
         + axle_dist_R .* Fy_R_sum ...
         + (w_F / 2) .* (Fy_in(2, :) - Fy_in(1, :)) .* s_d;

    Err = (R1 ./ (m .* g)).^2 + (R2 ./ (m .* g .* axle_dist)).^2;
end
