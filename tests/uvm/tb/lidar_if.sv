interface lidar_if(input logic clk);

    //--------------------------------------------
    // Fields
    //--------------------------------------------
    logic rst_n;
    logic lidar_pulse;
    logic spoof_pulse;
    logic overlap_flag;
    
    //--------------------------------------------
    // Clocking Blocks
    //--------------------------------------------

    // Positive edge DRIVER clocking block
    clocking pos_drv_cb @(posedge clk);
        default output #1step;
        output waddr0, waddr1;
        output wdata0, wdata1;
        output we0, we1;
        output raddr0, raddr1, raddr2, raddr3;
        output reset;
    endclocking

    // Positive edge MONITOR clocking block
    clocking pos_mon_cb @(posedge clk);
        default input #0;
        input waddr0, waddr1;
        input wdata0, wdata1;
        input we0, we1;
        input raddr0, raddr1, raddr2, raddr3;
        input rdata0, rdata1, rdata2, rdata3;
        input reset;
    endclocking

    // Negative edge DRIVER clocking block
    clocking neg_drv_cb @(negedge clk);
        default output #1step;
        output waddr0, waddr1;
        output wdata0, wdata1;
        output we0, we1;
        output raddr0, raddr1, raddr2, raddr3;
        output reset;
    endclocking

    // Negative edge MONITOR clocking block
    clocking neg_mon_cb @(negedge clk);
        default input #0;
        input waddr0, waddr1;
        input wdata0, wdata1;
        input we0, we1;
        input raddr0, raddr1, raddr2, raddr3;
        input rdata0, rdata1, rdata2, rdata3;
        input reset;
    endclocking

endinterface: register_file_if