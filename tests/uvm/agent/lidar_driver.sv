class lidar_driver extends uvm_driver #(lidar_seq_item);
    `uvm_component_utils(lidar_driver)

    virtual lidar_if driver_vif;

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    //--------------------------------------------
    // Build Phase
    //--------------------------------------------
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        if (!uvm_config_db#(virtual lidar_if)::get(this, "", "vif", driver_vif)) begin
            `uvm_fatal("DRV", "Could not get virtual interface 'vif'")
        end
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
        lidar_seq_item trans;
        realtime wait_time_ns;

        // Initialize laser pulse to 0
        driver_vif.lidar_pulse <= 1'b0;

        // Wait for reset deassertion
        do begin
            @(posedge driver_vif.clk);
        end while (driver_vif.rst_n === 1'b0);

        // Main Driver Logic
        forever begin
            seq_item_port.get_next_item(trans);

            wait_time_ns = $itor(trans.inter_pulse_gap_ns) + $itor(trans.jitter_ns);
            #(wait_time_ns * 1ns);

            // Drive comparator pulse for a certain width
            `uvm_info("DRV", $sformatf("Driving pulse: ch=%0d cyc=%0d wait=%.2fns width=%.2fns",
                trans.channel_id, trans.cycle_id, wait_time_ns, trans.pulse_width_ns), UVM_MEDIUM)
            driver_vif.lidar_pulse <= 1'b1;
            #( trans.pulse_width_ns * 1ns );
            driver_vif.lidar_pulse <= 1'b0;

            seq_item_port.item_done();
        end

    endtask : run_phase

endclass : lidar_driver