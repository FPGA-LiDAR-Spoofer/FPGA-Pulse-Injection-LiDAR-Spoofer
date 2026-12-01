class vlp16_sanity_test extends lidar_base_test;
    `uvm_component_utils(vlp16_sanity_test)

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
endclass : vlp16_sanity_test

class vlp16_wall_sanity_test extends lidar_base_test;
    `uvm_component_utils(vlp16_wall_sanity_test)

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
endclass : vlp16_wall_sanity_test

class vlp16_ring_sanity_test extends lidar_base_test;
    `uvm_component_utils(vlp16_ring_sanity_test)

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
endclass : vlp16_ring_sanity_test