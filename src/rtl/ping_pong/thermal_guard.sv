`timescale 1ns / 1ps

module thermal_guard #(
    parameter int ACC_WIDTH   = 20,  // accumulator width; bigger = slower/more-averaged response
    parameter int INC_PER_ON  = 999,  // added per cycle pulse_monitor is high
    parameter int DEC_PER_OFF = 1,   // subtracted per cycle pulse_monitor is low
    parameter int HYST_SHIFT  = 2    // low threshold = cooldown_max - cooldown_max>>HYST_SHIFT
)(
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 pulse_monitor,  // = trigger_output_gen's ttl_out
    input  logic [ACC_WIDTH-1:0] cooldown_max,   // runtime-configurable high threshold
    output logic                 inhibit
);

localparam logic [ACC_WIDTH-1:0] ACC_MAX = {ACC_WIDTH{1'b1}};

logic [ACC_WIDTH-1:0] acc;
logic [ACC_WIDTH-1:0] low_thresh;

assign low_thresh = cooldown_max - (cooldown_max >> HYST_SHIFT);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        acc     <= '0;
        inhibit <= 1'b0;
    end else begin
        if (pulse_monitor) begin
            if (acc > (ACC_MAX - INC_PER_ON))
                acc <= ACC_MAX;               // saturate, never wrap
            else
                acc <= acc + INC_PER_ON;
        end else begin
            if (acc < DEC_PER_OFF)
                acc <= '0;                    // floor at zero, never wrap
            else
                acc <= acc - DEC_PER_OFF;
        end

        if (!inhibit && (acc > cooldown_max))
            inhibit <= 1'b1;
        else if (inhibit && (acc < low_thresh))
            inhibit <= 1'b0;
    end
end

endmodule