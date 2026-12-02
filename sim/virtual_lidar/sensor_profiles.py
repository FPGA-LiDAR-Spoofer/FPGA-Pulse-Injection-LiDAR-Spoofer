"""
sensor_profiles.py

Physical timing and geometry specifications for spinning dToF LiDARs.
Add future sensors by defining a SensorProfile and adding it to SENSOR_PROFILES.
"""

from dataclasses import dataclass
from typing import Dict, Tuple


@dataclass(frozen=True)
class SensorProfile:
    """Physical specification of a spinning dToF LiDAR."""

    name: str
    num_channels: int
    rpm: float                               # Rotation speed (revolutions per minute)
    rx_window_ns: float                      # Echo listening window after each laser shot (ns)
    min_range_m: float                       # Minimum Operational Threshold (MOT) dead-zone (m)
    max_range_m: float                       # Maximum valid range (m)
    elevation_angles_deg: Tuple[float, ...]  # Vertical angle indexed by firing channel_id

    @property
    def deg_per_ns(self) -> float:
        """Horizontal turret rotation speed in degrees per nanosecond."""
        return (self.rpm / 60.0) * 360.0 * 1e-9


# Velodyne VLP-16 (Puck) at 600 RPM (10 Hz)
# Interleaved vertical firing order from VLP-16 User Manual:
#   Even channels (0, 2, ..., 14): -15 deg up to -1 deg
#   Odd  channels (1, 3, ..., 15):  +1 deg up to +15 deg
VLP16_PROFILE = SensorProfile(
    name="VLP-16",
    num_channels=16,
    rpm=600.0,
    rx_window_ns=667.0,
    min_range_m=0.5,
    max_range_m=100.0,
    elevation_angles_deg=(
        -15.0,  1.0, -13.0,  3.0,
        -11.0,  5.0,  -9.0,  7.0,
         -7.0,  9.0,  -5.0, 11.0,
         -3.0, 13.0,  -1.0, 15.0,
    ),
)

SENSOR_PROFILES: Dict[str, SensorProfile] = {
    "vlp16": VLP16_PROFILE,
}