"""
pointcloud_viewer.py

Interactive 3-panel Matplotlib viewer for points.csv produced by virtual_receiver.py.
Plots REAL background returns in gray and SPOOF points colored by channel ID.
"""

import argparse
import csv
import sys
from pathlib import Path
from typing import List


def load_points(csv_path: Path):
    real_pts = {"x": [], "y": [], "z": [], "r": [], "ch": []}
    spoof_pts = {"x": [], "y": [], "z": [], "r": [], "ch": []}

    with csv_path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            bucket = spoof_pts if row.get("source", "SPOOF") == "SPOOF" else real_pts
            bucket["x"].append(float(row["x"]))
            bucket["y"].append(float(row["y"]))
            bucket["z"].append(float(row["z"]))
            bucket["r"].append(float(row["range_m"]))
            bucket["ch"].append(int(row["channel_id"]))

    return real_pts, spoof_pts


def main() -> None:
    parser = argparse.ArgumentParser(description="Visualize reconstructed 3D LiDAR point cloud.")
    parser.add_argument("--input", "-i", type=Path, required=True, help="Path to points.csv")
    parser.add_argument("--save-png", type=Path, default=None, help="Optional PNG output path")
    parser.add_argument("--no-show", action="store_true", help="Skip interactive window")
    args = parser.parse_args()

    try:
        import matplotlib.pyplot as plt
    except ImportError:
        print("Error: matplotlib is not installed. Run 'pip install matplotlib' when online.")
        print(f"Point cloud files (.pcd, .csv, .pcap) are still saved cleanly alongside {args.input}")
        sys.exit(1)

    if not args.input.exists():
        raise FileNotFoundError(f"Point cloud CSV not found: {args.input}")

    real_pts, spoof_pts = load_points(args.input)
    total_pts = len(real_pts["x"]) + len(spoof_pts["x"])
    if total_pts == 0:
        print("Point cloud is empty (0 points) — nothing to plot.")
        sys.exit(0)

    fig = plt.figure(figsize=(15, 5))
    fig.suptitle(
        f"Virtual LiDAR Point Cloud ({len(spoof_pts['x'])} spoof, {len(real_pts['x'])} real)",
        fontsize=13,
    )

    # Panel 1: Interactive 3D View
    ax3d = fig.add_subplot(1, 3, 1, projection="3d")
    if real_pts["x"]:
        ax3d.scatter(
            real_pts["x"], real_pts["y"], real_pts["z"],
            c="lightgray", s=10, alpha=0.5, label="Real Background",
        )
    if spoof_pts["x"]:
        sc = ax3d.scatter(
            spoof_pts["x"], spoof_pts["y"], spoof_pts["z"],
            c=spoof_pts["ch"], cmap="turbo", s=18, depthshade=False, label="Spoofed Points",
        )
        fig.colorbar(sc, ax=ax3d, shrink=0.6, pad=0.1, label="Channel ID")
    ax3d.scatter([0], [0], [0], c="red", marker="*", s=120, label="LiDAR Origin")
    ax3d.set_title("3D View")
    ax3d.set_xlabel("X [m] (Right)")
    ax3d.set_ylabel("Y [m] (Forward)")
    ax3d.set_zlabel("Z [m] (Up)")
    ax3d.legend(loc="upper right", fontsize=8)

    # Panel 2: Top-Down Bird's-Eye View (BEV)
    ax_bev = fig.add_subplot(1, 3, 2)
    if real_pts["x"]:
        ax_bev.scatter(real_pts["x"], real_pts["y"], c="lightgray", s=10, alpha=0.5, label="Real")
    if spoof_pts["x"]:
        ax_bev.scatter(spoof_pts["x"], spoof_pts["y"], c=spoof_pts["r"], cmap="viridis", s=18, label="Spoof")
    ax_bev.scatter([0], [0], c="red", marker="*", s=120, label="LiDAR")
    ax_bev.set_title("Top-Down Bird's-Eye View (X-Y)")
    ax_bev.set_xlabel("X [m] (Right)")
    ax_bev.set_ylabel("Y [m] (Forward)")
    ax_bev.grid(True, linestyle="--", alpha=0.4)
    ax_bev.axis("equal")
    ax_bev.legend(loc="upper right", fontsize=8)

    # Panel 3: Side Elevation Profile (Range vs. Z)
    ax_side = fig.add_subplot(1, 3, 3)
    if real_pts["x"]:
        ax_side.scatter(real_pts["r"], real_pts["z"], c="lightgray", s=10, alpha=0.5, label="Real")
    if spoof_pts["x"]:
        ax_side.scatter(spoof_pts["r"], spoof_pts["z"], c=spoof_pts["ch"], cmap="turbo", s=18, label="Spoof")
    ax_side.scatter([0], [0], c="red", marker="*", s=120, label="LiDAR")
    ax_side.set_title("Side Elevation Profile (Range vs. Z)")
    ax_side.set_xlabel("Radial Range [m]")
    ax_side.set_ylabel("Z [m] (Height)")
    ax_side.grid(True, linestyle="--", alpha=0.4)
    ax_side.legend(loc="upper right", fontsize=8)

    plt.tight_layout()

    if args.save_png:
        args.save_png.parent.mkdir(parents=True, exist_ok=True)
        plt.savefig(args.save_png, dpi=150)
        print(f"Saved plot image to: {args.save_png}")

    if not args.no_show:
        plt.show()


if __name__ == "__main__":
    main()