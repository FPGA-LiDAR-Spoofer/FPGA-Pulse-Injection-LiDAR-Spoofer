"""
virtual_receiver.py

Converts a Vivado UVM pulse trace CSV (LIDAR_TX + SPOOF_OUT) into:
  1. points.pcd      (ASCII PCD v0.7 for CloudCompare / Open3D / ROS)
  2. points.csv      (Human-readable table for pointcloud_viewer.py)
  3. vlp16_scan.pcap (Native Velodyne VLP-16 packet capture for VeloView)

Zero external dependencies (Python 3.8+ standard library only).

Example:
    python sim/virtual_lidar/virtual_receiver.py \
        --input sim/behav/uvm/uvm_pulse_trace.csv \
        --out-dir sim/behav/uvm/pointcloud \
        --sensor vlp16 \
        --bg-wall-m 30.0
"""

import argparse
import bisect
import csv
import math
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple

from sensor_profiles import SENSOR_PROFILES, SensorProfile
from vlp16_pcap_writer import FiringCycle, save_vlp16_pcap, stream_vlp16_udp

# Physical constants
SPEED_OF_LIGHT_VACUUM_M_PER_NS = 0.299792458
AIR_REFRACTIVE_INDEX = 1.0003
SPEED_OF_LIGHT_AIR_M_PER_NS = SPEED_OF_LIGHT_VACUUM_M_PER_NS / AIR_REFRACTIVE_INDEX

# Default return intensities (0..255) for strongest-return arbitration
DEFAULT_BG_INTENSITY = 60
DEFAULT_SPOOF_INTENSITY = 255


# -----------------------------------------------------------------------------
# Data Structures
# -----------------------------------------------------------------------------
@dataclass(frozen=True)
class LidarShot:
    """One laser emission fired by the virtual LiDAR transmitter."""
    time_ns: float
    channel_id: int
    cycle_id: int


@dataclass(frozen=True)
class SpoofPulse:
    """One optical reply emitted by the FPGA DUT."""
    tx_time_ns: float
    rx_time_ns: float
    width_ns: float
    overlap: bool


@dataclass(frozen=True)
class Point3D:
    """One 3D point recorded by the virtual LiDAR."""
    x: float
    y: float
    z: float
    range_m: float
    azimuth_deg: float
    elevation_deg: float
    channel_id: int
    cycle_id: int
    frame_id: int
    intensity: int
    source: str       # "SPOOF" or "REAL"
    tof_ns: float


@dataclass
class ReceiverStats:
    """Summary counters explaining what happened to every shot and pulse."""
    total_lidar_shots: int = 0
    total_spoof_pulses: int = 0
    points_spoof_recorded: int = 0
    points_real_recorded: int = 0
    real_points_overwritten: int = 0
    rejected_mot_deadzone: int = 0
    rejected_out_of_range: int = 0
    rejected_missed_window: int = 0
    ignored_extra_in_window: int = 0


# -----------------------------------------------------------------------------
# Step 1: Load UVM CSV Trace
# -----------------------------------------------------------------------------
def load_uvm_trace(
    csv_path: Path,
    spoofer_dist_m: float = 0.0,
) -> Tuple[List[LidarShot], List[SpoofPulse]]:
    """Read uvm_pulse_trace.csv and add optional round-trip optical flight time."""
    round_trip_optical_ns = (2.0 * spoofer_dist_m) / SPEED_OF_LIGHT_AIR_M_PER_NS

    shots: List[LidarShot] = []
    pulses: List[SpoofPulse] = []

    with csv_path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            event = row["event"].strip()
            time_ns = float(row["time_ns"])

            if event == "LIDAR_TX":
                shots.append(
                    LidarShot(
                        time_ns=time_ns,
                        channel_id=int(row["channel_id"]),
                        cycle_id=int(row["cycle_id"]),
                    )
                )
            elif event == "SPOOF_OUT":
                pulses.append(
                    SpoofPulse(
                        tx_time_ns=time_ns,
                        rx_time_ns=time_ns + round_trip_optical_ns,
                        width_ns=float(row["width_ns"]),
                        overlap=(int(row["overlap"]) != 0),
                    )
                )

    shots.sort(key=lambda s: s.time_ns)
    pulses.sort(key=lambda p: p.rx_time_ns)
    return shots, pulses


# -----------------------------------------------------------------------------
# Step 2: Spherical-to-Cartesian Geometry (Velodyne Convention)
# -----------------------------------------------------------------------------
def spherical_to_cartesian(
    range_m: float,
    azimuth_deg: float,
    elevation_deg: float,
) -> Tuple[float, float, float]:
    """
    Convert spherical LiDAR coordinates into (X, Y, Z) meters.
      +Y = Forward (azimuth = 0 deg)
      +X = Right   (azimuth = 90 deg, clockwise viewed from above)
      +Z = Up      (positive elevation)
    """
    alpha = math.radians(azimuth_deg)
    omega = math.radians(elevation_deg)

    xy_proj = range_m * math.cos(omega)
    x = xy_proj * math.sin(alpha)
    y = xy_proj * math.cos(alpha)
    z = range_m * math.sin(omega)
    return x, y, z


# -----------------------------------------------------------------------------
# Step 3: Virtual Receiver Gate, Strongest-Return Arbitration & Reconstruction
# -----------------------------------------------------------------------------
def reconstruct_scan(
    shots: List[LidarShot],
    pulses: List[SpoofPulse],
    sensor: SensorProfile,
    start_azimuth_deg: float = 0.0,
    bg_wall_m: float = 0.0,
) -> Tuple[List[Point3D], List[FiringCycle], ReceiverStats]:
    """
    Simulate the victim LiDAR's timing gates and strongest-return arbitration.

    For each laser shot fired at t_fire:
      1. Optional synthetic background wall at bg_wall_m (intensity 60).
      2. Check for any spoof pulse arriving in [t_fire, t_fire + rx_window_ns] (intensity 255).
      3. Strongest-return arbitration selects the highest-intensity candidate.
      4. Apply MOT (< min_range_m) and max_range_m gates (MOT erases overwritten real points).
      5. Record valid points for both 3D export and VeloView FiringCycle packing.
    """
    stats = ReceiverStats(
        total_lidar_shots=len(shots),
        total_spoof_pulses=len(pulses),
    )
    points: List[Point3D] = []
    cycles_by_key: Dict[int, FiringCycle] = {}

    if not shots:
        stats.rejected_missed_window = len(pulses)
        return points, [], stats

    t0_ns = shots[0].time_ns
    rx_times = [p.rx_time_ns for p in pulses]
    matched_pulse_indices = set()

    for shot in shots:
        if not (0 <= shot.channel_id < sensor.num_channels):
            continue

        elapsed_ns = shot.time_ns - t0_ns
        total_deg = start_azimuth_deg + elapsed_ns * sensor.deg_per_ns
        frame_id = int(total_deg // 360.0)
        azimuth_deg = total_deg % 360.0
        elevation_deg = sensor.elevation_angles_deg[shot.channel_id]

        # Ensure a FiringCycle container exists for VeloView PCAP output
        if shot.cycle_id not in cycles_by_key:
            cycles_by_key[shot.cycle_id] = FiringCycle(
                timestamp_us=int(round(shot.time_ns / 1000.0)),
                azimuth_deg=azimuth_deg,
                returns={},
            )

        # Build candidate returns inside this shot's listening window
        # Each candidate: (range_m, intensity, source, tof_ns)
        candidates: List[Tuple[float, int, str, float]] = []

        if bg_wall_m > 0.0:
            bg_tof_ns = (2.0 * bg_wall_m) / SPEED_OF_LIGHT_AIR_M_PER_NS
            candidates.append((bg_wall_m, DEFAULT_BG_INTENSITY, "REAL", bg_tof_ns))

        # Binary search for spoof pulses arriving in [t_fire, t_fire + rx_window_ns]
        window_start = shot.time_ns
        window_end = shot.time_ns + sensor.rx_window_ns
        idx = bisect.bisect_left(rx_times, window_start)

        in_window_indices: List[int] = []
        while idx < len(pulses) and rx_times[idx] <= window_end:
            in_window_indices.append(idx)
            idx += 1

        if in_window_indices:
            matched_pulse_indices.update(in_window_indices)
            if len(in_window_indices) > 1:
                stats.ignored_extra_in_window += len(in_window_indices) - 1

            spoof_pulse = pulses[in_window_indices[0]]
            spoof_tof_ns = spoof_pulse.rx_time_ns - shot.time_ns
            spoof_range_m = (SPEED_OF_LIGHT_AIR_M_PER_NS * spoof_tof_ns) / 2.0
            candidates.append((spoof_range_m, DEFAULT_SPOOF_INTENSITY, "SPOOF", spoof_tof_ns))

        if not candidates:
            continue

        # Strongest-return arbitration: highest intensity wins the ray
        had_real = any(c[2] == "REAL" for c in candidates)
        win_range, win_intensity, win_source, win_tof = max(candidates, key=lambda c: c[1])

        if had_real and win_source == "SPOOF":
            stats.real_points_overwritten += 1

        # Apply LiDAR hardware range limits (MOT dead-zone discards the winning pulse!)
        if win_range < sensor.min_range_m:
            stats.rejected_mot_deadzone += 1
            continue
        if win_range > sensor.max_range_m:
            stats.rejected_out_of_range += 1
            continue

        # Store valid return in both the 3D point list and the VLP-16 packet cycle
        cycles_by_key[shot.cycle_id].returns[shot.channel_id] = (win_range, win_intensity)

        x, y, z = spherical_to_cartesian(win_range, azimuth_deg, elevation_deg)
        points.append(
            Point3D(
                x=x,
                y=y,
                z=z,
                range_m=win_range,
                azimuth_deg=azimuth_deg,
                elevation_deg=elevation_deg,
                channel_id=shot.channel_id,
                cycle_id=shot.cycle_id,
                frame_id=frame_id,
                intensity=win_intensity,
                source=win_source,
                tof_ns=win_tof,
            )
        )

        if win_source == "SPOOF":
            stats.points_spoof_recorded += 1
        else:
            stats.points_real_recorded += 1

    stats.rejected_missed_window = len(pulses) - len(matched_pulse_indices)
    ordered_cycles = [cycles_by_key[k] for k in sorted(cycles_by_key.keys())]
    return points, ordered_cycles, stats


# -----------------------------------------------------------------------------
# Step 4: Export Point Cloud Files (.pcd, .csv)
# -----------------------------------------------------------------------------
def save_pcd_ascii(points: List[Point3D], pcd_path: Path) -> None:
    """Save points in standard ASCII PCD v0.7 format (CloudCompare / Open3D / PCL)."""
    header = "\n".join([
        "# .PCD v0.7 - Point Cloud Data file format",
        "VERSION 0.7",
        "FIELDS x y z intensity channel",
        "SIZE 4 4 4 4 4",
        "TYPE F F F F I",
        "COUNT 1 1 1 1 1",
        f"WIDTH {len(points)}",
        "HEIGHT 1",
        "VIEWPOINT 0 0 0 1 0 0 0",
        f"POINTS {len(points)}",
        "DATA ascii",
    ])
    with pcd_path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(header + "\n")
        for pt in points:
            handle.write(
                f"{pt.x:.4f} {pt.y:.4f} {pt.z:.4f} {pt.intensity:.1f} {pt.channel_id}\n"
            )


def save_points_csv(points: List[Point3D], csv_path: Path) -> None:
    """Save full point metadata as a human-readable CSV table."""
    fieldnames = [
        "x", "y", "z", "range_m", "azimuth_deg", "elevation_deg",
        "channel_id", "cycle_id", "frame_id", "intensity", "source", "tof_ns",
    ]
    with csv_path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        for pt in points:
            writer.writerow({
                "x": f"{pt.x:.4f}",
                "y": f"{pt.y:.4f}",
                "z": f"{pt.z:.4f}",
                "range_m": f"{pt.range_m:.4f}",
                "azimuth_deg": f"{pt.azimuth_deg:.4f}",
                "elevation_deg": f"{pt.elevation_deg:.2f}",
                "channel_id": pt.channel_id,
                "cycle_id": pt.cycle_id,
                "frame_id": pt.frame_id,
                "intensity": pt.intensity,
                "source": pt.source,
                "tof_ns": f"{pt.tof_ns:.3f}",
            })


def print_summary(
    sensor: SensorProfile,
    points: List[Point3D],
    stats: ReceiverStats,
    pcap_packets: int,
    uvm_test: str = "",
    num_cycles: int = 0,
) -> None:
    """Print an easy-to-read summary report to the terminal."""
    spoof_pts = [p for p in points if p.source == "SPOOF"]

    print(f"\n========== VIRTUAL LIDAR RECEIVER SUMMARY ({sensor.name}) ==========")
    print(f"  UVM Test                  : {uvm_test or 'unknown'}")
    print(f"  Firing Cycles Run         : {num_cycles}")
    print(f"  LiDAR Shots Fired         : {stats.total_lidar_shots}")
    print(f"  DUT Spoof Pulses Emitted  : {stats.total_spoof_pulses}")
    print(f"  Spoof Points Recorded     : {stats.points_spoof_recorded}")
    print(f"  Real Background Points    : {stats.points_real_recorded}")
    print(f"  Real Points Overwritten   : {stats.real_points_overwritten}")
    print(f"  Rejected (Missed Window)  : {stats.rejected_missed_window}")
    print(f"  Rejected (MOT < {sensor.min_range_m:.1f} m)   : {stats.rejected_mot_deadzone}")
    print(f"  Rejected (> {sensor.max_range_m:.0f} m)       : {stats.rejected_out_of_range}")
    print(f"  Ignored (Extra in Window) : {stats.ignored_extra_in_window}")
    print(f"  VLP-16 PCAP Packets Built : {pcap_packets}")

    if spoof_pts:
        ranges = [p.range_m for p in spoof_pts]
        mean_r = sum(ranges) / len(ranges)
        print(f"  Spoof Range Min/Mean/Max  : {min(ranges):.2f} / {mean_r:.2f} / {max(ranges):.2f} m")
        print(f"  Azimuth Span              : {points[0].azimuth_deg:.2f} deg -> {points[-1].azimuth_deg:.2f} deg")
    else:
        print("  WARNING: Zero SPOOF points recorded! Check DELAY_TICKS vs. slot timing.")
    print("===================================================================\n")


# -----------------------------------------------------------------------------
# Command-Line Entry Point
# -----------------------------------------------------------------------------
def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Convert a Vivado UVM pulse trace CSV into .pcd, .csv, and VeloView .pcap."
    )
    parser.add_argument("--input", "-i", type=Path, required=True, help="Path to uvm_pulse_trace.csv")
    parser.add_argument("--out-dir", "-o", type=Path, default=Path("pointcloud_out"), help="Output directory")
    parser.add_argument("--sensor", "-s", choices=sorted(SENSOR_PROFILES.keys()), default="vlp16")
    parser.add_argument("--uvm-test", type=str, default="",
                        help="UVM test name, printed in the summary (informational)")
    parser.add_argument("--spoofer-dist", type=float, default=0.0, help="LiDAR-to-spoofer distance in meters")
    parser.add_argument("--start-azimuth", type=float, default=0.0, help="Initial turret azimuth in degrees")
    parser.add_argument(
        "--bg-wall-m",
        type=float,
        default=0.0,
        help="Optional synthetic background wall range in meters (0 = empty sky)",
    )
    parser.add_argument(
        "--stream-udp",
        action="store_true",
        help="Also stream VLP-16 UDP packets live to 127.0.0.1:2368 for VeloView",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    sensor = SENSOR_PROFILES[args.sensor]

    if not args.input.exists():
        raise FileNotFoundError(f"Input trace not found: {args.input}")

    shots, pulses = load_uvm_trace(args.input, spoofer_dist_m=args.spoofer_dist)
    points, cycles, stats = reconstruct_scan(
        shots=shots,
        pulses=pulses,
        sensor=sensor,
        start_azimuth_deg=args.start_azimuth,
        bg_wall_m=args.bg_wall_m,
    )

    args.out_dir.mkdir(parents=True, exist_ok=True)
    pcd_path = args.out_dir / "points.pcd"
    csv_path = args.out_dir / "points.csv"
    pcap_path = args.out_dir / "vlp16_scan.pcap"

    save_pcd_ascii(points, pcd_path)
    save_points_csv(points, csv_path)
    pcap_packets = save_vlp16_pcap(cycles, pcap_path) if args.sensor == "vlp16" else 0

    num_cycles = len({s.cycle_id for s in shots})
    print_summary(sensor, points, stats, pcap_packets,
                  uvm_test=args.uvm_test, num_cycles=num_cycles)
    print(f"Wrote PCD  : {pcd_path}")
    print(f"Wrote CSV  : {csv_path}")
    if pcap_packets > 0:
        print(f"Wrote PCAP : {pcap_path}  (open in VeloView -> File -> Open -> Capture File)")

    if args.stream_udp and cycles:
        print("Streaming live VLP-16 UDP packets to 127.0.0.1:2368 ...")
        stream_vlp16_udp(cycles)


if __name__ == "__main__":
    main()