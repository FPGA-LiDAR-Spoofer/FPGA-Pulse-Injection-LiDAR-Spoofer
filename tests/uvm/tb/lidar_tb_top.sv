`timescale 1ns / 1ps

module tb_top;
    import uvm_pkg::*;
    import lidar_uvm_pkg::*;
    `include "uvm_macros.svh"

    // --- Configurable DUT Parameters ---
    localparam realtime CLK_PERIOD_NS = 4.0; // 250 MHZ = 4ns period
    localparam int DELAY_TICKS        = 600;
    localparam int PULSE_WIDTH_TICKS  = 3;
    localparam int COOLDOWN_TICKS     = 250;

    // Clock Generation
    logic clk;
    initial begin
        clk = 1'b0;
        forever begin
            #(CLK_PERIOD_NS / 2.0) clk = ~clk;
        end
    end

    // Reset generation
    logic rst_n;
    initial begin
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
    end

    // Virtual Interface
    lidar_if vif (.clk(clk), .rst_n(rst_n));

    // DUT Instantiation
    ping_pong_ctrl #(
        .DELAY_TICKS       (DELAY_TICKS),
        .PULSE_WIDTH_TICKS (PULSE_WIDTH_TICKS),
        .COOLDOWN_TICKS    (COOLDOWN_TICKS)
    ) dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .lidar_pulse_i (vif.lidar_pulse),
        .spoof_pulse_o (vif.spoof_pulse),
        .overlap_flag  (vif.overlap_flag)
    );

    // UVM Configuration and Test Start
    initial begin
        // Interface and DUT Parameter Config DB Setting
        uvm_config_db#(virtual lidar_if)::set(null, "*", "vif", vif);
        uvm_config_db#(real)::set(null, "*", "CLK_PERIOD_NS",     CLK_PERIOD_NS);
        uvm_config_db#(int)::set(null, "*", "DELAY_TICKS",       DELAY_TICKS);
        uvm_config_db#(int)::set(null, "*", "PULSE_WIDTH_TICKS", PULSE_WIDTH_TICKS);
        uvm_config_db#(int)::set(null, "*", "COOLDOWN_TICKS",    COOLDOWN_TICKS);

        // Runs whichever test is passed via -testplusarg "UVM_TESTNAME=..."
        run_test("vlp16_sanity_test");
    end

endmodule : tb_top