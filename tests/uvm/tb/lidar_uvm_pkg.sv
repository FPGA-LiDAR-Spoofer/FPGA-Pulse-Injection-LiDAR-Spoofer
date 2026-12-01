`timescale 1ns / 1ps

package lidar_uvm_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef enum {
        EVT_LIDAR_TX,
        EVT_LIDAR_IN,
        EVT_SPOOF_OUT,
        EVT_OVERLAP_RISE
    } lidar_evt_e;

    `include "agent/lidar_cfg.sv"
    `include "sequences/lidar_seq_item.sv"
    `include "sequences/lidar_seq_lib.sv"
    `include "agent/lidar_driver.sv"
    `include "agent/lidar_monitor.sv"
    `include "agent/lidar_sequencer.sv"
    // `include "env/lidar_scoreboard.sv"
    // `include "env/lidar_coverage.sv"
    `include "env/lidar_trace_logger.sv"
    `include "agent/lidar_agent.sv"
    `include "env/lidar_env.sv"
    `include "tests/lidar_base_test.svh"
    `include "tests/lidar_test_lib.sv"
endpackage