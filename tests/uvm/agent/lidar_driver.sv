class lidar_driver extends uvm_driver #(lidar_seq_item);
    `uvm_component_utils(lidar_driver)

    virtual lidar_if driver_vif;
    uvm_analysis_port #(lidar_seq_item) lidar_tx_ap;

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        lidar_tx_ap = new("lidar_tx_ap", this);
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
        lidar_seq_item tx_evt;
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

            // Broadcast ground-truth shot metadata for the Python Virtual Receiver
            tx_evt = lidar_seq_item::type_id::create("tx_evt");
            tx_evt.evt_type          = EVT_LIDAR_TX;
            tx_evt.timestamp_ns      = $realtime;
            tx_evt.measured_width_ns = trans.pulse_width_ns;
            tx_evt.channel_id        = trans.channel_id;
            tx_evt.cycle_id          = trans.cycle_id;
            lidar_tx_ap.write(tx_evt);

            #( trans.pulse_width_ns * 1ns );
            driver_vif.lidar_pulse <= 1'b0;

            seq_item_port.item_done();
        end

    endtask : run_phase

endclass : lidar_driver