` timescale 1ns / 1ps

module trigger_output_gen #(
    parameter int PULSE_WIDTH_TICKS = 3,   // high time per pulse, core_clk cycles (e.g. 3 @ 250MHz = 12ns)
    parameter int GAP_TICKS         = 10,  // low time between pulses within a burst
    parameter int NUM_PULSES_WIDTH  = 8    // width of num_pulses (max 255-pulse burst)
)(
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        delayed_trig,   // single-cycle pulse, starts a burst
    input  logic                        inhibit,        // from thermal_guard, active-high
    input  logic [NUM_PULSES_WIDTH-1:0] num_pulses,     // pulses to fire this burst; 0 = no-op
    output logic                        ttl_out,        // to GaN FET gate driver
    output logic                        busy            // high whenever a burst is in flight
);

localparam int TIMER_MAX   = (PULSE_WIDTH_TICKS > GAP_TICKS) ? PULSE_WIDTH_TICKS : GAP_TICKS;
localparam int TIMER_WIDTH = $clog2(TIMER_MAX + 1);

typedef enum logic [1:0] {
    IDLE,
    PULSE_HIGH,
    PULSE_GAP
} state_t;

state_t                        state;
logic [TIMER_WIDTH-1:0]        timer_cnt;
logic [NUM_PULSES_WIDTH-1:0]   pulses_left;

assign busy = (state != IDLE);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state       <= IDLE;
        timer_cnt   <= '0;
        pulses_left <= '0;
        ttl_out     <= 1'b0;
    end else if (inhibit) begin
        // thermal_guard wins immediately, any state, mid-pulse included
        state       <= IDLE;
        timer_cnt   <= '0;
        pulses_left <= '0;
        ttl_out     <= 1'b0;
    end else begin
        case (state)
            IDLE: begin
                ttl_out <= 1'b0;
                if (delayed_trig && (num_pulses != '0)) begin
                    pulses_left <= num_pulses - 1'b1;
                    timer_cnt   <= TIMER_WIDTH'(PULSE_WIDTH_TICKS - 1);
                    ttl_out     <= 1'b1;
                    state       <= PULSE_HIGH;
                end
            end

            PULSE_HIGH: begin
                if (timer_cnt == '0) begin
                    ttl_out <= 1'b0;
                    if (pulses_left == '0) begin
                        state <= IDLE;
                    end else begin
                        pulses_left <= pulses_left - 1'b1;
                        timer_cnt   <= TIMER_WIDTH'(GAP_TICKS - 1);
                        state       <= PULSE_GAP;
                    end
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            PULSE_GAP: begin
                if (timer_cnt == '0) begin
                    ttl_out   <= 1'b1;
                    timer_cnt <= TIMER_WIDTH'(PULSE_WIDTH_TICKS - 1);
                    state     <= PULSE_HIGH;
                end else begin
                    timer_cnt <= timer_cnt - 1'b1;
                end
            end

            default: state <= IDLE;
        endcase
    end
end


endmodule