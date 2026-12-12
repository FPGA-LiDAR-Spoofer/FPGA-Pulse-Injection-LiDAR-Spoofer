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
    trigger_capture.sv          Shared 2-FF sync + edge detect
    delay_lut.sv                Depth-map ROM ({fire_en, tof_ticks} per firing slot)
    delay_ctrl/delay_ctrl.sv    LUT-driven spoofer: plays a depth map (object injection)
    ping_pong/
      firing_fsm.sv
      ping_pong_ctrl.sv         Fixed-delay spoofer (dual-FSM ping-pong)
docs/
  diagrams/
    signal_path.svg
    clock_domains.svg
sim/
  Makefile
  virtual_lidar/       Offline trace receiver, point-cloud tools, shape_gen.py
tests/
  sanity/              Icarus smoke tests
  uvm/                 UVM testbench; tb/lidar_tb_top.sv (ping_pong), tb/lut_tb_top.sv (delay_ctrl)
software/              Target-side runtime code only (PYNQ-Z1, Raspberry Pi, robot)
```

Two spoofer architectures share the capture front-end and the UVM environment:
`ping_pong_ctrl` applies one fixed delay to every detected pulse, while `delay_ctrl`
plays back a depth map from `delay_lut` so each firing direction gets its own
apparent range — i.e. it injects a 3D object. The UVM testbench selects between
them with `DUT=ping_pong` or `DUT=delay_ctrl` (see Simulation).

## Simulation

This project has separate RTL smoke-test, UVM simulation, and offline point-cloud workflows. Install only the tools needed for the workflow you plan to use.

> **Scope:** These instructions cover simulation and offline trace post-processing only. They do not describe connecting to a physical LiDAR, programming an FPGA, or transmitting live packets. The scoreboard is currently disabled, so a clean simulation run is not proof of functional correctness or hardware safety.

### Requirements

| Workflow | Required tools |
| --- | --- |
| RTL smoke test (`sanity`) | GNU Make and Icarus Verilog (`iverilog`, `vvp`) |
| UVM simulation (`uvm`) | GNU Make and AMD/Xilinx Vivado Simulator (XSim), including its UVM library |
| Offline trace post-processing (`pointcloud`) | GNU Make and Python 3.8+; Matplotlib is needed only when plotting is enabled |
| Combined simulation and post-processing (`uvm-cloud`) | Requirements for both UVM simulation and point-cloud generation |

#### Windows

Use Git Bash (MINGW64) with GNU Make and Icarus Verilog on `PATH`. GNU Make can be installed from PowerShell with:

```powershell
winget install --exact --id GnuWin32.Make
```

Open a new terminal and verify `make --version`. If `make` is still not found, add the installed GnuWin32 `bin` directory to your user `PATH`, then restart the terminal. Install Icarus Verilog from the [official Windows builds](https://bleyer.org/icarus/) and ensure both `iverilog` and `vvp` are on `PATH`.

For Python post-processing, install Python 3.8+ from [python.org](https://www.python.org/downloads/) and enable the option to add Python to `PATH`.

For UVM, install Vivado with XSim and its UVM library. Vivado 2022.2 was used for this project's validation; other versions have not been confirmed here. Add the Windows Vivado `bin` directory to `PATH`. In Git Bash, for example:

```bash
export PATH="/c/Xilinx/Vivado/2022.2/bin:$PATH"
where.exe xvlog.bat
```

Replace the example path with your installation location. The `export` applies only to the current terminal; add the directory to Windows `PATH` if you want it to persist.

#### Linux

For the Icarus workflow on Debian/Ubuntu:

```bash
sudo apt update
sudo apt install -y build-essential iverilog
```

For Python post-processing on Debian/Ubuntu, install Python 3.8+ and (if plotting) Matplotlib:

```bash
sudo apt install -y python3 python3-matplotlib
```

For UVM, use a Linux Vivado installation and load its environment in the shell before running Make:

```bash
source /tools/Xilinx/Vivado/<version>/settings64.sh
```

WSL cannot run a Windows Vivado installation as Linux tools. Use Git Bash with Windows Vivado, or install Linux Vivado in the Linux environment.

The Makefile/XSim workflow is documented for Windows and Linux; macOS has not been validated.

### Run the RTL smoke test

Run commands from the repository root:

```bash
make -C sim sanity
```

The default testbench is `tests/sanity/continuous_fire/fire_cont_tb.sv`. To select another testbench, set `TEST` to its path relative to `sim/` and set `TOP` if the module name does not match the testbench filename.

This is a basic simulation smoke test, not a complete verification suite.

### Run the UVM testbench

The UVM targets require a `DUT`, selecting which spoofer architecture is the device under test:

| `DUT` | Top | Architecture | Default test |
| --- | --- | --- | --- |
| `ping_pong` | `tb_top` | fixed-delay dual-FSM spoofer | `vlp16_10cyc_test` (10 cycles) |
| `delay_ctrl` | `lut_tb_top` | LUT depth-map spoofer (object injection) | `vlp16_50cyc_test` (50 cycles) |

```bash
make -C sim check-vivado
make -C sim uvm DUT=delay_ctrl        # LUT object-injection spoofer
make -C sim uvm DUT=ping_pong         # fixed-delay spoofer
```

Running a UVM target without `DUT=` is an error that lists the choices. Override the test per run with `UVM_TEST`:

```bash
make -C sim uvm DUT=ping_pong UVM_TEST=vlp16_50cyc_test
```

For `DUT=delay_ctrl`, the depth map (`shape_lut.mem`) is generated automatically before simulation from the `SHAPE_*` settings (see [Inject an object](#inject-an-object-delay_ctrl)). `make -C sim shape` writes it standalone.

Git Bash supports selecting `DUT` and `UVM_TEST`. It does not support non-default `UVM_VERBOSITY` or the `ping_pong` timing overrides (`DELAY_TICKS`, `PULSE_WIDTH_TICKS`, `COOLDOWN_TICKS`); the Makefile rejects those rather than silently ignoring them. Use a supported native Windows shell with GNU Make and Vivado on `PATH`, or Linux with Linux Vivado, for those settings.

The trace logger writes `uvm_pulse_trace.csv` under `sim/behav/uvm/`. The scoreboard is not connected, so do not expect an `SCB_SUMMARY`; review the simulator output and trace instead. Successful completion confirms the test ran and the trace was written, but does not establish that the DUT meets functional requirements.

To open the waveform database after running the UVM simulation (same `DUT` you ran):

```bash
make -C sim uvm-waves DUT=delay_ctrl
```

### Generate an offline point cloud

The Python receiver uses the standard library. The default plotting step also needs Matplotlib. Install it for the same Python interpreter Make will use.

On Windows:

```powershell
python -m pip install matplotlib
```

On Debian/Ubuntu, use the system package:

```bash
sudo apt install -y python3-matplotlib
```

Run the simulation and post-process its trace in one step (pick a `DUT`):

```bash
make -C sim uvm-cloud DUT=delay_ctrl
```

Generated files are placed in `sim/behav/uvm/pointcloud/` (`points.pcd`, `points.csv`, and, for the VLP-16 profile, `vlp16_scan.pcap`). When points are available, the default `PLOT=1` also saves a PNG and opens a Matplotlib window. Use `SHOW_PLOT=0` to save the PNG without opening a window, or `PLOT=0` to skip plotting and avoid the Matplotlib dependency:

```bash
make -C sim uvm-cloud DUT=delay_ctrl PLOT=0
```

`make -C sim pointcloud` can re-process an existing UVM trace without rerunning simulation (no `DUT` needed). A compatible point-cloud or packet-capture viewer is optional; it is not required to generate these files.

### Inject an object (`delay_ctrl`)

With `DUT=delay_ctrl`, the spoofed geometry comes from a depth map in `delay_lut`, authored by `sim/virtual_lidar/shape_gen.py`. Each firing slot stores `{fire_en, tof_ticks}`, so `fire_en` carves the object's silhouette and `tof_ticks` sets its apparent range in that direction. The `SHAPE_*` settings drive the generator:

```bash
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_OBJECT=slab SHAPE_RANGE=8.0
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_OBJECT=wall SHAPE_RANGE=15.0
make -C sim shape SHAPE_OBJECT=slab SHAPE_RANGE=8.0 SHAPE_CYCLES=50   # write shape_lut.mem only
```

`SHAPE_OBJECT` is `slab` (a floating rectangular patch) or `wall` (fill the field of view). `SHAPE_RANGE` is the apparent distance in metres. The depth map is 800 slots = `SHAPE_CYCLES` × `SHAPE_CHANNELS` (50 × 16), so run the 50-cycle test (`delay_ctrl`'s default) to play back one full frame.

### Make settings and cleanup

The main settings are defined in [sim/Makefile](sim/Makefile):

- `TEST` and `TOP` select the Icarus testbench and top module.
- `DUT` selects the UVM device under test (`ping_pong` or `delay_ctrl`); required for `uvm`, `uvm-cloud`, and `uvm-waves`.
- `UVM_TEST` selects the UVM test (defaults per `DUT`).
- `UVM_VERBOSITY` and the `ping_pong` `*_TICKS` overrides configure verbosity and DUT timing where supported by the shell.
- `SHAPE_OBJECT`, `SHAPE_RANGE`, `SHAPE_CYCLES`, `SHAPE_CHANNELS` author the `delay_ctrl` depth map.
- `PYTHON`, `PLOT`, and `SHOW_PLOT` configure Python post-processing.

Run `make -C sim help` for the full list of targets and examples.

Build outputs are stored under `sim/behav/`. To remove them:

```bash
make -C sim clean
```

This removes the contents of `sim/behav/`; copy any logs, traces, or point-cloud files you want to keep before cleaning.
