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

## Running Icarus Verilog simulations

Install GNU Make on Windows, for example with Chocolatey:

```powershell
choco install make
```

The Makefile under `sim/` contains all simulation configuration and compiles the RTL and selected testbench:

```powershell
cd sim
make sanity
make TEST=../tests/sanity/continuous_fire/fire_cont_tb.sv sanity
make TEST=../tests/sanity/other_module/other_tb.sv TOP=other_tb sanity
make clean
```

The test settings are grouped near the top of [sim/Makefile](/c:/Users/Kevin/ChipDesign/FPGA-Pulse-Injection-LiDAR-Spoofer/sim/Makefile):

- `TEST` selects the testbench file.
- `TOP` normally derives automatically from the testbench filename.
- `RTL_FILES` optionally restricts compilation to selected RTL files.
- `DEFINES` passes Icarus Verilog preprocessor defines.
- `INCLUDE_DIRS` selects additional SystemVerilog include directories.

Simulation files are isolated under `sim/behav/<testbench>/`. Each testbench produces:

```text
sim/behav/fire_cont_tb/fire_cont_tb.vvp
sim/behav/fire_cont_tb/fire_cont_tb.vcd
```

For SystemVerilog `` `include `` headers, put shared `.svh` files in `include/`, then reference them with `` `include "filename.svh" ``. The Makefile already passes `include/` and `src/rtl/` to Icarus with `-I`.
