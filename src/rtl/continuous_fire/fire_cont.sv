`timescale 1ns / 1ps

module fire_cont #(
    parameter int DELAY_TICKS       = 0,   // 0 = fire immediately on rx_rise; >0 = wait N ticks
    parameter int PULSE_WIDTH_TICKS = 2,   // Duration to hold spoof_pulse_o = 1 (e.g., 2 ticks = 8ns @ 250MHz)
    parameter int SEQUENCE_DELAY    = 10  // time between spoofing sequences
)(
    input  logic clk,          // Fast system clock (e.g., 250 MHz -> 4 ns period)
    input  logic rst_n,        // Active-low reset
    // input logic reset, // FOR TESTING
    input  logic lidar_pulse_i,   // Asynchronous digital pulse from comparator
    output logic spoof_pulse_o  // Trigger pulse to laser diode
);

// FOR TESTING
// logic rst_n;
// assign rst_n = ~reset;

// // -------------------------------------------------------------------------
// // 2-FF Synchronizer & Rising-Edge Detector
// // -------------------------------------------------------------------------
// logic rx_rise;
// logic rx_sync;

// always_ff @(posedge clk or negedge rst_n) begin
//     if (!rst_n) begin
//         rx_sync <= 1'b0;
//         rx_rise <= 1'b0;
//     end else begin
//         rx_sync <= lidar_pulse_i;
//         // Next clock cycle, rx_rise gets stable value from rx_sync
//         rx_rise <= rx_sync;
//     end
// end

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


typedef enum logic [1:0] {
    IDLE,
    FIRE_REPEAT,
    WAIT_DELAY,
    SEQUENCE_WAIT
} state_t;

state_t     state;
logic [9:0] timer_cnt;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        timer_cnt <= '0;
        spoof_pulse_o <= 1'b0;
    end else begin
        case (state) 
            IDLE: begin
                // if (rx_rise) begin
                if (trig_valid) begin
                    if (DELAY_TICKS > 0) begin
                        timer_cnt <= DELAY_TICKS[9:0] - 1'b1;
                        state <= WAIT_DELAY;
                    end else begin
                        spoof_pulse_o <= 1'b1;
                        timer_cnt <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                        state <= FIRE_REPEAT;   
                    end               
                end
            end

            WAIT_DELAY: begin
                if (timer_cnt == 10'd0) begin
                    spoof_pulse_o <= 1'b1;
                    timer_cnt <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                    state <= FIRE_REPEAT;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            FIRE_REPEAT: begin
                if (timer_cnt == 10'd0) begin
                    timer_cnt <= SEQUENCE_DELAY[9:0] - 1'b1;
                    spoof_pulse_o <= 1'b0;
                    state <= SEQUENCE_WAIT;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            SEQUENCE_WAIT: begin
                if (timer_cnt == 10'd0) begin
                    spoof_pulse_o <= 1'b1;
                    timer_cnt <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                    state <= FIRE_REPEAT;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end
        endcase
    end
end

endmodule