`timescale 1ns / 1ps

// =============================================================================
// delay_ctrl  --  LUT-driven ("object in memory") spoof controller
//
// Plays back a depth map stored in delay_lut. Each incoming laser shot
// (one trig_valid pulse) consumes exactly one LUT slot:
//
//   slot = { fire_en, tof_ticks[8:0] }
//     fire_en == 0 : emit no spoof in this direction, just advance the pointer
//     fire_en == 1 : wait tof_ticks, then emit a PULSE_WIDTH_TICKS-wide pulse
//                    (tof_ticks sets the apparent RANGE of the fake surface)
//
// Free-running: one slot advance per trigger, frame_reset tied low. In the UVM
// flow the firing sequence is slot = cyc*NUM_CH + ch, so LUT slot 0 aligns to
// shot 0 deterministically and the whole depth map plays back in order.
//
// Prefetch contract with delay_lut: word_q always holds the CURRENT slot;
// next_slot_i is pulsed only AFTER the slot has been used, giving the registered
// read a cycle (in practice hundreds) to settle before the next trigger.
// =============================================================================
module delay_ctrl #(
    parameter int PULSE_WIDTH_TICKS = 3,              // spoof pulse HIGH width (ticks)
    parameter int DEPTH             = 800,            // LUT depth = num_cycles * num_channels
    parameter     INIT_FILE         = "shape_lut.mem" // $readmemh depth map
)(
    input  logic clk,              // fast system clock (e.g. 250 MHz -> 4 ns/tick)
    input  logic rst_n,            // active-low async reset
    input  logic lidar_pulse_i,    // async digital pulse from TIA + comparator
    output logic spoof_pulse_o,    // trigger pulse to laser diode
    output logic busy              // high whenever NOT in IDLE (debug/overlap hook)
);

    // ------------------------------------------------------------
    // Shared synchronizer + rising-edge detector
    // ------------------------------------------------------------
    logic trig_valid;

    trigger_capture u_trigger_capture (
        .clk           (clk),
        .rst_n         (rst_n),
        .lidar_pulse_i (lidar_pulse_i),
        .trig_valid    (trig_valid)
    );

    // ------------------------------------------------------------
    // Depth-map LUT (free-running: frame_reset tied low)
    // ------------------------------------------------------------
    logic        next_slot;
    logic        fire_en;
    logic [8:0]  tof_ticks;

    delay_lut #(
        .DEPTH     (DEPTH),
        .INIT_FILE (INIT_FILE)
    ) u_delay_lut (
        .clk           (clk),
        .rst_n         (rst_n),
        .next_slot_i   (next_slot),
        .frame_reset_i (1'b0),
        .fire_en_o     (fire_en),
        .tof_ticks_o   (tof_ticks)
    );

    // ------------------------------------------------------------
    // Per-shot firing FSM
    // ------------------------------------------------------------
    typedef enum logic [1:0] {
        IDLE,
        WAIT_DELAY,
        FIRE_PULSE
    } state_t;

    state_t     state;
    logic [9:0] timer_cnt;

    assign busy = (state != IDLE);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= IDLE;
            timer_cnt     <= '0;
            spoof_pulse_o <= 1'b0;
            next_slot     <= 1'b0;
        end else begin
            next_slot <= 1'b0;   // default: single-cycle advance pulse

            case (state)
                IDLE: begin
                    spoof_pulse_o <= 1'b0;
                    if (trig_valid) begin
                        if (fire_en) begin
                            if (tof_ticks == 9'd0) begin
                                // fire immediately (range below one-tick resolution)
                                spoof_pulse_o <= 1'b1;
                                timer_cnt     <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                                state         <= FIRE_PULSE;
                            end else begin
                                timer_cnt <= {1'b0, tof_ticks} - 1'b1;
                                state     <= WAIT_DELAY;
                            end
                        end else begin
                            // no spoof in this direction: consume the slot only
                            next_slot <= 1'b1;
                        end
                    end
                end

                WAIT_DELAY: begin
                    if (timer_cnt == 10'd0) begin
                        spoof_pulse_o <= 1'b1;
                        timer_cnt     <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                        state         <= FIRE_PULSE;
                    end else begin
                        timer_cnt <= timer_cnt - 1'b1;
                    end
                end

                FIRE_PULSE: begin
                    if (timer_cnt == 10'd0) begin
                        spoof_pulse_o <= 1'b0;
                        next_slot     <= 1'b1;   // advance AFTER using the slot
                        state         <= IDLE;
                    end else begin
                        timer_cnt <= timer_cnt - 1'b1;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule : delay_ctrl
