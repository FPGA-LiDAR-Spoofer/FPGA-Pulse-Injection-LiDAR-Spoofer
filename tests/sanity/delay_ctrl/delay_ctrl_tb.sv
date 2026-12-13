`timescale 1ns / 1ps

// Smoke test for the LUT-driven delay_ctrl. Drives one async "laser" pulse per
// LUT slot and checks that fire slots emit a spoof at the expected delay and
// no-fire slots stay silent. Uses tests/sanity/delay_ctrl/shape_small.mem
// (DEPTH=8). Delay model: spoof rises ~ (SYNC + tof_ticks) cycles after the
// input pulse, where SYNC = 3 (2-FF sync + edge detect + FSM accept).
module delay_ctrl_tb;

    localparam int    DEPTH       = 8;
    localparam int    PW_TICKS    = 3;
    localparam real   TICK_NS     = 4.0;      // 250 MHz
    localparam int    SYNC_TICKS  = 3;
    localparam string MEM_FILE    = "../tests/sanity/delay_ctrl/shape_small.mem";

    // Expected per-slot {fire, tof_ticks} mirroring shape_small.mem (filled below)
    int exp_fire [0:DEPTH-1];
    int exp_tof  [0:DEPTH-1];

    logic clk = 0;
    logic rst_n;
    logic lidar_pulse;
    logic spoof_pulse;
    logic busy;

    always #(TICK_NS/2.0) clk = ~clk;

    delay_ctrl #(
        .PULSE_WIDTH_TICKS (PW_TICKS),
        .DEPTH             (DEPTH),
        .INIT_FILE         (MEM_FILE)
    ) dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .lidar_pulse_i (lidar_pulse),
        .spoof_pulse_o (spoof_pulse),
        .busy          (busy)
    );

    int errors = 0;

    // Background spoof-pulse monitor (avoids fork/disable, which Icarus mishandles)
    int      spoof_count = 0;
    realtime t_spoof_last;
    always @(posedge spoof_pulse) begin
        t_spoof_last = $realtime;
        spoof_count++;
    end

    // Measure one slot: pulse the input, then watch for a spoof within a window.
    task automatic run_slot(input int slot);
        realtime t_pulse, t_spoof, meas_delay, exp_delay;
        int      count0;
        bit      got_spoof;
        begin
            count0  = spoof_count;
            t_pulse = $realtime;
            lidar_pulse = 1'b1;
            #(10.0);                 // 10 ns laser pulse
            lidar_pulse = 1'b0;

            #(300.0);                // listening window for this slot
            got_spoof = (spoof_count > count0);
            t_spoof   = t_spoof_last;

            if (exp_fire[slot]) begin
                if (!got_spoof) begin
                    $display("  [FAIL] slot %0d: expected spoof, saw none", slot);
                    errors++;
                end else begin
                    meas_delay = t_spoof - t_pulse;
                    exp_delay  = (SYNC_TICKS + exp_tof[slot]) * TICK_NS;
                    $display("  [ ok ] slot %0d: fire  tof=%0d  delay meas=%.1fns exp~%.1fns",
                             slot, exp_tof[slot], meas_delay, exp_delay);
                    if (meas_delay < exp_delay - 2.0*TICK_NS ||
                        meas_delay > exp_delay + 2.0*TICK_NS) begin
                        $display("  [FAIL] slot %0d: delay %.1fns outside exp %.1fns +/- 8ns",
                                 slot, meas_delay, exp_delay);
                        errors++;
                    end
                end
            end else begin
                if (got_spoof) begin
                    $display("  [FAIL] slot %0d: expected NO spoof, saw one at %.1fns",
                             slot, t_spoof - t_pulse);
                    errors++;
                end else begin
                    $display("  [ ok ] slot %0d: no-fire, silent as expected", slot);
                end
            end

            // gap before next slot so the FSM returns to IDLE and the LUT settles
            #(100.0);
        end
    endtask

    initial begin
        $dumpfile("delay_ctrl_tb.vcd");
        $dumpvars(0, delay_ctrl_tb);

        // shape_small.mem: slots 0,2,3,5,6 fire; 1,4,7 silent
        exp_fire[0]=1; exp_tof[0]=10;
        exp_fire[1]=0; exp_tof[1]=0;
        exp_fire[2]=1; exp_tof[2]=20;
        exp_fire[3]=1; exp_tof[3]=5;
        exp_fire[4]=0; exp_tof[4]=0;
        exp_fire[5]=1; exp_tof[5]=0;
        exp_fire[6]=1; exp_tof[6]=30;
        exp_fire[7]=0; exp_tof[7]=0;

        lidar_pulse = 1'b0;
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);

        $display("=== delay_ctrl LUT playback smoke test (DEPTH=%0d) ===", DEPTH);
        for (int s = 0; s < DEPTH; s++) run_slot(s);

        if (errors == 0)
            $display("=== PASS: all %0d slots behaved as expected ===", DEPTH);
        else
            $display("=== FAIL: %0d error(s) ===", errors);

        $finish;
    end

endmodule : delay_ctrl_tb
