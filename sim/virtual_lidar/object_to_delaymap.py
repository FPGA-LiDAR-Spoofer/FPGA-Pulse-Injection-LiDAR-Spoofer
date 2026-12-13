"""
object_to_delaymap.py

Geometry-first depth-map generator for the FPGA LiDAR spoofer.

Unlike shape_gen.py (which paints apparent ranges directly in azimuth/elevation
grid space), this tool places a REAL 3D object in the scene and ray-traces it
from the LiDAR origin: for every firing slot it shoots a ray at the sensor's
true (azimuth, elevation), intersects it with the object, and stores the
resulting range. The points therefore land on a rigid surface and reconstruct
as a geometrically faithful object (a traffic cone renders with straight slant
sides and a flat base, not the curled artifact angle-space painting produces).

LUT word (10 bits): { fire_en[9], tof_ticks[8:0] }, indexed by
    slot = cycle_id * num_channels + channel_id

Sensor frame (matches virtual_receiver.spherical_to_cartesian):
    +Y = forward (azimuth 0)      +X = right      +Z = up
    ray(az, el) = (cos(el)sin(az), cos(el)cos(az), sin(el))
The LiDAR sits sensor_height metres above a flat ground plane (z = -sensor_height).
Objects stand on that ground, directly ahead at --dist metres.

Zero external dependencies (Python 3.8+ standard library only).

Examples:
    python object_to_delaymap.py --object cone --dist 6 --out shape_lut.mem
    python object_to_delaymap.py --object sphere --dist 8 --obj-radius 0.5 --out shape_lut.mem
"""

import argparse
import math
import random
from pathlib import Path

# Must match virtual_receiver.py / sensor_profiles.py so rendered ranges agree.
SPEED_OF_LIGHT_VACUUM_M_PER_NS = 0.299792458
AIR_REFRACTIVE_INDEX = 1.0003
C_AIR_M_PER_NS = SPEED_OF_LIGHT_VACUUM_M_PER_NS / AIR_REFRACTIVE_INDEX

FIRE_EN_BIT = 1 << 9
TOF_MASK = 0x1FF  # 9 bits

# VLP-16 interleaved channel -> elevation (deg). Must match sensor_profiles.py.
VLP16_ELEVATION_DEG = (
    -15.0,  1.0, -13.0,  3.0,
    -11.0,  5.0,  -9.0,  7.0,
     -7.0,  9.0,  -5.0, 11.0,
     -3.0, 13.0,  -1.0, 15.0,
)


# -----------------------------------------------------------------------------
# Sensor angle model
# -----------------------------------------------------------------------------
def channel_elevations(num_channels: int) -> list:
    """Elevation angle (deg) per channel index."""
    if num_channels == len(VLP16_ELEVATION_DEG):
        return list(VLP16_ELEVATION_DEG)
    if num_channels == 1:
        return [0.0]
    return [-15.0 + 30.0 * i / (num_channels - 1) for i in range(num_channels)]


def range_to_ticks(range_m: float, tick_ns: float, sync_latency_ticks: int):
    """Desired apparent range (m) -> tof_ticks field, or None if unrepresentable."""
    tof_ns = (2.0 * range_m) / C_AIR_M_PER_NS
    ticks = round(tof_ns / tick_ns) - sync_latency_ticks
    if ticks < 0 or ticks > TOF_MASK:
        return None
    return ticks


def word(fire_en: bool, tof_ticks: int) -> int:
    return (FIRE_EN_BIT if fire_en else 0) | (tof_ticks & TOF_MASK)


# -----------------------------------------------------------------------------
# Minimal 3D vector helpers (tuples)
# -----------------------------------------------------------------------------
def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def scale(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def solve_quadratic(a, b, c):
    """Real roots of a*t^2 + b*t + c = 0 (handles the linear a~=0 case)."""
    if abs(a) < 1e-12:
        if abs(b) < 1e-12:
            return []
        return [-c / b]
    disc = b * b - 4 * a * c
    if disc < 0:
        return []
    sq = math.sqrt(disc)
    return [(-b - sq) / (2 * a), (-b + sq) / (2 * a)]


# -----------------------------------------------------------------------------
# Ray-object intersections. O is the ray origin, d a UNIT direction, so the
# returned parameter t IS the range in metres. We return the nearest t > 0.
# -----------------------------------------------------------------------------
def intersect_cone(o, d, apex, axis, cos2, height, ground_z):
    """Upright finite cone: apex at top, `axis` points apex->base (down)."""
    co = sub(o, apex)
    dv, cov, dco, coco = dot(d, axis), dot(co, axis), dot(d, co), dot(co, co)
    a = dv * dv - cos2
    b = 2.0 * (dv * cov - dco * cos2)
    c = cov * cov - coco * cos2
    best = None
    for t in solve_quadratic(a, b, c):
        if t <= 1e-6:
            continue
        x = add(o, scale(d, t))
        if dot(sub(x, apex), axis) < 0:   # keep the base-side nappe only
            continue
        zc = x[2] - ground_z              # height above the ground plane
        if zc < -1e-6 or zc > height + 1e-6:
            continue
        if best is None or t < best:
            best = t
    return best


def intersect_sphere(o, d, center, radius):
    co = sub(o, center)
    b = 2.0 * dot(d, co)
    c = dot(co, co) - radius * radius
    best = None
    for t in solve_quadratic(1.0, b, c):
        if t > 1e-6 and (best is None or t < best):
            best = t
    return best


def intersect_box(o, d, bmin, bmax):
    """Axis-aligned box: nearest face the ray enters through (slab method)."""
    tmin, tmax = -1e30, 1e30
    for i in range(3):
        if abs(d[i]) < 1e-12:
            if o[i] < bmin[i] or o[i] > bmax[i]:
                return None
            continue
        t1 = (bmin[i] - o[i]) / d[i]
        t2 = (bmax[i] - o[i]) / d[i]
        if t1 > t2:
            t1, t2 = t2, t1
        tmin = max(tmin, t1)
        tmax = min(tmax, t2)
        if tmin > tmax:
            return None
    if tmax < 1e-6:
        return None
    t = tmin if tmin > 1e-6 else tmax
    return t if t > 1e-6 else None


def intersect_cylinder(o, d, center, radius, lo, hi, axis=2):
    """Finite cylinder running along `axis` (0=X, 1=Y, 2=Z).

    center fixes the axis line in the other two coordinates (its `axis`
    component is ignored); lo..hi clamp the extent along `axis`. A vertical
    trunk uses axis=2; a wheel lying on its side (axle along depth) uses axis=1.
    """
    i, j = [k for k in (0, 1, 2) if k != axis]
    ei, ej = o[i] - center[i], o[j] - center[j]
    a = d[i] * d[i] + d[j] * d[j]
    b = 2.0 * (ei * d[i] + ej * d[j])
    c = ei * ei + ej * ej - radius * radius
    best = None
    for t in solve_quadratic(a, b, c):
        if t <= 1e-6:
            continue
        p_ax = o[axis] + t * d[axis]
        if p_ax < lo - 1e-6 or p_ax > hi + 1e-6:
            continue
        if best is None or t < best:
            best = t
    return best


def intersect_octagon(o, d, y_plane, cx, cz, R):
    """Flat regular octagon standing upright in the plane y = y_plane, centred
    at (cx, cz), facing the sensor. R is the half flat-to-flat size (so the
    flat top/bottom/side edges sit at +/-R). A regular octagon is the set
    |x|<=R and |z|<=R and |x|+|z| <= R*sqrt(2) -- an axis square with its four
    corners sliced off at 45deg. Used for a stop-sign plate."""
    if abs(d[1]) < 1e-12:
        return None
    t = (y_plane - o[1]) / d[1]
    if t <= 1e-6:
        return None
    px = abs(o[0] + t * d[0] - cx)
    pz = abs(o[2] + t * d[2] - cz)
    if px <= R and pz <= R and (px + pz) <= R * math.sqrt(2.0):
        return t
    return None


def ellipsoid_interval(o, d, center, axes):
    """Entry/exit distances (t0 < t1) where ray o+t*d crosses an axis-aligned
    ellipsoid, or None if it misses. Unlike a surface intersect this returns the
    whole chord, so a volumetric sampler can place a return anywhere inside."""
    ox, oy, oz = (o[0] - center[0]) / axes[0], (o[1] - center[1]) / axes[1], (o[2] - center[2]) / axes[2]
    dx, dy, dz = d[0] / axes[0], d[1] / axes[1], d[2] / axes[2]
    a = dx * dx + dy * dy + dz * dz
    b = 2.0 * (ox * dx + oy * dy + oz * dz)
    c = ox * ox + oy * oy + oz * oz - 1.0
    disc = b * b - 4.0 * a * c
    if a <= 0.0 or disc <= 0.0:
        return None
    s = math.sqrt(disc)
    return ((-b - s) / (2.0 * a), (-b + s) / (2.0 * a))


def make_canopy_sampler(lobes, extinction):
    """Volumetric foliage: model the crown as a set of ellipsoid lobes filled
    with leaf scatterers, not an opaque shell. For a ray, union the chords it
    cuts through the lobes, then draw the first-leaf-hit distance from an
    exponential along that path (Beer-Lambert). A beam whose draw overshoots the
    canopy thickness passes clean through (a leaf gap) and returns None.

    This is what makes a LiDAR tree look like a tree: returns scatter in DEPTH
    through the crown volume, dense in the middle, soft and sparse at the thin
    edges -- rather than all landing on one smooth outer surface.

    extinction (per metre) is the leaf density; higher = fewer gaps, returns
    pulled toward the front face. Returns a callable(o, d, rng) -> range|None."""
    def sample(o, d, rng):
        ivs = []
        for center, axes in lobes:
            iv = ellipsoid_interval(o, d, center, axes)
            if iv is None:
                continue
            t0, t1 = max(iv[0], 1e-3), iv[1]
            if t1 > t0:
                ivs.append((t0, t1))
        if not ivs:
            return None
        ivs.sort()
        merged = [list(ivs[0])]
        for a, b in ivs[1:]:
            if a <= merged[-1][1]:
                merged[-1][1] = max(merged[-1][1], b)
            else:
                merged.append([a, b])
        # First-leaf hit: walk the merged chords front-to-back; the beam survives
        # a lobe only if its exponential draw exceeds that lobe's thickness.
        for a, b in merged:
            x = rng.expovariate(extinction)
            if x <= b - a:
                return a + x
        return None
    return sample


# -----------------------------------------------------------------------------
# Build the depth map
# -----------------------------------------------------------------------------
def build_delaymap(args):
    depth = args.cycles * args.channels
    words = [0] * depth

    elevs = channel_elevations(args.channels)
    ground_z = -args.sensor_height
    center_cycle = args.center_cycle if args.center_cycle is not None else args.cycles // 2

    # Build a list of primitive surfaces, all placed straight ahead (+Y) at
    # --dist and standing on the ground (z = ground_z). A composite object is
    # just several primitives; for each ray we keep the NEAREST hit across all
    # of them, which is exactly how real occlusion works (the closest surface
    # is what the laser sees).
    D = args.dist
    # each entry: (callable(o, d) -> t or None, is_foliage). Foliage surfaces are
    # eligible for --porosity drop-outs (beams that pass through leaf gaps).
    primitives = []
    # Optional volumetric foliage (the tree canopy): a callable(o, d, rng)->range
    # sampled per ray instead of an opaque surface. None for solid objects.
    canopy_sampler = None

    if args.object == "cone":
        apex = (0.0, D, ground_z + args.obj_height)
        half_angle = math.atan2(args.obj_radius, args.obj_height)
        cos2 = math.cos(half_angle) ** 2
        primitives.append((lambda o, d: intersect_cone(
            o, d, apex, (0.0, 0.0, -1.0), cos2, args.obj_height, ground_z), False))

    elif args.object == "sphere":
        center = (0.0, D, ground_z + args.obj_radius)
        primitives.append((lambda o, d: intersect_sphere(o, d, center, args.obj_radius), False))

    elif args.object == "tree":
        # A solid trunk + a VOLUMETRIC canopy. The trunk is an opaque cylinder
        # (the one genuinely solid surface). The crown is NOT modelled as opaque
        # blobs -- that only ever yields a smooth outer shell (a ball). Instead
        # it is a cluster of ellipsoid lobes filled with leaf scatterers, and
        # each beam's single return is drawn from inside that volume by
        # Beer-Lambert extinction (make_canopy_sampler). The returns therefore
        # scatter in depth through the crown, dense in the body and sparse at the
        # soft edges -- the fuzzy cloud a real LiDAR sees looking at a tree.
        # obj_height sets tree height; obj_radius sets crown width.
        lobe_rng = random.Random(args.seed)
        canopy_r = args.obj_radius
        trunk_r  = max(0.12, canopy_r * 0.11)              # slim woody trunk
        trunk_h  = max(0.4, args.obj_height * 0.42)        # ~lower 40% is clear trunk
        crown_bottom = ground_z + trunk_h - canopy_r * 0.25
        crown_top    = ground_z + args.obj_height
        crown_cz     = 0.5 * (crown_bottom + crown_top)
        crown_hz     = max(canopy_r * 0.8, 0.5 * (crown_top - crown_bottom))  # vertical semi-axis
        primitives.append((lambda o, d: intersect_cylinder(
            o, d, (0.0, D, 0.0), trunk_r, ground_z, ground_z + trunk_h, axis=2), False))

        # Irregular crown: one tall main lobe (taller than wide -> tree, not
        # ball) plus a few smaller offset lobes so the outline is lumpy, not a
        # clean ellipse. Each lobe is (center, (ax, ay, az) semi-axes).
        lobes = [((0.0, D, crown_cz), (canopy_r, canopy_r * 0.9, crown_hz))]
        for _ in range(4):
            ox = lobe_rng.uniform(-0.45, 0.45) * canopy_r
            oy = lobe_rng.uniform(-0.35, 0.35) * canopy_r
            oz = lobe_rng.uniform(-0.35, 0.45) * crown_hz
            ax = canopy_r * lobe_rng.uniform(0.45, 0.75)
            az = crown_hz * lobe_rng.uniform(0.40, 0.70)
            lobes.append(((ox, D + oy, crown_cz + oz), (ax, ax * 0.9, az)))
        # Leaf density: --porosity thins it (more gaps, softer edges).
        extinction = max(0.15, 1.7 * (1.0 - args.porosity))
        canopy_sampler = make_canopy_sampler(lobes, extinction)

    elif args.object == "car":
        # Classic two-box side profile: a long body on ground clearance + a
        # shorter, set-back cabin, plus two near-side wheels. Broadside to the
        # sensor (length runs left-right / X, depth is Y).
        length, width = 4.4, 1.8        # body length (X), depth (Y)
        clearance = 0.25                # ground-to-chassis gap (lets wheels show)
        body_h = 0.6                    # body (chassis) height
        cabin_len, cabin_h = 2.1, 0.65  # cabin (greenhouse) size (~1.5 m roof)
        cabin_shift = -0.2              # cabin sits slightly rearward (−X)
        wheel_r = 0.33                  # wheel radius
        gz = ground_z
        body_bot = gz + clearance
        near_y = D - width / 2          # side of the car facing the sensor
        # body box (raised by the ground clearance)
        primitives.append((lambda o, d: intersect_box(
            o, d, (-length / 2, D - width / 2, body_bot),
                  ( length / 2, D + width / 2, body_bot + body_h)), False))
        # cabin box
        primitives.append((lambda o, d: intersect_box(
            o, d, (cabin_shift - cabin_len / 2, D - width / 2 + 0.1, body_bot + body_h),
                  (cabin_shift + cabin_len / 2, D + width / 2 - 0.1, body_bot + body_h + cabin_h)), False))
        # two wheels: cylinders lying on their side (axle along depth, axis=1),
        # sitting on the ground under the front and rear of the body.
        for wx in (-(length / 2 - 0.9), (length / 2 - 0.9)):
            cen = (wx, 0.0, gz + wheel_r)
            primitives.append((lambda o, d, cen=cen: intersect_cylinder(
                o, d, cen, wheel_r, near_y - 0.05, near_y + 0.30, axis=1), False))

    elif args.object == "stopsign":
        # A flat octagonal plate on a thin pole, facing the sensor. The plate is
        # a single solid surface (one clean range per beam), unlike the tree.
        # Plate defaults to US stop-sign size (0.76 m flat-to-flat). By default
        # it is centred on the sensor's horizon (mount height = sensor height),
        # where VLP-16's +/-15deg FOV resolves the octagon best; a realistic
        # ~2.1 m roadside mount (OBJ_HEIGHT=2.5) is fine but needs standoff or it
        # climbs above the top beam. obj_radius / obj_height override plate size
        # and mount height (detected against the shared generic defaults).
        R         = args.obj_radius if abs(args.obj_radius - 0.25) > 1e-9 else 0.381
        center_h  = args.obj_height if abs(args.obj_height - 0.75) > 1e-9 else args.sensor_height
        pole_r    = max(0.03, R * 0.09)
        sign_cz   = ground_z + center_h           # plate centre height above ground
        # Octagonal plate in the plane y = D.
        primitives.append((lambda o, d: intersect_octagon(
            o, d, D, 0.0, sign_cz, R), False))
        # Pole: thin cylinder from the ground up behind the plate centre.
        primitives.append((lambda o, d: intersect_cylinder(
            o, d, (0.0, D, 0.0), pole_r, ground_z, sign_cz, axis=2), False))

    else:
        raise ValueError(f"unknown object: {args.object}")

    def hit(o, d):
        """Nearest hit across all primitives -> (range, is_foliage) or (None, False)."""
        best, best_foliage = None, False
        for fn, foliage in primitives:
            t = fn(o, d)
            if t is not None and (best is None or t < best):
                best, best_foliage = t, foliage
        return best, best_foliage

    por_rng = random.Random(args.seed + 1)  # independent, reproducible
    origin = (0.0, 0.0, 0.0)
    fired = 0
    hit_elevs, hit_cycles, hit_ranges = set(), set(), []
    for cyc in range(args.cycles):
        az = math.radians((cyc - center_cycle) * args.az_per_cycle)
        for ch in range(args.channels):
            el = math.radians(elevs[ch])
            ce = math.cos(el)
            d = (ce * math.sin(az), ce * math.cos(az), math.sin(el))
            rng, is_foliage = hit(origin, d)
            # Volumetric canopy (tree): sample a leaf return from inside the
            # crown volume and keep it if it is nearer than any solid surface
            # (so the trunk / a front lobe correctly occludes what is behind).
            if canopy_sampler is not None:
                ray_rng = random.Random((args.seed * 1_000_003) ^ (cyc * 131 + ch))
                cr = canopy_sampler(origin, d, ray_rng)
                if cr is not None and (rng is None or cr < rng):
                    rng, is_foliage = cr, False  # gaps already handled by extinction
            if rng is None or rng < args.min_range or rng > args.max_range:
                continue
            # Porosity: a fraction of foliage returns pass through leaf gaps.
            if is_foliage and args.porosity > 0.0 and por_rng.random() < args.porosity:
                continue
            ticks = range_to_ticks(rng, args.tick_ns, args.sync_latency_ticks)
            if ticks is None:
                continue
            words[cyc * args.channels + ch] = word(True, ticks)
            fired += 1
            hit_elevs.add(elevs[ch]); hit_cycles.add(cyc); hit_ranges.append(rng)

    return words, depth, fired, hit_elevs, hit_cycles, hit_ranges


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--object", choices=["cone", "sphere", "tree", "car", "stopsign"],
                   default="cone", help="3D object to ray-trace (default: cone)")
    p.add_argument("--dist", type=float, default=6.0,
                   help="forward distance from LiDAR to the object, m (default: 6.0)")
    p.add_argument("--obj-height", type=float, default=0.75,
                   help="object height, m (cone/tree; default: 0.75). Car uses "
                        "fixed real-world dimensions.")
    p.add_argument("--obj-radius", type=float, default=0.25,
                   help="base/sphere/canopy radius, m (cone/sphere/tree; default: 0.25)")
    p.add_argument("--porosity", type=float, default=0.0,
                   help="fraction of FOLIAGE returns to drop, 0..1, mimicking "
                        "beams passing through leaf gaps (tree only; default: 0.0)")
    p.add_argument("--seed", type=int, default=1,
                   help="random seed for the irregular canopy and porosity "
                        "(reproducible; default: 1)")
    p.add_argument("--sensor-height", type=float, default=1.0,
                   help="LiDAR height above the ground plane, m (default: 1.0)")
    p.add_argument("--az-per-cycle", type=float, default=0.1996,
                   help="azimuth advance per firing cycle, deg "
                        "(default: 0.1996 = VLP-16 @600rpm, this TB cadence)")
    p.add_argument("--center-cycle", type=int, default=None,
                   help="cycle aimed straight at the object (default: middle)")
    p.add_argument("--cycles", type=int, default=50,
                   help="firing cycles = azimuth steps (default: 50)")
    p.add_argument("--channels", type=int, default=16,
                   help="vertical channels per cycle (default: 16)")
    p.add_argument("--tick-ns", type=float, default=4.0,
                   help="core clock tick period, ns (default: 4.0 = 250 MHz)")
    p.add_argument("--sync-latency-ticks", type=int, default=2,
                   help="DUT sync+FSM overhead to subtract, ~2 ticks (default: 2)")
    p.add_argument("--min-range", type=float, default=0.5,
                   help="sensor min range / dead-zone, m (default: 0.5)")
    p.add_argument("--max-range", type=float, default=100.0,
                   help="sensor max range, m (default: 100.0)")
    p.add_argument("--out", type=Path, default=Path("shape_lut.mem"),
                   help="output .mem path (default: shape_lut.mem)")
    p.add_argument("--depth-header", type=Path, default=None,
                   help="also write a SystemVerilog header defining LUT_FRAME_DEPTH")
    args = p.parse_args()

    words, depth, fired, els, cycs, rngs = build_delaymap(args)

    lines = [f"{w:03x}" for w in words]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(lines) + "\n", encoding="utf-8")

    if args.depth_header:
        args.depth_header.write_text(f"`define LUT_FRAME_DEPTH {depth}\n",
                                     encoding="utf-8")

    print(f"[obj2map] object={args.object} dist={args.dist} m "
          f"H={args.obj_height} R={args.obj_radius} sensor_h={args.sensor_height}")
    print(f"[obj2map] depth={depth} ({args.cycles} cyc x {args.channels} ch), "
          f"fired slots={fired}, empty={depth - fired}")
    if fired:
        print(f"[obj2map] elevations hit: {sorted(els)}")
        print(f"[obj2map] azimuth cycles hit: {min(cycs)}..{max(cycs)} "
              f"({len(cycs)} of {args.cycles})")
        print(f"[obj2map] range span: {min(rngs):.2f} .. {max(rngs):.2f} m")
    else:
        print("[obj2map] WARNING: no rays hit the object - check --dist / "
              "--sensor-height / sizes")
    print(f"[obj2map] wrote {args.out}")


if __name__ == "__main__":
    main()
