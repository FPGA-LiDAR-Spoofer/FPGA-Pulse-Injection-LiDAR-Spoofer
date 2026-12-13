// Tests differ only in firing-cycle count (= azimuth arc swept = shots driven).
// 16 shots/cycle: 10 cyc ~2deg smoke; 50 cyc = one full 800-slot depth-map frame;
// 1808 cyc ~= one 360deg revolution. Spoofed geometry is NOT set here -- it comes
// from SHAPE_* (delay_ctrl depth map) or DELAY_TICKS (ping_pong).
class vlp16_10cyc_test extends lidar_base_test;
    `uvm_component_utils(vlp16_10cyc_test)

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    //--------------------------------------------
    // Run Phase
    //--------------------------------------------
    task run_phase(uvm_phase phase);
        lidar_generic_seq seq = lidar_generic_seq::type_id::create("seq");

        phase.raise_objection(this);

        seq.start(env.agt.seqr);
        #5000ns; // Drain time for final delayed spoof pulse to exit DUT

        phase.drop_objection(this);

    endtask

    //--------------------------------------------
    // Configure Sensor (Override Function)
    //--------------------------------------------
    virtual function void configure_sensor();
        cfg.set_vlp16_profile(10);
    endfunction
endclass : vlp16_10cyc_test

class vlp16_50cyc_test extends lidar_base_test;
    `uvm_component_utils(vlp16_50cyc_test)

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    //--------------------------------------------
    // Run Phase
    //--------------------------------------------
    task run_phase(uvm_phase phase);
        lidar_generic_seq seq = lidar_generic_seq::type_id::create("seq");

        phase.raise_objection(this);

        seq.start(env.agt.seqr);
        #5000ns; // Drain time for final delayed spoof pulse to exit DUT

        phase.drop_objection(this);

    endtask

    //--------------------------------------------
    // Configure Sensor (Override Function)
    //--------------------------------------------
    virtual function void configure_sensor();
        cfg.set_vlp16_profile(50);
    endfunction
endclass : vlp16_50cyc_test

class vlp16_revolution_test extends lidar_base_test;
    `uvm_component_utils(vlp16_revolution_test)

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    //--------------------------------------------
    // Run Phase
    //--------------------------------------------
    task run_phase(uvm_phase phase);
        lidar_generic_seq seq = lidar_generic_seq::type_id::create("seq");

        phase.raise_objection(this);

        seq.start(env.agt.seqr);
        #5000ns; // Drain time for final delayed spoof pulse to exit DUT

        phase.drop_objection(this);

    endtask

    //--------------------------------------------
    // Configure Sensor (Override Function)
    //--------------------------------------------
    virtual function void configure_sensor();
        cfg.set_vlp16_profile(1808);
    endfunction
endclass : vlp16_revolution_test