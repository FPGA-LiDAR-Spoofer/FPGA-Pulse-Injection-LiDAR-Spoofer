module delay_lut #(
    parameter int DEPTH     = 800,              // e.g., 50 cycles * 16 channels
    parameter int ADDR_W    = $clog2(DEPTH),
    parameter     INIT_FILE = "shape_lut.mem"
)(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        next_slot_i,            // 1-cycle pulse from timing engine
    input  logic        frame_reset_i,          // Snap back to address 0 (tie to 0 for now)
    output logic        fire_en_o,
    output logic [8:0]  tof_ticks_o
);

    // Memory (synthesizes to BRAM/ROM): {fire_en, tof_ticks}
    logic [9:0] mem [0:DEPTH-1];
    initial $readmemh(INIT_FILE, mem);

    // Address Counter
    logic [ADDR_W-1:0] addr;
    logic [9:0]        word_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)            addr <= '0;
        else if (frame_reset_i) addr <= '0;
        else if (next_slot_i)  addr <= (addr == DEPTH - 1) ? '0 : addr + 1'b1;
    end

    // Synchronous read: word_q tracks mem[addr], 1 clock behind any addr change.
    // Reset clears it so fire_en_o is a defined 0 before the first slot is read.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) word_q <= '0;
        else        word_q <= mem[addr];
    end

    assign fire_en_o   = word_q[9];
    assign tof_ticks_o = word_q[8:0];
endmodule : delay_lut