`timescale 1ns / 1ps

module trigger_capture (
    input  logic clk,
    input  logic rst_n,
    input  logic lidar_pulse_i,   // async, from TIA + comparator
    output logic trig_valid       // true one-cycle pulse on rising edge
);

logic sync_out;

sync_2ff #(.WIDTH(1)) u_sync (
    .clk      (clk),
    .rst_n    (rst_n),
    .async_in (lidar_pulse_i),
    .sync_out (sync_out)
);

edge_detector u_edge (
    .clk          (clk),
    .rst_n        (rst_n),
    .sig_in       (sync_out),
    .rising_edge  (trig_valid),
    .falling_edge ()              // unused
);

endmodule