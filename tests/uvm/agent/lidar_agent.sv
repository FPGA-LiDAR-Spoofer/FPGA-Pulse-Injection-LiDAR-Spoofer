class lidar_agent extends uvm_agent;
    `uvm_component_utils(lidar_agent)

    lidar_sequencer seqr;
    lidar_driver drv;
    lidar_monitor mon;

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

        mon = lidar_monitor::type_id::create("mon", this);

        if (get_is_active() == UVM_ACTIVE) begin
            seqr = lidar_sequencer::type_id::create("seqr", this);
            drv = lidar_driver::type_id::create("drv", this);
        end
    endfunction : build_phase

    //--------------------------------------------
    // Connect Phase
    //--------------------------------------------
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);

        if (get_is_active() == UVM_ACTIVE) begin
            drv.seq_item_port.connect(seqr.seq_item_export);
        end
    endfunction : connect_phase
endclass : lidar_agent