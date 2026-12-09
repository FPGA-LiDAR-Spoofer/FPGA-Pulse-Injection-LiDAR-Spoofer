`timescale 1ns / 1ps

module firing_fsm #(
    parameter int DELAY_TICKS = 0
)(
    input  logic clk,
    input  logic rst_n,
    input  logic trig_in,          // clean, single-cycle pulse
    output logic delayed_trig_o,   // single-cycle pulse -> trigger_output_gen
    output logic busy              // high only while counting down the delay
);

typedef enum logic {
    IDLE,
    WAIT_DELAY
} state_t;

state_t     state;
logic [9:0] timer_cnt;

assign busy = (state != IDLE);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state          <= IDLE;
        timer_cnt      <= '0;
        delayed_trig_o <= 1'b0;
    end else begin
        delayed_trig_o <= 1'b0;  // default every cycle; only pulses true for one cycle below

        case (state)
            IDLE: begin
                if (trig_in) begin
                    if (DELAY_TICKS == 0) begin
                        delayed_trig_o <= 1'b1;
                        // stays in IDLE; zero-delay fires same cycle it's detected
                    end else begin
                        timer_cnt <= DELAY_TICKS[9:0] - 1'b1;
                        state     <= WAIT_DELAY;
                    end
                end
            end

            WAIT_DELAY: begin
                if (timer_cnt == 10'd0) begin
                    delayed_trig_o <= 1'b1;
                    state          <= IDLE;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            default: state <= IDLE;
        endcase
    end
end

endmodule