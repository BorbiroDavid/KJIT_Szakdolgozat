%% Teszt jármű statikus paraméterei [Tesla Model S P85, RWD]
m = 2108.00;    % kg
Iz = 3954.288;  % kg*m^2
axle_dist_F = 1.470; % m
axle_dist_R = 1.500; % m
axle_dist   =   2.970; % m
hCoG = 0.460; % m

r_rollF = 0.5; %[-] Tengelyátterhelődési paraméterek (közelítés: 0.5-0.5)
r_rollR = 0.5; %[-]

w_F = 1.662; % m Nyomtávok
w_R = 1.700; % m

g = 9.81; %m/s^2

%% Gumikarakterisztika MFeval minta alapján

load('RT_245_35R21_fitted.mat', 'p_fit');
Fz_0 = 5150;  % A vizsgált kerék statikus terhelése [N]
% Munkapont: alpha = 0, kappa = 0, gamma = 0, phit = 0, Vx = 15 m/s
input_0 = [Fz_0, 0, 0, 0, 0, 15];
useMode = 111;

out_0 = mfeval(p_fit, input_0, useMode);
C_f = abs(out_0(26)); % 26. oszlop: Kya oldalkúszási merevség [N/rad]

out_pos = mfeval(p_fit, [Fz_0, 0,  0.05, 0, 0, 15], useMode);
out_neg = mfeval(p_fit, [Fz_0, 0, -0.05, 0, 0, 15], useMode);
mf_sign = sign(out_pos(2) - out_neg(2));
if mf_sign == 0
    mf_sign = 1;
end

%PHYSCS_TYPE = 0, ha ismerjük a gumikarakterisztikát
%PHYSCS_TYPE = 1, ha NEM ismerjük a gumikarakterisztikát
PHYSICS_TYPE = 1;

params = struct('m', m, 'Iz', Iz, 'Fz_0', Fz_0, ...
    'axle_dist_F', axle_dist_F, 'axle_dist_R', axle_dist_R, 'axle_dist', axle_dist, ...
    'hCoG', hCoG, 'r_rollF', r_rollF, 'r_rollR', r_rollR, ...
    'w_F', w_F, 'w_R', w_R, 'g', g, ...
    'p_fit', p_fit, 'C_f', C_f, 'mf_sign', mf_sign, 'PHYSICS_TYPE', PHYSICS_TYPE);

