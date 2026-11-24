`timescale 1ns / 1ps

module fire_cont_tb;

    logic clk = 0;
    logic reset = 1;
    logic lidar_pulse_i = 0;
    logic spoof_pulse_o;

    // 250 MHz clock (4 ns period)
    always #2 clk = ~clk;

    // Instantiate with 0 delay and 2 ticks (8 ns) output pulse width
    fire_cont #(
        .DELAY_TICKS(0),
        .PULSE_WIDTH_TICKS(2),
        .SEQUENCE_DELAY(1)
    ) dut (
        .clk(clk),
        .reset(reset),
        .lidar_pulse_i(lidar_pulse_i),
        .spoof_pulse_o(spoof_pulse_o)
    );

    initial begin
        $dumpfile("behav/fire_cont_tb/fire_cont_tb.vcd");
        $dumpvars(0, fire_cont_tb);

        #20 reset = 0;

        // Simulate a 8 ns comparator pulse from VLP-16
        #31 lidar_pulse_i = 1;
        #8  lidar_pulse_i = 0;

        // Simulate self-reflection noise 16 ns after firing (should be ignored by COOLDOWN)
        #60 lidar_pulse_i = 1;
        #8  lidar_pulse_i = 0;
        

        // Simulate next VLP-16 pulse 2.304 us later
        #2200 lidar_pulse_i = 1;
        #8    lidar_pulse_i = 0;

        #200 $finish;
    end

endmodule

