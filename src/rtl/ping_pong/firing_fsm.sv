`timescale 1ns / 1ps

module firing_fsm #(
    parameter int DELAY_TICKS       = 0,
    parameter int PULSE_WIDTH_TICKS = 2,
    parameter int COOLDOWN_TICKS    = 250
)(
    input  logic clk,
    input  logic rst_n,
    input  logic trig_in,         // clean, single-cycle pulse
    output logic spoof_pulse_o,
    output logic busy             // high whenever NOT in IDLE
);

typedef enum logic [1:0] {
    IDLE,
    WAIT_DELAY,
    FIRE_PULSE,
    COOLDOWN
} state_t;

state_t     state;
logic [9:0] timer_cnt;

assign busy = (state != IDLE);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state         <= IDLE;
        timer_cnt     <= '0;
        spoof_pulse_o <= 1'b0;
    end else begin
        case (state)
            IDLE: begin
                spoof_pulse_o <= 1'b0;
                if (trig_in) begin
                    if (DELAY_TICKS == 0) begin
                        spoof_pulse_o <= 1'b1;
                        timer_cnt     <= PULSE_WIDTH_TICKS[9:0] - 1'b1;
                        state         <= FIRE_PULSE;
                    end else begin
                        timer_cnt <= DELAY_TICKS[9:0] - 1'b1;
                        state     <= WAIT_DELAY;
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
                    timer_cnt     <= COOLDOWN_TICKS[9:0] - 1'b1;
                    state         <= COOLDOWN;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            COOLDOWN: begin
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