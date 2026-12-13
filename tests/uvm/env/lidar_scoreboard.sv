// =============================================================================
// lidar_scoreboard -- checks delay_ctrl spoof output against the depth map.
//
// Free-running model: the Nth observed input pulse (laser "shot") plays depth
// map entry (N-1) % DEPTH -- its "slot". For each shot the scoreboard checks,
// from the monitor's event stream:
//   fire_en == 1 : a spoof must occur, delay ~ (SYNC_TICKS + tof_ticks) * clk
//   fire_en == 0 : no spoof must occur
//
// Enabled only when cfg.check_depth_map is set (the delay_ctrl DUT); for any
// other DUT it stays idle. It reads the SAME shape_lut.mem the DUT played back
// ($readmemh resolves it in the xsim run dir, sim/behav/uvm).
//
// Assumes each spoof completes before the next input pulse (true for sane
// depth maps: tof within the sensor receive window). Not a timing-accurate
// model of the async arrival quantization -- hence the +/- tolerance.
// =============================================================================
class lidar_scoreboard extends uvm_subscriber #(lidar_seq_item);
    `uvm_component_utils(lidar_scoreboard)

    localparam int SYNC_TICKS = 2;     // measured 2-FF sync + edge detect + FSM accept

    lidar_cfg cfg;
    bit       enabled = 0;

    // --- Expected behaviour: the depth map the DUT was given -----------------
    // Sized at run time to the actual LUT_DEPTH, so a full-revolution frame
    // (1808 cyc x 16 = 28928 slots) fits without a compile-time ceiling.
    int         depth = 800;
    string      depth_map_file = "shape_lut.mem";
    logic [9:0] expected_map [];                // [9]=fire_en, [8:0]=tof_ticks

    // --- Timing model: how to judge a spoof's delay/width (from cfg) ---------
    typedef struct {
        real clk_period_ns;
        int  pulse_width_cycles;
        real tolerance_ns;              // async quantization + margin (~2 ticks)
    } timing_model_t;
    timing_model_t settings;

    // --- The slot currently being evaluated ----------------------------------
    typedef struct {
        int      index;                 // which depth-map entry this shot plays (mod depth)
        bit      is_active;             // a shot is open and not yet finalized
        bit      spoof_seen;            // did a spoof arrive for it?
        realtime dut_receive_time_ns;   // rise time of this shot's input pulse
    } shot_state_t;
    shot_state_t slot;

    // --- Running tallies ------------------------------------------------------
    typedef struct {
        int n_shots;                    // input pulses checked
        int n_pass;                     // shots that behaved correctly
        int n_missing;                  // fire_en=1 but no spoof came out
        int n_unexpected;               // spoof came out but fire_en=0 (or no shot)
        int n_delay_err;                // spoof delay outside tolerance
        int n_width_warn;               // spoof pulse width off (non-fatal)
    } stats_t;
    stats_t stats;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        slot.index = -1;
        settings = '{clk_period_ns:4.0, pulse_width_cycles:3, tolerance_ns:8.0};
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (uvm_config_db#(lidar_cfg)::get(this, "", "cfg", cfg)) begin
            enabled                     = cfg.check_depth_map;
            settings.clk_period_ns      = cfg.clk_period_ns;
            settings.pulse_width_cycles = cfg.pulse_width_ticks;
            settings.tolerance_ns       = cfg.delay_tol_ns;
        end
        if (!enabled) return;

        void'(uvm_config_db#(int)::get(this,    "", "LUT_DEPTH",       depth));
        void'(uvm_config_db#(string)::get(this, "", "DEPTH_MAP_FILE",  depth_map_file));
        if (depth < 1)
            `uvm_fatal("SCB", $sformatf("LUT_DEPTH %0d is invalid (must be >= 1)", depth))

        expected_map = new[depth];
        $readmemh(depth_map_file, expected_map);
        `uvm_info("SCB", $sformatf("Depth-map scoreboard enabled: %s (depth=%0d)",
                  depth_map_file, depth), UVM_LOW)
    endfunction

    // Finalize the open slot: a fire slot with no spoof is a miss; a silent
    // no-fire slot is correct. (A fire slot that spoofed was scored on arrival.)
    function void close_prev_shot();
        logic expected_fire;
        if (!slot.is_active) return;
        expected_fire = expected_map[slot.index % depth][9];
        if (expected_fire && !slot.spoof_seen) begin
            stats.n_missing++;
            `uvm_error("SCB", $sformatf("slot %0d: expected spoof (fire_en=1), none seen", slot.index))
        end else if (!expected_fire && !slot.spoof_seen) begin
            stats.n_pass++;
        end
        slot.is_active = 0;
    endfunction

    function void write(lidar_seq_item t);
        if (!enabled) return;

        case (t.evt_type)
            // --- New input pulse: close the previous slot, open the next one ---
            EVT_LIDAR_IN: begin
                close_prev_shot();
                stats.n_shots++;

                slot.index++;
                slot.dut_receive_time_ns = t.timestamp_ns;
                slot.spoof_seen          = 0;
                slot.is_active           = 1;
            end

            // --- A spoof pulse: it belongs to the currently open slot ---
            EVT_SPOOF_OUT: begin
                logic    expected_fire;
                int      expected_tof;
                realtime measured_delay_ns, expected_delay_ns, expected_width_ns;

                if (!slot.is_active) begin
                    stats.n_unexpected++;
                    `uvm_error("SCB", "spoof observed with no preceding input pulse")
                end else begin
                    expected_fire   = expected_map[slot.index % depth][9];
                    expected_tof    = expected_map[slot.index % depth][8:0];
                    slot.spoof_seen = 1;

                    // Check 1: should this direction have fired at all?
                    if (!expected_fire) begin
                        stats.n_unexpected++;
                        `uvm_error("SCB", $sformatf("slot %0d: spoof occurred but fire_en=0", slot.index))
                    end else begin
                        // Check 2: did it fire at the programmed range (delay)?
                        measured_delay_ns = t.timestamp_ns - slot.dut_receive_time_ns;
                        expected_delay_ns = (SYNC_TICKS + expected_tof) * settings.clk_period_ns;
                        if (measured_delay_ns < expected_delay_ns - settings.tolerance_ns ||
                            measured_delay_ns > expected_delay_ns + settings.tolerance_ns) begin
                            stats.n_delay_err++;
                            `uvm_error("SCB", $sformatf(
                                "slot %0d: delay %.1fns, expected %.1fns +/-%.1fns (tof=%0d)",
                                slot.index, measured_delay_ns, expected_delay_ns,
                                settings.tolerance_ns, expected_tof))
                        end else begin
                            stats.n_pass++;
                        end

                        // Check 3: is the pulse the expected width? (informational)
                        expected_width_ns = settings.pulse_width_cycles * settings.clk_period_ns;
                        if (t.measured_width_ns < expected_width_ns - settings.tolerance_ns ||
                            t.measured_width_ns > expected_width_ns + settings.tolerance_ns) begin
                            stats.n_width_warn++;
                            `uvm_warning("SCB", $sformatf(
                                "slot %0d: pulse width %.1fns, expected %.1fns",
                                slot.index, t.measured_width_ns, expected_width_ns))
                        end
                    end
                end
            end

            default: ;  // ignore EVT_OVERLAP_RISE etc.
        endcase
    endfunction

    function void report_phase(uvm_phase phase);
        if (!enabled) begin
            `uvm_info("SCB", "Depth-map scoreboard idle (non-LUT DUT)", UVM_LOW)
            return;
        end
        close_prev_shot();   // finalize the last slot
        `uvm_info("SCB", $sformatf(
            "SCB_SUMMARY: shots=%0d pass=%0d missing=%0d unexpected=%0d delay_err=%0d width_warn=%0d",
            stats.n_shots, stats.n_pass, stats.n_missing,
            stats.n_unexpected, stats.n_delay_err, stats.n_width_warn), UVM_LOW)
        if (stats.n_missing || stats.n_unexpected || stats.n_delay_err)
            `uvm_error("SCB", "Depth-map check FAILED (see errors above)")
        else
            `uvm_info("SCB", "Depth-map check PASSED", UVM_LOW)
    endfunction
endclass