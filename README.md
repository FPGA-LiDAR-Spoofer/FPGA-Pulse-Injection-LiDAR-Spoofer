# LiDAR Spoofer RTL

Standalone FPGA LiDAR spoofer. Target: Artix-7/Spartan-7. Dev/self-test board: PYNQ-Z1/Z2 (Zynq-7000, same 7-series primitives).

> **New here?** [ARCHITECTURE.md](ARCHITECTURE.md) explains the whole data flow (RTL → UVM → point cloud) from scratch, defines the terminology, and lists the VLP-16/FPGA reference constants.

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
  virtual_lidar/       Offline trace receiver + point-cloud tools, and two depth-map
                       generators: shape_gen.py (angle-space shapes) and
                       object_to_delaymap.py (ray-traced 3D objects)
tests/
  sanity/              Icarus smoke tests (continuous_fire, delay_ctrl)
  uvm/                 UVM testbench + depth-map scoreboard;
                       tb/lidar_tb_top.sv (ping_pong), tb/lut_tb_top.sv (delay_ctrl)
software/              Target-side runtime code only (PYNQ-Z1, Raspberry Pi, robot)
ARCHITECTURE.md        Beginner-friendly walkthrough of the whole system
```

Two spoofer architectures share the capture front-end and the UVM environment:
`ping_pong_ctrl` applies one fixed delay to every detected pulse, while `delay_ctrl`
plays back a depth map from `delay_lut` so each firing direction gets its own
apparent range — i.e. it injects a 3D object. The UVM testbench selects between
them with `DUT=ping_pong` or `DUT=delay_ctrl` (see Simulation).

## Simulation

This project has separate RTL smoke-test, UVM simulation, and offline point-cloud workflows. Install only the tools needed for the workflow you plan to use.

> **Scope:** These instructions cover simulation and offline trace post-processing only. They do not describe connecting to a physical LiDAR, programming an FPGA, or transmitting live packets. For `DUT=delay_ctrl` a depth-map scoreboard checks each slot's delay against the generated `.mem` and prints an `SCB_SUMMARY` with PASS/FAIL; a clean simulation is still not proof of hardware safety.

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

The trace logger writes `uvm_pulse_trace.csv` under `sim/behav/uvm/`. For `DUT=delay_ctrl` the depth-map scoreboard is active: it compares each slot's spoof delay against the generated `shape_lut.mem` and prints an `SCB_SUMMARY: shots=… pass=… …` line plus a PASS/FAIL verdict. For `DUT=ping_pong` the scoreboard idles (no depth map to check against); review the simulator output and trace instead. A PASS confirms the DUT reproduced the depth map in simulation; it does not establish hardware safety.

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

### View in VeloView

The `vlp16_scan.pcap` (VLP-16 profile) opens in [VeloView](https://www.paraview.org/veloview/) as if a real sensor recorded it.

Load it:

1. **File → Open** (or `Ctrl+O`) and select `sim/behav/uvm/pointcloud/vlp16_scan.pcap`.
2. When prompted for a calibration/sensor, choose **Velodyne VLP-16** (`VLP-16.xml`).
3. Press **Play** (or `Spacebar`) to run the capture; drag the timeline to scrub frames.

Useful keybinds / controls:

| Key / action | Does |
| --- | --- |
| `Spacebar` | Play / pause the capture |
| Left-drag | Rotate the view |
| Right-drag or scroll | Zoom |
| Middle-drag | Pan |
| `R` | Reset camera to fit all points |
| `S` / `3` | Surface vs. point rendering (press `3` for a quick point-size toggle) |
| `Ctrl+Spacebar` | Spreadsheet view (inspect per-point X/Y/Z, range, intensity) |

If the cloud looks empty, it is usually the camera: press `R` to reframe, and confirm the timeline is not parked on an empty frame.

### Inject an object (`delay_ctrl`)

With `DUT=delay_ctrl`, the spoofed geometry comes from a depth map in `delay_lut`. Each firing slot stores `{fire_en, tof_ticks}`, so `fire_en` carves the object's silhouette and `tof_ticks` sets its apparent range in that direction. Two generators can author it, selected by `SHAPE_SRC`:

**`SHAPE_SRC=paint` (default) — `shape_gen.py`, fast angle-space shapes:**

```bash
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_OBJECT=slab SHAPE_RANGE=8.0
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_OBJECT=sphere SHAPE_RANGE=12 SHAPE_DEPTH=6 SHAPE_SPAN=1.0
make -C sim shape SHAPE_OBJECT=slab SHAPE_RANGE=8.0 SHAPE_CYCLES=50   # write shape_lut.mem only
```

`SHAPE_OBJECT` is `wall`, `slab`, `sphere`, `pyramid`, or `cone`. `SHAPE_RANGE` is the apparent distance in metres; `SHAPE_DEPTH` is how far a curved object bulges toward the sensor; `SHAPE_SPAN` (0..1) is the fraction of the field of view it fills.

**`SHAPE_SRC=trace` — `object_to_delaymap.py`, geometrically-correct ray-traced objects:**

```bash
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_SRC=trace OBJ_OBJECT=cone OBJ_DIST=6
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_SRC=trace OBJ_OBJECT=tree OBJ_DIST=11 OBJ_HEIGHT=5 OBJ_RADIUS=2.3 OBJ_POROSITY=0.35 SHAPE_CYCLES=200
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_SRC=trace OBJ_OBJECT=car OBJ_DIST=7 SENSOR_HEIGHT=0.4 SHAPE_CYCLES=180
make -C sim uvm-cloud DUT=delay_ctrl SHAPE_SRC=trace OBJ_OBJECT=stopsign OBJ_DIST=4 SHAPE_CYCLES=120
```

This places a rigid 3D object (`cone`, `sphere`, `tree`, `car`, or `stopsign`) standing on the ground and ray-traces it, so a traffic cone renders with straight sides and a flat base and a car shows a body-plus-cabin silhouette (with wheels when close enough to resolve them). A `car` is a two-box side profile using fixed real-world dimensions. A `stopsign` is a flat octagonal plate on a thin pole, default US size (0.76 m), centred on the sensor horizon so the octagon resolves (set `OBJ_HEIGHT=2.5` for a realistic roadside mount, which needs standoff or it climbs above the top beam). A `tree` is a solid trunk under a *volumetric* canopy: rather than an opaque surface, the crown is a set of leaf-filled ellipsoid lobes and each beam's return is drawn from inside the volume by Beer–Lambert extinction, so returns scatter in depth, dense in the body and sparse at the soft edges — the fuzzy cloud a real LiDAR sees. Knobs: `OBJ_DIST` (forward distance, m), `OBJ_HEIGHT`, `OBJ_RADIUS`, `SENSOR_HEIGHT`. For the tree, `OBJ_POROSITY` (0..1) thins the canopy density (more gaps, softer edges), and `OBJ_SEED` varies the (reproducible) canopy shape.

**Frame width (azimuth coverage).** One frame is `SHAPE_CYCLES` × `SHAPE_CHANNELS` slots and spans `SHAPE_CYCLES × ~0.2°` of azimuth — so the default 50 cycles cover only ~10°. Wide objects (a broadside car is ~4.4 m) need a wider frame: raise `SHAPE_CYCLES` (e.g. `180` ≈ 36°). The depth-map `DEPTH`, the LUT size, and the number of firing cycles all follow `SHAPE_CYCLES` automatically (via a generated `lut_frame.svh` header), and the simulation takes proportionally longer. The 50-cycle default plays back one standard frame for the smaller objects.

### Make settings and cleanup

The main settings are defined in [sim/Makefile](sim/Makefile):

- `TEST` and `TOP` select the Icarus testbench and top module.
- `DUT` selects the UVM device under test (`ping_pong` or `delay_ctrl`); required for `uvm`, `uvm-cloud`, and `uvm-waves`.
- `UVM_TEST` selects the UVM test (defaults per `DUT`).
- `UVM_VERBOSITY` and the `ping_pong` `*_TICKS` overrides configure verbosity and DUT timing where supported by the shell.
- `SHAPE_SRC` picks the depth-map generator (`paint` = `shape_gen.py`, `trace` = `object_to_delaymap.py`).
- `SHAPE_OBJECT`, `SHAPE_RANGE`, `SHAPE_DEPTH`, `SHAPE_SPAN`, `SHAPE_CYCLES`, `SHAPE_CHANNELS` author the painted depth map.
- `OBJ_OBJECT` (`cone`/`sphere`/`tree`/`car`/`stopsign`), `OBJ_DIST`, `OBJ_HEIGHT`, `OBJ_RADIUS`, `SENSOR_HEIGHT` author the ray-traced depth map (`SHAPE_SRC=trace`); `OBJ_POROSITY` and `OBJ_SEED` shape the tree's foliage.
- `SHAPE_CYCLES` also sets the azimuth frame width; raise it for wide objects (the LUT `DEPTH` and firing-cycle count follow automatically).
- `PYTHON`, `PLOT`, and `SHOW_PLOT` configure Python post-processing.

Run `make -C sim help` for the full list of targets and examples.

Build outputs are stored under `sim/behav/`. To remove them:

```bash
make -C sim clean
```

This removes the contents of `sim/behav/`; copy any logs, traces, or point-cloud files you want to keep before cleaning.
