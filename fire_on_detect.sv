`timescale 1ns / 1ps

module fire_on_detect #(
    parameter int DELAY_TICKS       = 0,   // 0 = fire immediately on rx_rise; >0 = wait N ticks
    parameter int PULSE_WIDTH_TICKS = 2,   // Duration to hold spoof_pulse_o = 1 (e.g., 2 ticks = 8ns @ 250MHz)
    parameter int COOLDOWN_TICKS    = 250  // 1 us cooldown (@ 250MHz)
)(
    input  logic clk,          // Fast system clock (e.g., 250 MHz -> 4 ns period)
    input  logic rst_n,        // Active-low reset
    input  logic lidar_pulse_i,   // Asynchronous digital pulse from comparator
    output logic spoof_pulse_o  // Trigger pulse to laser diode
);

// -------------------------------------------------------------------------
// 2-FF Synchronizer & Rising-Edge Detector
// -------------------------------------------------------------------------
logic rx_sync;
logic rx_rise;

always_ff @(posedge clk or negedge rst_n or posedge lidar_pulse_i) begin
    if (!rst_n) begin
        rx_sync <= 1'b0;
        rx_rise <= 1'b0;
    end else begin
        rx_sync <= lidar_pulse_i;
        rx_rise <= rx_sync;         // Latch into our clock domain
    end
end


// -------------------------------------------------------------------------
// Simple Trigger FSM
// -------------------------------------------------------------------------
typedef enum logic [1:0] {
    IDLE,
    WAIT_DELAY,
    FIRE_PULSE,
    COOLDOWN
} state_t;

state_t     state;
logic [9:0] timer_cnt;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state        <= IDLE;
        timer_cnt    <= '0;
        spoof_pulse_o <= 1'b0;
    end else begin
        case (state)
            IDLE: begin
                spoof_pulse_o <= 1'b0;
                if (rx_rise) begin
                    if (DELAY_TICKS == 0) begin
                        // Fire immediately on the clock edge that detects rx_rise
                        spoof_pulse_o <= 1'b1;
                        timer_cnt    <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                        state        <= FIRE_PULSE;
                    end else begin
                        // Wait DELAY_TICKS before firing
                        timer_cnt    <= DELAY_TICKS[9:0] - 1'b1;
                        state        <= WAIT_DELAY;
                    end
                end
            end

            WAIT_DELAY: begin
                if (timer_cnt == 10'd0) begin
                    spoof_pulse_o <= 1'b1;
                    timer_cnt    <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                    state        <= FIRE_PULSE;
                end else begin
                    timer_cnt    <= timer_cnt - 1'b1;
                end
            end

            FIRE_PULSE: begin
                if (timer_cnt == 10'd0) begin
                    spoof_pulse_o <= 1'b0;
                    timer_cnt    <= COOLDOWN_TICKS[9:0] - 1'b1;
                    state        <= COOLDOWN;
                end else begin
                    timer_cnt    <= timer_cnt - 1'b1;
                end
            end

            COOLDOWN: begin
                // Ignore any comparator edges while laser rings down
                spoof_pulse_o <= 1'b0;
                if (timer_cnt == 10'd0) begin
                    state <= IDLE;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            default: state <= IDLE;
        endcase
    end
end

endmodule