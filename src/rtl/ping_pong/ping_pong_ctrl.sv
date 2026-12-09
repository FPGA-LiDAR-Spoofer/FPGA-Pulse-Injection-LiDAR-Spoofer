`timescale 1ns / 1ps

module ping_pong_ctrl #(
    parameter int DELAY_TICKS       = 0,
    parameter int PULSE_WIDTH_TICKS = 3,
    parameter int GAP_TICKS         = 10,
    parameter int NUM_PULSES_WIDTH  = 8
)(
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        lidar_pulse_i,  // raw async trigger
    input  logic                        inhibit,        // from thermal_guard, shared across both legs
    input  logic [NUM_PULSES_WIDTH-1:0] num_pulses,     // shared burst-length config
    output logic                        spoof_pulse_o,  // final pulse to GaN driver
    output logic                        overlap_flag    // debug: both legs occupied when a trigger arrived
);

// -------------------------------------------------------------------------
// Single shared synchronizer + edge detector
// -------------------------------------------------------------------------
logic trig_valid;

trigger_capture u_trigger_capture (
    .clk           (clk),
    .rst_n         (rst_n),
    .lidar_pulse_i (lidar_pulse_i),
    .trig_valid    (trig_valid)
);

// -------------------------------------------------------------------------
// Toggle: decides which leg catches the NEXT trigger
// -------------------------------------------------------------------------
logic toggle;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) toggle <= 1'b0;
    else if (trig_valid) toggle <= ~toggle;
end

logic trig_a, trig_b;
assign trig_a = trig_valid & ~toggle;
assign trig_b = trig_valid &  toggle;

// -------------------------------------------------------------------------
// Leg A: delay -> output gen
// -------------------------------------------------------------------------
logic delayed_trig_a, fsm_busy_a, out_busy_a, ttl_a;

firing_fsm #(
    .DELAY_TICKS (DELAY_TICKS)
) u_fsm_a (
    .clk            (clk),
    .rst_n          (rst_n),
    .trig_in        (trig_a),
    .delayed_trig_o (delayed_trig_a),
    .busy           (fsm_busy_a)
);

trigger_output_gen #(
    .PULSE_WIDTH_TICKS (PULSE_WIDTH_TICKS),
    .GAP_TICKS         (GAP_TICKS),
    .NUM_PULSES_WIDTH  (NUM_PULSES_WIDTH)
) u_out_a (
    .clk          (clk),
    .rst_n        (rst_n),
    .delayed_trig (delayed_trig_a),
    .inhibit      (inhibit),
    .num_pulses   (num_pulses),
    .ttl_out      (ttl_a),
    .busy         (out_busy_a)
);

logic busy_a;
assign busy_a = fsm_busy_a | out_busy_a;

// -------------------------------------------------------------------------
// Leg B: delay -> output gen (identical structure)
// -------------------------------------------------------------------------
logic delayed_trig_b, fsm_busy_b, out_busy_b, ttl_b;

firing_fsm #(
    .DELAY_TICKS (DELAY_TICKS)
) u_fsm_b (
    .clk            (clk),
    .rst_n          (rst_n),
    .trig_in        (trig_b),
    .delayed_trig_o (delayed_trig_b),
    .busy           (fsm_busy_b)
);

trigger_output_gen #(
    .PULSE_WIDTH_TICKS (PULSE_WIDTH_TICKS),
    .GAP_TICKS         (GAP_TICKS),
    .NUM_PULSES_WIDTH  (NUM_PULSES_WIDTH)
) u_out_b (
    .clk          (clk),
    .rst_n        (rst_n),
    .delayed_trig (delayed_trig_b),
    .inhibit      (inhibit),
    .num_pulses   (num_pulses),
    .ttl_out      (ttl_b),
    .busy         (out_busy_b)
);

logic busy_b;
assign busy_b = fsm_busy_b | out_busy_b;

// -------------------------------------------------------------------------
// Combine outputs
// -------------------------------------------------------------------------
assign spoof_pulse_o = ttl_a | ttl_b;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) overlap_flag <= 1'b0;
    else        overlap_flag <= trig_valid & busy_a & busy_b;
end

endmodule