class lidar_trace_logger extends uvm_subscriber #(lidar_seq_item);
    `uvm_component_utils(lidar_trace_logger)

    int fd = 0;
    string trace_file = "uvm_pulse_trace.csv";

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'(uvm_config_db#(string)::get(this, "", "trace_file", trace_file));
        fd = $fopen(trace_file, "w");
        if (fd == 0)
            `uvm_fatal("TRACE", $sformatf("Failed to open trace file: %s", trace_file))

        $fwrite(fd, "event,time_ns,width_ns,channel_id,cycle_id,overlap\n");
    endfunction

    function void write(lidar_seq_item t);
        if (fd == 0) return;

        case (t.evt_type)
            EVT_LIDAR_TX: begin
                $fwrite(fd, "LIDAR_TX,%.3f,%.3f,%0d,%0d,0\n",
                        t.timestamp_ns, t.measured_width_ns, t.channel_id, t.cycle_id);
            end

            EVT_SPOOF_OUT: begin
                $fwrite(fd, "SPOOF_OUT,%.3f,%.3f,-1,-1,%0d\n",
                        t.timestamp_ns, t.measured_width_ns, t.overlap_asserted);
            end

            default: ;
        endcase
    endfunction

    function void report_phase(uvm_phase phase);
        if (fd != 0) begin
            $fclose(fd);
            fd = 0;
            `uvm_info("TRACE", $sformatf("Saved pulse trace to %s", trace_file), UVM_LOW)
        end
    endfunction
endclass