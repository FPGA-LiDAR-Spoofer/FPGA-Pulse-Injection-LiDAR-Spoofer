"""
shape_gen.py

Generate a delay_lut depth map (shape_lut.mem, $readmemh format) describing a
fake object for the FPGA LiDAR spoofer to paint.

The LUT is indexed by firing slot: slot = cycle_id * num_channels + channel_id.
Each 10-bit word is { fire_en[9], tof_ticks[8:0] }:
    fire_en == 1  -> emit a spoof return in this (azimuth, elevation) direction
    tof_ticks     -> apparent round-trip delay -> apparent RANGE of the surface

Range -> ticks:
    tof_ns  = 2 * range_m / c_air
    ticks   = round(tof_ns / tick_ns) - sync_latency_ticks
(sync_latency_ticks compensates for the DUT's 2-FF sync + edge-detect + FSM
 overhead, ~3 ticks, so the RENDERED range matches the requested range.)

Zero external dependencies (Python 3.8+ standard library only).

Examples:
    python shape_gen.py --object slab --range 8 --out shape_lut.mem
    python shape_gen.py --object wall --range 15 --cycles 50 --out shape_lut.mem
"""

import argparse
from pathlib import Path

# Must match virtual_receiver.py so rendered ranges agree.
SPEED_OF_LIGHT_VACUUM_M_PER_NS = 0.299792458
AIR_REFRACTIVE_INDEX = 1.0003
C_AIR_M_PER_NS = SPEED_OF_LIGHT_VACUUM_M_PER_NS / AIR_REFRACTIVE_INDEX

FIRE_EN_BIT = 1 << 9
TOF_MASK = 0x1FF  # 9 bits


def range_to_ticks(range_m: float, tick_ns: float, sync_latency_ticks: int) -> int:
    """Convert a desired apparent range (m) to a tof_ticks LUT field."""
    tof_ns = (2.0 * range_m) / C_AIR_M_PER_NS
    ticks = round(tof_ns / tick_ns) - sync_latency_ticks
    if ticks < 0:
        ticks = 0
    if ticks > TOF_MASK:
        raise ValueError(
            f"range {range_m} m -> {ticks} ticks exceeds 9-bit field "
            f"(max {TOF_MASK}); reduce range or increase tick period"
        )
    return ticks


def word(fire_en: bool, tof_ticks: int) -> int:
    return (FIRE_EN_BIT if fire_en else 0) | (tof_ticks & TOF_MASK)


def build_shape(args) -> list:
    """Return a list of DEPTH 10-bit words for the chosen object."""
    depth = args.cycles * args.channels
    obj_ticks = range_to_ticks(args.range, args.tick_ns, args.sync_latency_ticks)

    words = [0] * depth  # default: fire_en=0 everywhere (empty scene)

    if args.object == "wall":
        # Fire every slot at one range: a (slightly curved) wall filling the FOV.
        for slot in range(depth):
            words[slot] = word(True, obj_ticks)

    elif args.object == "slab":
        # A rectangular panel floating in the FOV: fire only inside a
        # [cyc_lo..cyc_hi) x [ch_lo..ch_hi) window of the azimuth/elevation grid.
        cyc_lo = args.cycles // 4
        cyc_hi = args.cycles - args.cycles // 4
        ch_lo = args.channels // 4
        ch_hi = args.channels - args.channels // 4
        for cyc in range(cyc_lo, cyc_hi):
            for ch in range(ch_lo, ch_hi):
                words[cyc * args.channels + ch] = word(True, obj_ticks)

    else:
        raise ValueError(f"unknown object: {args.object}")

    return words, obj_ticks, depth


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--object", choices=["wall", "slab"], default="slab",
                   help="shape to paint (default: slab)")
    p.add_argument("--range", type=float, default=8.0,
                   help="apparent range of the object in metres (default: 8.0)")
    p.add_argument("--cycles", type=int, default=50,
                   help="number of firing cycles = azimuth steps (default: 50)")
    p.add_argument("--channels", type=int, default=16,
                   help="vertical channels per cycle (default: 16)")
    p.add_argument("--tick-ns", type=float, default=4.0,
                   help="core clock tick period in ns (default: 4.0 = 250 MHz)")
    p.add_argument("--sync-latency-ticks", type=int, default=2,
                   help="DUT sync+FSM overhead to subtract, measured ~2 ticks (default: 2)")
    p.add_argument("--out", type=Path, default=Path("shape_lut.mem"),
                   help="output .mem path (default: shape_lut.mem)")
    args = p.parse_args()

    words, obj_ticks, depth = build_shape(args)

    lines = [f"{w:03x}" for w in words]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(lines) + "\n", encoding="utf-8")

    fired = sum(1 for w in words if w & FIRE_EN_BIT)
    print(f"[shape_gen] object={args.object} range={args.range} m "
          f"-> tof_ticks={obj_ticks} ({obj_ticks * args.tick_ns:.1f} ns)")
    print(f"[shape_gen] depth={depth} ({args.cycles} cyc x {args.channels} ch), "
          f"fired slots={fired}, empty={depth - fired}")
    print(f"[shape_gen] wrote {args.out}")


if __name__ == "__main__":
    main()
