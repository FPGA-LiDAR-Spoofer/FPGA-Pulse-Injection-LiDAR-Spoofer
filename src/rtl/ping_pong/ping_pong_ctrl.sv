`timescale 1ns / 1ps

module ping_pong_crtl #(
    parameter int DELAY_TICKS       = 0,
    parameter int PULSE_WIDTH_TICKS = 2,
    parameter int COOLDOWN_TICKS    = 250
)(
    input  logic clk,
    input  logic rst_n,
    input  logic lidar_pulse_i,
    output logic spoof_pulse_o,
    output logic overlap_flag
);

// ------------------------------------------------------------
// Single shared syncrhonizer + edge detector
// ------------------------------------------------------------
logic trig_valid;

trigger_capture u_trigger_capture (
    .clk (clk),
    .rst_n (rst_n),
    .lidar_pulse_i (lidar_pulse_i),
    .trig_valid (trig_valid)
);

// ------------------------------------------------------------
// Toggle: decides which FSM captures the NEXT trigger
// ------------------------------------------------------------
logic toggle;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) toggle <= 1'b0;
    else if (trig_valid) toggle <= ~toggle;
end

// ------------------------------------------------------------
// Gate trig_valid to exactly one FSM per trigger
// ------------------------------------------------------------
logic trig_a, trig_b;
logic fire_a, fire_b;
logic busy_a, busy_b;

assign trig_a = trig_valid & ~toggle;
assign trig_b = trig_valid & toggle;

firing_fsm #(
    .DELAY_TICKS (DELAY_TICKS),
    .PULSE_WIDTH_TICKS (PULSE_WIDTH_TICKS),
    .COOLDOWN_TICKS    (COOLDOWN_TICKS)
) u_fsm_a (
    .clk           (clk),
    .rst_n         (rst_n),
    .trig_in       (trig_a),
    .spoof_pulse_o (fire_a),
    .busy          (busy_a)
);

firing_fsm #(
    .DELAY_TICKS       (DELAY_TICKS),
    .PULSE_WIDTH_TICKS (PULSE_WIDTH_TICKS),
    .COOLDOWN_TICKS    (COOLDOWN_TICKS)
) u_fsm_b (
    .clk           (clk),
    .rst_n         (rst_n),
    .trig_in       (trig_b),
    .spoof_pulse_o (fire_b),
    .busy          (busy_b)
);

// ------------------------------------------------------------
// Combine Outputs
// ------------------------------------------------------------
assign spoof_pulse_o = fire_a | fire_b;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) overlap_flag <= 1'b0;
    else overlap_flag <= trig_valid & busy_a & busy_b;
end
endmodule 