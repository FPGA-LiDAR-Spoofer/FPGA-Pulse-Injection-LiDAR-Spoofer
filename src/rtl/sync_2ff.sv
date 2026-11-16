`timescale 1ns / 1ps

module sync_2ff #(
    parameter int WIDTH = 1
)(
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] async_in,
    output logic [WIDTH-1:0] sync_out
);

logic [WIDTH-1:0] meta;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        meta     <= '0;
        sync_out <= '0;
    end else begin
        meta     <= async_in;   // flop 1, may go metastable
        sync_out <= meta;       // flop 2, safe to use
    end
end

endmodule