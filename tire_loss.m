function loss_tire = tire_loss(Y_pred_norm, Fy_din_norm, delta)
    abs_err = abs(Y_pred_norm - Fy_din_norm);
    step_loss = (abs_err <= delta) .* (0.5 * abs_err.^2) + ...
                (abs_err > delta) .* (delta * abs_err - 0.5 * delta^2);
    loss_tire = mean(step_loss, "all");
end
