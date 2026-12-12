class lidar_monitor extends uvm_monitor;
    `uvm_component_utils(lidar_monitor)

    virtual lidar_if monitor_vif;
    uvm_analysis_port #(lidar_seq_item) ap;

    lidar_cfg monitor_cfg;
    bit       sample_overlap = 1;   // gated by cfg.has_overlap_flag (ping_pong only)

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction : new

    //--------------------------------------------
    // Build Phase
    //--------------------------------------------
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        if (!uvm_config_db#(virtual lidar_if)::get(this, "", "vif", monitor_vif)) begin
            `uvm_fatal("MON", "Could not get virtual interface 'vif'")
        end

        // Only watch overlap_flag if the DUT actually drives one.
        if (uvm_config_db#(lidar_cfg)::get(this, "", "cfg", monitor_cfg))
            sample_overlap = monitor_cfg.has_overlap_flag;
    endfunction : build_phase

    //--------------------------------------------
    // Connect Phase
    //--------------------------------------------
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
    endfunction : connect_phase

    //--------------------------------------------
    // Run Phase
    //--------------------------------------------
    task run_phase(uvm_phase phase);

        // Wait for reset deassertion
        do begin
            @(posedge monitor_vif.clk);
        end while (monitor_vif.rst_n === 1'b0);

        // Monitor all events
        fork
            monitor_lidar_in_event();
            monitor_spoof_out_event();
            if (sample_overlap) monitor_overlap_event();
        join
    endtask : run_phase

    //--------------------------------------------
    // Monitor Thread Tasks
    //--------------------------------------------

    // Thread 1: Watch incoming pulses
    task monitor_lidar_in_event();
        forever begin
            lidar_seq_item trans;
            realtime t_rise, t_fall;

            @(posedge monitor_vif.lidar_pulse);
            t_rise = $realtime;
            @(negedge monitor_vif.lidar_pulse);
            t_fall = $realtime;

            trans = lidar_seq_item::type_id::create("mon_lidar_in");
            trans.evt_type = EVT_LIDAR_IN;
            trans.timestamp_ns = t_rise;
            trans.measured_width_ns = t_fall - t_rise;
            trans.overlap_asserted = monitor_vif.overlap_flag;

            `uvm_info("MON", $sformatf("Observed input pulse: t=%.2fns width=%.2fns overlap=%0b",
                trans.timestamp_ns, trans.measured_width_ns, trans.overlap_asserted), UVM_MEDIUM)
            ap.write(trans);
        end
    endtask : monitor_lidar_in_event

    // Thread 2: Watch DUT laser outputs
    task monitor_spoof_out_event();
        forever begin
            lidar_seq_item trans;
            realtime t_rise, t_fall;

            @(posedge monitor_vif.spoof_pulse);
            t_rise = $realtime;
            @(negedge monitor_vif.spoof_pulse);
            t_fall = $realtime;

            trans = lidar_seq_item::type_id::create("mon_spoof_out");
            trans.evt_type = EVT_SPOOF_OUT;
            trans.timestamp_ns = t_rise;
            trans.measured_width_ns = t_fall - t_rise;
            trans.overlap_asserted = monitor_vif.overlap_flag;

            `uvm_info("MON", $sformatf("Observed output pulse: t=%.2fns width=%.2fns overlap=%0b",
                trans.timestamp_ns, trans.measured_width_ns, trans.overlap_asserted), UVM_MEDIUM)
            ap.write(trans);
        end
    endtask : monitor_spoof_out_event

    // Thread 3: Watch overlap flag assertions
    task monitor_overlap_event();
        forever begin
            lidar_seq_item trans;

            @(posedge monitor_vif.overlap_flag);

            trans = lidar_seq_item::type_id::create("mon_overlap");
            trans.evt_type         = EVT_OVERLAP_RISE;
            trans.timestamp_ns     = $realtime;
            trans.overlap_asserted = 1'b1;

            `uvm_info("MON", $sformatf("Observed overlap assertion: t=%.2fns overlap=%0b",
                trans.timestamp_ns, trans.overlap_asserted), UVM_MEDIUM)
            ap.write(trans);
        end
    endtask : monitor_overlap_event

endclass : lidar_monitor