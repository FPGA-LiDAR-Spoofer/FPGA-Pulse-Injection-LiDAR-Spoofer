// 1. Generic Periodic LiDAR Sequence (works for VLP-16 or any periodic multi-channel LiDAR)
class lidar_generic_seq extends uvm_sequence #(lidar_seq_item);
    `uvm_object_utils(lidar_generic_seq)

    lidar_cfg cfg;

    //--------------------------------------------
    // Constructor
    //--------------------------------------------
    function new(string name = "lidar_generic_seq");
        super.new(name);
    endfunction

    //--------------------------------------------
    // Body
    //--------------------------------------------
    task body();
        lidar_seq_item req;

        // Get config item from the config_db
        if (cfg == null) begin
            if (!uvm_config_db#(lidar_cfg)::get(null, "*", "cfg", cfg))
                `uvm_fatal("SEQ", "lidar_cfg not set for lidar_generic_seq")
        end

        for (int cyc = 0; cyc < cfg.num_cycles; cyc++) begin
            for (int ch = 0; ch < cfg.num_channels; ch++) begin
                req = lidar_seq_item::type_id::create($sformatf("req_c%0d_ch%0d", cyc, ch));
                start_item(req);
                if (!req.randomize() with {
                    channel_id         == ch;
                    cycle_id           == cyc;
                    pulse_width_ns     == cfg.pulse_width_ns;
                    jitter_ns          inside {[-cfg.max_jitter_ps:cfg.max_jitter_ps]};
                    inter_pulse_gap_ns == ((cyc == 0 && ch == 0) ? 500 :
                                           (ch == 0) ? cfg.recharge_phase_ns : cfg.channel_period_ns);
                }) `uvm_fatal("SEQ", "Randomization failed in lidar_generic_seq")
                finish_item(req);
            end
        end
    endtask
endclass