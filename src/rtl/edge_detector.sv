`timescale 1ns / 1ps

module edge_detector (
    input  logic clk,
    input  logic rst_n,
    input  logic sig_in,         // already synchronized, safe signal
    output logic rising_edge,
    output logic falling_edge
);

logic sig_d;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) sig_d <= 1'b0;
    else        sig_d <= sig_in;
end

assign rising_edge  = sig_in  & ~sig_d;
assign falling_edge = ~sig_in &  sig_d;

endmodule