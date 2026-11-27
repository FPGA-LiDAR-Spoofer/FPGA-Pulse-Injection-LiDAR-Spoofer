class lidar_sequencer extends uvm_sequencer #(lidar_seq_item);
    `uvm_component_utils(lidar_sequencer)

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name = "lidar_sequencer", uvm_component parent);
        super.new(name, parent);
    endfunction: new

    //--------------------------------------------
    // Build Phase
    //--------------------------------------------
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
    endfunction: build_phase


    //--------------------------------------------
    // Connect Phase
    //--------------------------------------------
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
    endfunction: connect_phase

endclass : lidar_sequencer