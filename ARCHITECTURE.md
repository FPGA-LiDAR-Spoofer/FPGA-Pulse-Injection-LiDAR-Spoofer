# Architecture — How This LiDAR Spoofer Works

> **Who this is for:** anyone new to the project. No prior hardware or LiDAR
> knowledge assumed. Every special term is defined the first time it appears.

---

## What This Project Is

A **LiDAR** is the spinning laser scanner on top of a self-driving car. It
measures distances by firing laser pulses and timing their echoes, building a
3D map of the world around it.

This project builds an **FPGA** (a reprogrammable hardware chip) that sits near
a LiDAR and **tricks it into "seeing" objects that aren't there** — a fake wall,
a fake traffic cone — by firing its own laser pulses back at the LiDAR at
carefully chosen moments. That's what "spoofing" means here.

It is a **security research** project: by understanding exactly how a LiDAR can
be fooled, we learn how to defend against it.

### Core Idea: In LiDAR's, Distance Is Measured as Time

A LiDAR doesn't have a tape measure. It measures distance with a stopwatch:

```
   LiDAR fires a laser  ----------------------->  real object
                        <-----------------------
   LiDAR hears the echo

   The longer the echo takes to come back, the farther away the object is.
```

The time for the round trip is called the **Time of Flight (ToF)**. Light
travels about **0.3 metres per nanosecond** (a nanosecond is a billionth of a
second), so:

```
   distance  =  (speed of light  ×  time of flight)  ÷  2
                                                       ↑ divide by 2 because
                                                         the light goes there
                                                         AND back
```

**The whole trick of this project:** if we send the LiDAR a *fake* echo after a
delay we choose, it will compute a *fake* distance. Short delay → object looks
close. Long delay → object looks far. By choosing a different delay for every
single laser pulse, we can paint a whole fake 3D shape.

### Velodyne VLP-16 as an Example

Throughout this project we use the **Velodyne VLP-16** — a real, popular LiDAR —
as a concrete example, because it lets us use real numbers:

- **16 channels**, at fixed up/down angles (−15° … +15°)
- spins at **600 RPM** (10 spins per second)
- the head turns about **0.2° per cycle** at this speed

**But the design is not locked to the VLP-16.** The number of channels, their
angles, the spin speed, and the clock rate are all **configurable parameters**.
The VLP-16 is simply the sensor we tuned the *prototype* against. Swapping in a
different spinning LiDAR means changing numbers, not redesigning the system.

---

## Reference Constants

The numbers the whole project is built on. The LiDAR ones are the VLP-16 example
values; the FPGA ones are our prototype's. (Sources: `sensor_profiles.py` for the
sensor, the RTL parameters for the chip.)

**LiDAR (VLP-16 example)**

| Constant | Value | What it means |
|----------|-------|---------------|
| Channels | **16** | stacked beams, elevations −15° … +15° |
| Spin speed | **600 RPM** (10 Hz) | how fast the head rotates |
| One full rotation | **100 ms** | time for a 360° sweep (= 1 / 10 Hz) |
| Rotation speed | **3.6 × 10⁻⁶ °/ns** | degrees turned per nanosecond |
| Firing cycle period | **≈ 55.3 µs** | time to fire all 16 channels once |
| Azimuth per cycle | **≈ 0.2°** | how far the head turns between cycles |
| Cycles per rotation | **≈ 1808** | full-circle snapshots (hence the "revolution" test) |
| Receive window | **667 ns** | how long it listens for an echo after each shot |
| Min / max range | **0.5 m / 100 m** | dead-zone and farthest valid distance |

**FPGA (prototype)**

| Constant | Value | What it means |
|----------|-------|---------------|
| Core clock | **250 MHz** | the chip's fast clock |
| Tick period | **4 ns** | one clock beat (= 1 / 250 MHz); all delays are counted in ticks |
| Range per tick | **≈ 0.60 m** | distance resolution: `c_air × 4 ns ÷ 2` |
| `tof_ticks` field | **9 bits** (max 511) | delay range stored per slot → up to ~306 m before the field overflows (so 100 m fits easily) |
| `fire_en` field | **1 bit** | per slot: emit a pulse here, or stay silent |
| Pulse width | **3 ticks** (`delay_ctrl`) | how long the fake pulse stays HIGH (12 ns) |
| Sync latency | **≈ 2 ticks** | fixed delay the chip adds (2-FF sync + edge detect + FSM); the generators subtract it so ranges come out right |
| LUT depth (sim frame) | **800** = 50 cycles × 16 channels | one simulated frame's worth of slots |

**Speed of light used (must match everywhere)**

| Constant | Value |
|----------|-------|
| Light in vacuum | 0.299792458 m/ns |
| Air refractive index | 1.0003 |
| Light in air (`c_air`) | **≈ 0.29970 m/ns** |

The range formula tying it all together:

```
   tof_ns = 2 × range ÷ c_air
   ticks  = round(tof_ns ÷ 4 ns) − 2        ← the −2 is the sync latency
   range  = (c_air × ticks × 4 ns) ÷ 2      ← going the other way
```

---

## Glossary

| Term | Plain-English meaning |
|------|----------------------|
| **Channel** | One of the LiDAR's stacked laser beams, each aimed at a different **up/down angle**. Our example sensor has 16 of them, from 15° down to 15° up. Think of them as the rungs of a ladder of lasers. |
| **Elevation** | The up/down angle of a beam (which channel it is). "+15°" points up, "−15°" points at the ground. |
| **Cycle** | One "snapshot" moment as the LiDAR spins. In each cycle all the channels fire once. The next cycle happens a tiny rotation later. |
| **Azimuth** | The left/right angle — *which direction the spinning head is pointing* during a cycle. As cycles go up, azimuth sweeps around. |
| **Slot** | One (cycle, channel) pair = one single laser beam = one fake "pixel" we can control. Slots are numbered: `slot = cycle × channels + channel`. |
| **Range** | The distance to a surface, in metres. What we ultimately want to fake. |
| **Tick** | One beat of the FPGA's fast clock. Our chip runs at 250 MHz, so **1 tick = 4 nanoseconds**. The FPGA measures all delays in ticks. |
| **Depth map** | A list with one range value per slot — i.e. "how far away should each beam's fake surface appear." This is the fake object, stored as numbers. |
| **LUT** | "Look-Up Table" — a small memory inside the FPGA that holds the depth map. The chip reads one entry per laser shot. |
| **BRAM** | "Block RAM" — the actual memory hardware on the FPGA chip that the LUT lives in. |
| **Ray tracing** | A geometry technique: to find what a laser beam hits, you draw its straight-line path ("ray") out into 3D space and calculate the first surface it crosses. (Same math used in video-game graphics.) |
| **FSM** | "Finite State Machine" — a small digital circuit that steps through a fixed list of states (like "waiting", "firing"). The brain that times each fake pulse. |
| **RTL** | "Register-Transfer Level" — the style of code (SystemVerilog) used to describe the actual digital hardware of the FPGA. |
| **UVM** | "Universal Verification Methodology" — an industry-standard framework for *testing* hardware in simulation before building it. |

---

## Data Formats Used at Each Stage

Different parts of the project describe the same reality in **different formats**.
Knowing which is which prevents almost all confusion:

| Format | What it looks like | Who uses it |
|--------|--------------------|-------------|
| **3D geometry (X, Y, Z)** | A point in space: metres right, forward, up. | `object_to_delaymap.py` (input scene); `pointcloud_viewer.py`; VeloView. |
| **Angle + Range (azimuth, elevation, range)** | A direction + a distance. "20° left, 3° up, 6 m away." | The LiDAR's natural view; `virtual_receiver.py` converts between this and X,Y,Z. |
| **Slot + Ticks** `{fire?, tof_ticks}` | Pure hardware: "for beam #N, wait this many clock ticks, then fire." | The `.mem` depth-map file and the **FPGA RTL**. No metres, no angles — just counts. |
| **Raw pulse events (time, which beam)** | "At 1234 ns, beam (cycle 5, channel 8) fired." | The simulation trace CSV that the hardware test produces. |

Here is the chain of hand-offs. Each program writes a **file**, and the next
program reads it. Read it top to bottom: *program → the file it writes (and what's
in it) → the program that reads it next.*

```
   object_to_delaymap.py   (Python)
          │  writes
          ▼
   shape_lut.mem            = for each beam: fire? + delay-in-ticks
          │  read by
          ▼
   delay_ctrl RTL, in xsim  (SystemVerilog + UVM)
          │  writes
          ▼
   uvm_pulse_trace.csv      = when each beam actually fired (in ns)
          │  read by
          ▼
   virtual_receiver.py      (Python)
          │  writes
          ▼
   points.csv / .pcd / .pcap = the fake object as 3D points (X, Y, Z)
          │  read by
          ▼
   pointcloud_viewer.py     (Python)   [or open the .pcap in VeloView]
          │  writes
          ▼
   pointcloud.png           = a picture of the points
```

The format starts as 3D geometry, is squeezed into plain hardware counts
(ticks) for the FPGA in the middle, and is rebuilt into 3D geometry at the end.
The files — `.mem`, `.csv`, `.pcap`, `.png` — are the hand-off points.

---

## The Two Spoofer Designs

This repo contains **two** spoofer circuits. They share the same front end but
differ in how clever they are.

### ping_pong_ctrl — Fixed-Range Ring

Every laser shot gets the **same fixed delay**. Same delay = same fake distance
in every direction. The result is a fake **cylinder/ring** at one distance all
the way around — useful, but only one shape.

It uses two timing FSMs that take turns ("ping-pong") so that if laser shots
arrive very close together, one FSM can start a new fake pulse while the other
is still finishing — no shot gets dropped.

```
   lidar pulse ─► trigger_capture ─► toggle ─┬─► FSM A ─┐
                                             └─► FSM B ─┴─► spoof pulse out
```

### delay_ctrl — Arbitrary 3D Object

This is the heart of the project. It stores a **different delay per slot** in the
LUT, so **every beam can fake a different distance** — which means we can paint
*arbitrary 3D shapes*, not just rings. This is the "object in memory" design.

```
                          ┌──────────────────────────────────────────┐
   lidar pulse ─► trigger_capture ─►  │  delay_lut (BRAM depth map)  │
   (fake echo              │          │  reads one slot per shot:    │
    request)               │          │  {fire_en, tof_ticks}        │
                           │          └───────────────┬──────────────┘
                           │                          │
                           ▼                          ▼
                    ┌─────────────────────────────────────────┐
                    │  firing FSM:                            │
                    │   IDLE → WAIT_DELAY(tof_ticks) →        │ ─► spoof pulse out
                    │         FIRE_PULSE(width) → back to IDLE│    (to laser diode)
                    └─────────────────────────────────────────┘
```

---

## delay_ctrl RTL Architecture

The FPGA code (in `src/rtl/`) is built from small, single-job modules:

```
   async pulse from the real world (noisy, unpredictable timing)
        │
        ▼
   ┌──────────────────┐   trigger_capture.sv
   │  sync_2ff        │   • sync_2ff: two flip-flops in a row. Safely brings the
   │  + edge_detector │     outside pulse into the chip's clock (prevents glitches).
   └────────┬─────────┘   • edge_detector: emits ONE clean 1-tick "trig_valid"
            │               pulse on the rising edge. = "a laser shot just arrived."
            ▼
   ┌──────────────────┐   delay_lut.sv  (lives in BRAM)
   │  depth-map LUT   │   • Holds DEPTH entries (e.g. 800 = 50 cycles × 16 channels).
   │  addr → word     │   • Each entry is 10 bits: { fire_en[1] , tof_ticks[9] }.
   │  {fire, ticks}   │   • Reads the CURRENT slot; bumps to the next slot only
   └────────┬─────────┘     AFTER the shot is used ("prefetch" — the read is
            │               registered, so it needs a tick to settle).
            ▼
   ┌──────────────────┐   delay_ctrl.sv  (the FSM)
   │  3-state FSM     │   IDLE:       wait for trig_valid.
   │                  │   WAIT_DELAY: count down tof_ticks (the fake distance).
   │                  │   FIRE_PULSE: drive the output HIGH for PULSE_WIDTH_TICKS,
   └────────┬─────────┘               then advance the LUT and go back to IDLE.
            ▼
      spoof_pulse_o  ──►  (in real hardware) a laser diode that fires the fake echo
```

**Why "fire_en"?** Some directions should show *nothing* (empty sky, a gap next
to the object). A slot with `fire_en = 0` means "skip this beam" — the FSM just
advances the pointer and stays silent. That's how a shape can have edges.

**Why count in ticks, not metres?** Hardware can't do metres or division on the
fly cheaply. It can only count clock beats. So all the "metres → ticks"
arithmetic is done **ahead of time by software**, and the chip just counts.

**The `.mem` file** (`shape_lut.mem`) is the bridge: a plain text file, one line
per slot, each line a 3-digit hex number encoding `{fire_en, tof_ticks}`. The
software writes it; the hardware loads it into BRAM at startup.

---

## Creating the Depth Map: The Generator Programs

Both live in `sim/virtual_lidar/` and both output the same `shape_lut.mem`.
They differ in **how** they decide each slot's range.

### shape_gen.py — Angle-Space Painting

Directly assigns a range to each (cycle, channel) using simple formulas
(e.g. "fire a rectangle," "make the middle nearer"). Quick and good for flat
shapes like walls and panels. Because it works in angle-space, curved shapes can
look slightly warped — fine for testing, not physically exact.

### object_to_delaymap.py — Ray Tracing

This one builds a **real 3D object** and traces laser beams at it. Here is the
exact process:

**INPUT:** just numbers on the command line — which object (`cone`, `sphere`,
`tree`, or `car`), how big (`--obj-height`, `--obj-radius`), where it stands
(`--dist` metres ahead, `--sensor-height` metres off the ground), and the sensor
grid (cycles, channels). No files go in. Composite objects are built from simple
primitives: a **tree** is a cylinder trunk plus a lumpy cluster of foliage
blobs, a **car** is two boxes (body + cabin) plus two wheels. When a ray could
hit more than one primitive, the nearest hit wins — that is exactly how real
occlusion works. The tree foliage can also be made *porous* (a fraction of leaf
returns randomly dropped) so beams pass through gaps, like real foliage.

**PROCESS:**

```
   for every slot (each cycle × each channel):

   1. BUILD THE BEAM.
      channel → up/down angle (elevation, from the sensor's angle table)
      cycle   → left/right angle (azimuth = cycle × 0.2°)
      Combine into a straight arrow pointing out from the LiDAR.

                 up
                  │     , •  ← the 3D cone standing on the ground
             beam │   ,/ │
      LiDAR ●─────┼─ •   │
                  │   `\ │
                  │     ` •
                 down

   2. TRACE THE RAY.
      Extend the arrow and solve, with geometry, WHERE it first touches the
      object's surface. (For a cone or sphere this is a quadratic equation —
      a line can cross a curved surface at 0, 1, or 2 points; we keep the
      nearest point that's in front of the sensor.)

   3. GET THE RANGE.
      The distance from the LiDAR to that touch-point = the range, in metres.
      If the beam misses the object entirely → this slot stays silent.

   4. METRES → TICKS.
      tof_ns = 2 × range ÷ speed_of_light
      ticks  = round(tof_ns ÷ 4ns)  −  2   (the −2 cancels the chip's own
                                             fixed internal delay)

   5. WRITE THE SLOT.
      hit  → { fire_en = 1, ticks }
      miss → { fire_en = 0 }  (000)
```

**OUTPUT:** `shape_lut.mem` — 800 lines of hex, ready for the FPGA.

Because the ranges now come from a **real surface**, the object reconstructs
correctly (a cone comes out with straight sloping sides and a flat base, instead
of a curled-up blob). This is the physically faithful generator.

---

## Reconstructing and Viewing the Result

After the hardware (simulation) replays the depth map, we need to see what it
actually produced.

- **`virtual_receiver.py`** reads the raw pulse-event trace, turns each fake
  echo's delay back into a **range**, pairs it with the beam's **azimuth** and
  **elevation**, and converts that (angle + range) into a 3D point **(X, Y, Z)**:

  ```
     z = range × sin(elevation)          ← height
     horizontal = range × cos(elevation)
     x = horizontal × sin(azimuth)       ← left/right
     y = horizontal × cos(azimuth)       ← forward
  ```

  It writes `points.csv`, `points.pcd`, and `vlp16_scan.pcap` (a file the free
  **VeloView** LiDAR viewer can open, exactly as if a real sensor recorded it).

- **`pointcloud_viewer.py`** turns `points.csv` into a quick `pointcloud.png`
  image so you can eyeball the result without extra software.

- **`sensor_profiles.py`** holds the per-sensor numbers (channel angles, spin
  speed, ranges). This is the one place you edit to model a *different* LiDAR.

---

## End-to-End Flow: make uvm-cloud

This is the command that runs everything end to end. `uvm-cloud` just means "run
the hardware simulation, then build the point cloud from its output." Here is
exactly what runs, in order:

```
  make uvm-cloud DUT=delay_ctrl SHAPE_SRC=trace OBJ_OBJECT=cone OBJ_DIST=6
  │
  │  ── STAGE 1: software builds the fake object ──────────────────────────
  ├─► object_to_delaymap.py       (ray-traces the cone)
  │        └── writes ►  shape_lut.mem        [format: slot + ticks]
  │
  │  ── STAGE 2: compile & run the hardware in simulation (Vivado) ─────────
  ├─► xvlog   compiles the SystemVerilog (RTL + the UVM test code)
  ├─► xelab   "elaborates" it — links everything into a runnable model
  ├─► xsim    runs the simulation. INSIDE this one run:
  │            • the DUT (delay_ctrl) loads shape_lut.mem into its BRAM
  │            • the UVM driver injects fake "laser shot arrived" pulses,
  │              and records each real shot as ground-truth (LIDAR_TX)
  │            • the DUT replays the LUT, emitting spoof pulses after the
  │              stored delays
  │            • the UVM monitor watches the pulses go by
  │            • the SCOREBOARD checks every slot's delay against the .mem
  │              (prints "SCB_SUMMARY ... PASSED" if the hardware is correct)
  │            • the trace logger writes ►  uvm_pulse_trace.csv
  │                                         [format: pulse events — time + beam]
  │
  │  ── STAGE 3: software rebuilds the 3D object from what the hardware did ─
  ├─► virtual_receiver.py   reads uvm_pulse_trace.csv
  │        └── writes ►  points.csv / points.pcd / vlp16_scan.pcap
  │                      [format: angle+range → X,Y,Z]
  │
  └─► pointcloud_viewer.py  reads points.csv
           └── writes ►  pointcloud.png        [a picture you can open]
```

**DUT** = "Device Under Test," the piece of hardware being simulated. The
Makefile lets you pick which one with `DUT=delay_ctrl` or `DUT=ping_pong`.

---

## The Round Trip Proves Correctness

Notice that the pipeline folds in half:

```
   a 3D cone  ──► [ranges] ──► FPGA hardware ──► [ranges] ──► a 3D cone
               ▲                                            ▲
         Stage 1 turns an object                   Stage 3 turns the result
         INTO delays...                            BACK INTO an object.
```

If the FPGA design is correct, **the cone that comes out the end matches the
cone we put in the front.** The scoreboard checks this mathematically (delay by
delay), and the point cloud lets a human confirm it visually. That round trip is
the core test of the whole system.

---

## Configurable LiDAR Emulation

The UVM testbench isn't hard-wired to one sensor or one FPGA design. Key numbers
— channel count, each channel's elevation angle, spin speed / azimuth-per-cycle,
clock period, pulse width, and which optional features a given design has — are
passed in as **configuration**, not baked into the test. To model a different
spinning LiDAR you change those numbers (and `sensor_profiles.py` on the software
side); the test logic itself stays the same. The VLP-16 values are just the
defaults for this prototype.

---

## File Map

```
  src/rtl/                        the FPGA hardware (SystemVerilog)
    trigger_capture.sv            clean up the incoming pulse (sync + edge detect)
      sync_2ff.sv  edge_detector.sv
    delay_lut.sv                  the depth-map memory (BRAM)
    delay_ctrl/delay_ctrl.sv      the clever "any 3D object" spoofer  ← main design
    ping_pong/ping_pong_ctrl.sv   the simple "fixed ring" spoofer
    continuous_fire/fire_cont.sv  an earlier continuous variant

  sim/virtual_lidar/              the software (Python, standard library only)
    object_to_delaymap.py         ray-traces a real 3D object → shape_lut.mem
    shape_gen.py                  fast angle-space shapes → shape_lut.mem
    virtual_receiver.py           pulse trace → 3D points (.csv/.pcd/.pcap)
    pointcloud_viewer.py          points → pointcloud.png
    sensor_profiles.py            per-LiDAR numbers (VLP-16 by default)
    vlp16_pcap_writer.py          writes VeloView-compatible capture files

  tests/uvm/                      the UVM testbench (SystemVerilog)
    agent/   driver, monitor, sequencer, config
    env/     environment, scoreboard, trace logger
    tb/      testbench tops (lut_tb_top = delay_ctrl, lidar_tb_top = ping_pong)
    tests/   the actual test cases
  tests/sanity/                   quick lightweight smoke tests (Icarus)

  sim/Makefile                    the control panel: one command runs it all
```

---

*VLP-16 figures (16 channels, 600 RPM, ~0.2°/cycle, 4 ns tick) are the
prototype's reference example. The architecture is parameterized for other
spinning dToF LiDARs.*
