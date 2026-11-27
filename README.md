# LiDAR Spoofer RTL

Standalone FPGA LiDAR spoofer. Target: Artix-7/Spartan-7. Dev/self-test board: PYNQ-Z1/Z2 (Zynq-7000, same 7-series primitives).

## Architecture

![Signal path](docs/diagrams/signal_path.svg)

![Clock domains](docs/diagrams/clock_domains.svg)

## Module checklist

- [ ] `clk_gen` — Not Started — Both — MMCM/PLL, 125 MHz (PYNQ: borrowed from Eth PHY ref clk, H16 — PHY must stay out of reset) → 250-400 MHz core_clk
- [ ] `trigger_capture` — Not Started — Both — 2-FF sync + edge detect
  - [ ] `sync_2ff`
  - [ ] `edge_detector`
- [ ] `tdc_carry_chain` — Not Started — Both — CARRY4 TDC, self-test via loopback
- [ ] `delay_engine` — Not Started — Both — coarse (cycle counter) + fine (ODELAYE2) delay
- [ ] `thermal_guard` — Not Started — Both — sliding-window duty-cycle monitor
- [ ] `trigger_output_gen` — Not Started — Both — 10-40 ns TTL pulse gen
- [ ] `azimuth_tracking_engine` — **Blocked** — Final (Artix-7) only — sweep/azimuth signal format TBD
- [ ] `axi_reg_bank` — Not Started — Dev (PYNQ) only — AXI4-Lite config regs (delay_ticks, num_pulses, cooldown_max)

## Status legend

- Not Started — no RTL written yet
- In Progress — actively being designed or debugged
- Done — written, simulated, and verified on hardware
- Blocked — waiting on a decision or external input

## Open questions / blockers

- [ ] Confirm target LiDAR's sweep/azimuth signal format (PWM, encoder, serial) — blocks `azimuth_tracking_engine`
- [ ] Decide final-board config path — Artix-7 has no PS, so `axi_reg_bank`'s regs need a replacement (DIP switches, UART, or preloaded BRAM)
- [ ] Reset convention not yet locked (active-low async `rst_n` used in modules so far — confirm with team)

## Repo layout

```
src/
  rtl/
    sync_2ff.sv
    edge_detector.sv
    trigger_capture.sv
    firing_fsm.sv
    ping_pong_ctrl.sv
docs/
  diagrams/
    signal_path.svg
    clock_domains.svg
```

## Simulation

GNU Make is required for the targets below. On Windows, use Git Bash (MINGW64) with GNU Make. Install Make from PowerShell, then reopen Git Bash:

```powershell
winget install --exact --id GnuWin32.Make
```

The RTL sanity target uses Icarus Verilog, which must also be installed and on `PATH`:

```bash
cd sim
make sanity
make TEST=../tests/sanity/continuous_fire/fire_cont_tb.sv sanity
make TEST=../tests/sanity/other_module/other_tb.sv TOP=other_tb sanity
make clean
```

### UVM simulation

The UVM target requires AMD/Xilinx Vivado Simulator (XSim) and its UVM library; GNU Make alone is not sufficient. For Windows, use the Windows Vivado installation from Git Bash and add Vivado's `bin` directory to `PATH` (replace the example version/path with your installation):

```bash
export PATH="/c/Xilinx/Vivado/2022.2/bin:$PATH"
command -v xvlog
make -C sim uvm
```

`make uvm` is also supported from a native Vivado/Windows command shell, and from Linux with a Linux Vivado installation. WSL cannot use the Windows Vivado executables as if they were Linux tools. The Git Bash/MSYS flow currently runs the testbench's default `vlp16_sanity_test` at `UVM_MEDIUM`; XSim's Windows batch wrapper does not reliably accept test/verbosity overrides through MSYS. The Makefile rejects non-default overrides there rather than silently ignoring them.

The test settings are grouped near the top of [sim/Makefile](sim/Makefile):

- `TEST` selects the Icarus testbench; `TOP` normally derives from its filename.
- `RTL_FILES` optionally restricts Icarus RTL sources.
- `DEFINES` passes preprocessor defines; `INCLUDE_DIRS` selects include directories.
- `UVM_TEST` and `UVM_VERBOSITY` select the UVM test and verbosity where the simulator shell supports runtime plusargs.

Build outputs are isolated under `sim/behav/`. `make clean` removes its contents. UVM is an optional Vivado-dependent flow; the Icarus sanity target is the open-source simulator path.
