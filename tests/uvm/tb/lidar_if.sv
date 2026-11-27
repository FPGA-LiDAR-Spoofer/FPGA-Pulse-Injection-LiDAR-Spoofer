interface lidar_if(input logic clk, input logic rst_n);

    //--------------------------------------------
    // Fields
    //--------------------------------------------

    // DUT Inputs
    logic lidar_pulse;

    // DUT Outputs
    logic spoof_pulse;
    logic overlap_flag;


    // No clocking blocks since they will skew the simulation timing and prevent accurate time simulation

endinterface: lidar_if