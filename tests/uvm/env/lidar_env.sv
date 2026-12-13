class lidar_env extends uvm_env;
    `uvm_component_utils(lidar_env)

    lidar_agent agt;
    lidar_scoreboard scb;
    lidar_trace_logger logger;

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
        scb = lidar_scoreboard::type_id::create("scb", this);
        logger = lidar_trace_logger::type_id::create("logger", this);
    endfunction : build_phase

    //--------------------------------------------
    // Connect Phase
    //--------------------------------------------
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);

        if (agt.get_is_active() == UVM_ACTIVE) begin
            agt.drv.lidar_tx_ap.connect(logger.analysis_export);
        end
        agt.mon.ap.connect(logger.analysis_export);
        agt.mon.ap.connect(scb.analysis_export);
    endfunction : connect_phase
endclass : lidar_env