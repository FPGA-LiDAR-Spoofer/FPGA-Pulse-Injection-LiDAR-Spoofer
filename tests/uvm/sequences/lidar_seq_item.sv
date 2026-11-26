class lidar_seq_item extends uvm_sequence_item;
    `uvm_object_utils(lidar_seq_item)

    //--------------------------------------------
    // Sequence Items
    //--------------------------------------------

    // Stimulus (Driver) Fields
    rand int unsigned channel_id; // Index for vertical channel of the LiDAR
    rand int unsigned cycle_id; // Index for each 360 degree LiDAR cycle
    rand int unsigned inter_pulse_gap_ns;   // Wait time before firing this pulse (ns)
    rand int unsigned pulse_width_ns; // Width of LiDAR pulse high time (ns)
    rand int jitter_ns; // Async arrival jitter / optical drift (ns)

    // Observation (Monitor) Fields
    lidar_evt_e evt_type;   
    realtime timestamp_ns;      // Rising edge time ($realtime)
    realtime measured_width_ns; // Measured HIGH duration (ns)
    bit overlap_asserted;       // State of overlap_flag at sample time

    //--------------------------------------------
    // Default Constraints
    //--------------------------------------------
    constraint c_defaults {
        channel_id     < 256;
        pulse_width_ps inside {[1:1000]};   // 1 ns to 100 ns
        jitter_ps      inside {[-5000:5000]}; // +/- 500 ns max
    }

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name = "register_file_seq_item");
        super.new(name);
    endfunction: new

    //--------------------------------------------
    // Convert2String
    //--------------------------------------------
    function string convert2string();
        return $sformatf(
            "evt=%s ch=%0d cyc=%0d gap=%.3fns width=%.3fns jitter=%.3fns t=%.3fns meas_width=%.3fns overlap=%0b",
            evt_type.name(), channel_id, cycle_id,
            inter_pulse_gap_ns, pulse_width_ns,
            jitter_ns, timestamp_ns, measured_width_ns, overlap_asserted
        );
    endfunction
endclass : lidar_seq_item