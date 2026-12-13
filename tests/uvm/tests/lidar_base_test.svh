class lidar_base_test extends uvm_test;
    `uvm_component_utils(lidar_base_test)

    lidar_env env;
    lidar_cfg cfg;

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    //--------------------------------------------
    // Build Phase
    //--------------------------------------------
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        cfg = lidar_cfg::type_id::create("cfg");

        // Fetch compiled DUT parameters from the active top
        void'(uvm_config_db#(real)::get(this, "", "CLK_PERIOD_NS",     cfg.clk_period_ns));
        void'(uvm_config_db#(int)::get(this,  "", "DELAY_TICKS",       cfg.delay_ticks));
        void'(uvm_config_db#(int)::get(this,  "", "PULSE_WIDTH_TICKS", cfg.pulse_width_ticks));
        void'(uvm_config_db#(int)::get(this,  "", "COOLDOWN_TICKS",    cfg.cooldown_ticks));

        // DUT capabilities (default: present, i.e. ping_pong). A top that lacks
        // overlap_flag publishes HAS_OVERLAP_FLAG=0 so the monitor skips that thread.
        begin
            int has_overlap = 1;
            int check_lut   = 0;
            void'(uvm_config_db#(int)::get(this, "", "HAS_OVERLAP_FLAG", has_overlap));
            void'(uvm_config_db#(int)::get(this, "", "CHECK_DEPTH_MAP",  check_lut));
            cfg.has_overlap_flag = (has_overlap != 0);
            cfg.check_depth_map  = (check_lut  != 0);
        end

        // Let the selected UVM test apply its LiDAR sensor profile
        configure_sensor();

        // Optional frame-width override: a LUT-backed top derives the firing
        // cycle count from its depth-map DEPTH and publishes NUM_CYCLES, letting
        // a wider map play back as more azimuth cycles without a new test class.
        begin
            int num_cycles_override = 0;
            if (uvm_config_db#(int)::get(this, "", "NUM_CYCLES", num_cycles_override))
                if (num_cycles_override > 0) cfg.num_cycles = num_cycles_override;
        end

        // Broadcast cfg to other components
        uvm_config_db#(lidar_cfg)::set(null, "*", "cfg", cfg);

        env = lidar_env::type_id::create("env", this);
    endfunction : build_phase

    //--------------------------------------------
    // Connect Phase
    //--------------------------------------------
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
    endfunction : connect_phase

    //--------------------------------------------
    // End of Elaboration Phase
    //--------------------------------------------
    function void end_of_elaboration_phase(uvm_phase phase);
        uvm_top.print_topology();
    endfunction

    //--------------------------------------------
    // Configure Sensor (Virtual Function)
    //--------------------------------------------
    virtual function void configure_sensor();
        // Please override me
    endfunction
endclass