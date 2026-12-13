`timescale 1ns / 1ps

// UVM top for the LUT-driven spoofer (delay_ctrl + delay_lut depth map).
// Mirrors tb_top but swaps the DUT: the per-slot apparent range comes from
// shape_lut.mem, not from a single DELAY_TICKS parameter. Reuses the existing
// lidar_if / driver / monitor / trace_logger unchanged.
//
// $readmemh resolves shape_lut.mem relative to the xsim run directory
// (sim/behav/uvm), where the Makefile's shape-gen step writes it.
// LUT_FRAME_DEPTH is generated next to shape_lut.mem by the depth-map generator
// (lut_frame.svh) so the frame width can grow with the object without passing an
// xelab generic (which cannot cross the Vivado .bat wrappers in Git Bash).
`ifndef LUT_FRAME_DEPTH
 `include "lut_frame.svh"
`endif
`ifndef LUT_FRAME_DEPTH
 `define LUT_FRAME_DEPTH 800
`endif

module lut_tb_top #(
    parameter real   CLK_PERIOD_NS     = 4.0,              // 250 MHz -> 4 ns/tick
    parameter int    PULSE_WIDTH_TICKS = 3,                // 12 ns output pulse
    parameter int    DEPTH             = `LUT_FRAME_DEPTH, // cycles * channels
    parameter string INIT_FILE         = "shape_lut.mem"
);
    import uvm_pkg::*;
    import lidar_uvm_pkg::*;
    `include "uvm_macros.svh"
    `define UVM_STRINGIFY(value) `"value`"

    // Clock
    logic clk;
    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD_NS / 2.0) clk = ~clk;
    end

    // Reset
    logic rst_n;
    initial begin
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
    end

    // Virtual interface
    lidar_if vif (.clk(clk), .rst_n(rst_n));

    // overlap_flag is a ping_pong concept; delay_ctrl does not produce one.
    assign vif.overlap_flag = 1'b0;

    // DUT
    delay_ctrl #(
        .PULSE_WIDTH_TICKS (PULSE_WIDTH_TICKS),
        .DEPTH             (DEPTH),
        .INIT_FILE         (INIT_FILE)
    ) dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .lidar_pulse_i (vif.lidar_pulse),
        .spoof_pulse_o (vif.spoof_pulse),
        .busy          ()
    );

    // UVM config + test start
    initial begin
        uvm_config_db#(virtual lidar_if)::set(null, "*", "vif", vif);
        uvm_config_db#(real)::set(null, "*", "CLK_PERIOD_NS",     CLK_PERIOD_NS);
        uvm_config_db#(int)::set(null, "*", "PULSE_WIDTH_TICKS", PULSE_WIDTH_TICKS);
        // delay_ctrl has no single delay/cooldown; publish 0 so base_test get()s are defined.
        uvm_config_db#(int)::set(null, "*", "DELAY_TICKS",    0);
        uvm_config_db#(int)::set(null, "*", "COOLDOWN_TICKS", 0);
        // delay_ctrl has no overlap_flag -> monitor skips the overlap thread.
        uvm_config_db#(int)::set(null, "*", "HAS_OVERLAP_FLAG", 0);
        // Enable the depth-map scoreboard and tell it which map/size to expect.
        uvm_config_db#(int)::set(null, "*", "CHECK_DEPTH_MAP", 1);
        uvm_config_db#(int)::set(null, "*", "LUT_DEPTH",       DEPTH);
        uvm_config_db#(string)::set(null, "*", "DEPTH_MAP_FILE", INIT_FILE);
        // Firing-cycle count follows the depth map: NUM_CYCLES = DEPTH / channels.
        // A wider depth map (larger DEPTH generic) therefore plays back as more
        // azimuth cycles, so wide objects fit without adding a new test.
        uvm_config_db#(int)::set(null, "*", "NUM_CYCLES", DEPTH / 16);

        run_test(`UVM_STRINGIFY(`UVM_TEST));
    end

    `undef UVM_STRINGIFY
endmodule : lut_tb_top
