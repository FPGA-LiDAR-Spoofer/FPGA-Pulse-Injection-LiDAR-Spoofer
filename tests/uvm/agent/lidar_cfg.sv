class lidar_cfg extends uvm_object;
    `uvm_object_utils(lidar_cfg)

    // --- Target LiDAR Sensor Profile ---
    string   sensor_name        = "GENERIC_LIDAR";
    int      num_channels       = 16;          // Vertical laser channels
    int      num_cycles         = 10;          // Full firing cycles to run

    realtime channel_period_ns  = 2304.0;      // Single-channel firing step (T_sfc) (ns): Period between adjacent vertical lasers
    realtime recharge_phase_ns  = 18432.0;     // Recharge period after last channel (T_rc) (ns)
    realtime rx_window_ns       = 667.0;       // Echo receive window period (ns) (1ns = 15cm)
    realtime pulse_width_ns     = 10.0;        // Laser pulse width (ns)

    int      max_jitter_ps      = 0;           // +/- timing jitter or randomization bound (ps)
    bit      use_fingerprinting = 0;           // Hook for future coded/paired-pulse sequences

    // --- DUT capability flags (set from the active top) ---
    bit      has_overlap_flag   = 1;           // ping_pong exposes overlap_flag; delay_ctrl does not
    bit      check_depth_map    = 0;           // delay_ctrl: scoreboard checks spoof vs shape_lut.mem

    // --- DUT & Clock Parameters (populated from the top) ---
    real     clk_period_ns      = 4.0;         // 250 MHz default
    int      delay_ticks        = 600;         // ping_pong only (delay_ctrl uses per-slot LUT)
    int      pulse_width_ticks  = 3;           // shared by both DUTs
    int      cooldown_ticks     = 250;         // ping_pong only
    realtime sync_latency_ns    = 12.0;        // RTL 2-FF/3-FF sync + FSM overhead
    realtime delay_tol_ns       = 8.0;         // +/- async arrival quantization tolerance
    realtime max_duty_cycle_pct = 0.1;         // Laser diode thermal ceiling (%)

    function new(string name = "lidar_cfg");
        super.new(name);
    endfunction

    // Pre-built profile for Velodyne VLP-16
    function void set_vlp16_profile(int cycles = 10);
        // 16-Channel
        sensor_name        = "VLP-16";
        num_channels       = 16;
        num_cycles         = cycles;

        // 55.296us (55296ns) Full Firing Cycle Time: T_fc = (16 * T_sfc) + T_rc
        channel_period_ns  = 2304.0;
        recharge_phase_ns  = 18432.0;
        rx_window_ns       = 667.0;
        pulse_width_ns     = 10.0;

        max_jitter_ps      = 0;
        use_fingerprinting = 0;
    endfunction
endclass