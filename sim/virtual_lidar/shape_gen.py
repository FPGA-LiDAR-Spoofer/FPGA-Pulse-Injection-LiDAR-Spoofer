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
import math
from pathlib import Path

# Must match virtual_receiver.py so rendered ranges agree.
SPEED_OF_LIGHT_VACUUM_M_PER_NS = 0.299792458
AIR_REFRACTIVE_INDEX = 1.0003
C_AIR_M_PER_NS = SPEED_OF_LIGHT_VACUUM_M_PER_NS / AIR_REFRACTIVE_INDEX

FIRE_EN_BIT = 1 << 9
TOF_MASK = 0x1FF  # 9 bits

# VLP-16 channel -> elevation angle (deg). The firing order is INTERLEAVED, not
# monotonic, so any object whose vertical shape matters (e.g. a cone) must be
# built against real elevation, not the raw channel index. Must match
# sensor_profiles.py.
VLP16_ELEVATION_DEG = (
    -15.0,  1.0, -13.0,  3.0,
    -11.0,  5.0,  -9.0,  7.0,
     -7.0,  9.0,  -5.0, 11.0,
     -3.0, 13.0,  -1.0, 15.0,
)


def channel_elevations(num_channels: int) -> list:
    """Elevation angle (deg) for each channel index."""
    if num_channels == len(VLP16_ELEVATION_DEG):
        return list(VLP16_ELEVATION_DEG)
    # Fallback for non-VLP16 channel counts: evenly spaced -15..+15, monotonic.
    if num_channels == 1:
        return [0.0]
    return [-15.0 + 30.0 * i / (num_channels - 1) for i in range(num_channels)]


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
    """Return a list of DEPTH 10-bit words for the chosen object.

    Flat objects (wall, slab) fire every slot at ONE range. Curved objects
    (sphere, pyramid) give each slot its OWN range, which is what makes the
    delay_ctrl LUT worth having: a true per-direction depth map.
    """
    depth = args.cycles * args.channels
    obj_ticks = range_to_ticks(args.range, args.tick_ns, args.sync_latency_ticks)

    words = [0] * depth  # default: fire_en=0 everywhere (empty scene)

    # Centred window covering a fraction --span of the azimuth x elevation grid
    # (span=0.5 -> middle half; span=1.0 -> the whole FOV, densest possible).
    half = max(0.0, min(args.span, 1.0)) / 2.0
    cyc_lo = round(args.cycles * (0.5 - half))
    cyc_hi = round(args.cycles * (0.5 + half))
    ch_lo = round(args.channels * (0.5 - half))
    ch_hi = round(args.channels * (0.5 + half))
    cyc_mid = (cyc_lo + cyc_hi - 1) / 2.0
    ch_mid = (ch_lo + ch_hi - 1) / 2.0
    cyc_rad = max((cyc_hi - cyc_lo) / 2.0, 1e-9)
    ch_rad = max((ch_hi - ch_lo) / 2.0, 1e-9)

    def place(cyc, ch, range_m):
        ticks = range_to_ticks(range_m, args.tick_ns, args.sync_latency_ticks)
        words[cyc * args.channels + ch] = word(True, ticks)

    if args.object == "wall":
        # Fire every slot at one range: a (slightly curved) wall filling the FOV.
        for slot in range(depth):
            words[slot] = word(True, obj_ticks)

    elif args.object == "slab":
        # A flat rectangular panel floating in the FOV.
        for cyc in range(cyc_lo, cyc_hi):
            for ch in range(ch_lo, ch_hi):
                words[cyc * args.channels + ch] = word(True, obj_ticks)

    elif args.object == "sphere":
        # A dome bulging toward the LiDAR: nearest at the centre, receding to
        # the requested range at the rim. range = base - depth*sqrt(1 - n^2).
        for cyc in range(cyc_lo, cyc_hi):
            for ch in range(ch_lo, ch_hi):
                dx = (cyc - cyc_mid) / cyc_rad
                dy = (ch - ch_mid) / ch_rad
                n2 = dx * dx + dy * dy
                if n2 <= 1.0:
                    place(cyc, ch, args.range - args.depth * math.sqrt(1.0 - n2))

    elif args.object == "pyramid":
        # A 4-sided pyramid pointing at the LiDAR: apex nearest at the centre,
        # faces sloping back to the requested range at the edges.
        for cyc in range(cyc_lo, cyc_hi):
            for ch in range(ch_lo, ch_hi):
                dx = abs(cyc - cyc_mid) / cyc_rad
                dy = abs(ch - ch_mid) / ch_rad
                edge = max(dx, dy)  # 0 at apex, 1 at base
                place(cyc, ch, args.range - args.depth * (1.0 - edge))

    elif args.object == "cone":
        # An upright cone standing on the ground, apex pointing up. Built in REAL
        # elevation space (channel order is interleaved) so it renders as a clean
        # triangle: wide circular base at the lowest elevations, narrowing to a
        # point at the top. Azimuth half-width shrinks with height; at each height
        # the near-facing surface is a circular arc (nearest on the centre ridge,
        # receding to args.range at the sides).
        elevs = channel_elevations(args.channels)
        el_min, el_max = min(elevs), max(elevs)
        el_apex = el_min + (el_max - el_min) * max(0.0, min(args.span, 1.0))
        hw_base = max((cyc_hi - cyc_lo) / 2.0, 1e-9)  # azimuth half-width at ground
        for ch in range(args.channels):
            el = elevs[ch]
            if el < el_min or el > el_apex:
                continue
            t = (el - el_min) / max(el_apex - el_min, 1e-9)  # 0 ground .. 1 apex
            hw = hw_base * (1.0 - t)
            for cyc in range(args.cycles):
                dcyc = cyc - cyc_mid
                if abs(dcyc) <= hw + 0.5:  # +0.5 keeps the apex column populated
                    frac = dcyc / hw if hw > 1e-9 else 0.0
                    frac = max(-1.0, min(frac, 1.0))
                    bulge = args.depth * (1.0 - t) * math.sqrt(1.0 - frac * frac)
                    place(cyc, ch, args.range - bulge)

    else:
        raise ValueError(f"unknown object: {args.object}")

    return words, obj_ticks, depth


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--object",
                   choices=["wall", "slab", "sphere", "pyramid", "cone"],
                   default="slab", help="shape to paint (default: slab)")
    p.add_argument("--range", type=float, default=8.0,
                   help="apparent range of the object in metres; for curved "
                        "objects this is the range at the rim (default: 8.0)")
    p.add_argument("--depth", type=float, default=3.0,
                   help="how far a curved object (sphere/pyramid) bulges toward "
                        "the LiDAR, in metres (default: 3.0)")
    p.add_argument("--span", type=float, default=0.5,
                   help="fraction of the FOV grid the object fills, 0..1 "
                        "(0.5=middle half, 1.0=whole FOV/densest; default: 0.5)")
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
    p.add_argument("--depth-header", type=Path, default=None,
                   help="also write a SystemVerilog header defining LUT_FRAME_DEPTH")
    args = p.parse_args()

    words, obj_ticks, depth = build_shape(args)

    lines = [f"{w:03x}" for w in words]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(lines) + "\n", encoding="utf-8")

    if args.depth_header:
        args.depth_header.write_text(f"`define LUT_FRAME_DEPTH {depth}\n",
                                     encoding="utf-8")

    fired = sum(1 for w in words if w & FIRE_EN_BIT)
    print(f"[shape_gen] object={args.object} range={args.range} m "
          f"-> tof_ticks={obj_ticks} ({obj_ticks * args.tick_ns:.1f} ns)")
    print(f"[shape_gen] depth={depth} ({args.cycles} cyc x {args.channels} ch), "
          f"fired slots={fired}, empty={depth - fired}")
    print(f"[shape_gen] wrote {args.out}")


if __name__ == "__main__":
    main()
