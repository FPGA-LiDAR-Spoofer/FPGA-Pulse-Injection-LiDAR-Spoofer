class lidar_env extends uvm_env;
    `uvm_component_utils(lidar_env)

    lidar_agent agt;
    // lidar_scoreboard sb;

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

        agt = lidar_agent::type_id::create("agt", this);
        // scb = lidar_scoreboard::type_id::create("scb", this);
    endfunction : build_phase

    //--------------------------------------------
    // Connect Phase
    //--------------------------------------------
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);

        // agt.mon.ap.connect(sb.ap_imp);
    endfunction : connect_phase
endclass : lidar_env