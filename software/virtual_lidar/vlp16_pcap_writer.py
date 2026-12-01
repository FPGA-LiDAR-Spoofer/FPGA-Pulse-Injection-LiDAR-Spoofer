"""
vlp16_pcap_writer.py

Packs reconstructed VLP-16 firing cycles into standard 1,206-byte Velodyne UDP
packets saved as a .pcap file (or streamed live to UDP port 2368) for VeloView.

Zero external dependencies (Python 3.8+ standard library only).
"""

import socket
import struct
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterable, List, Tuple

VLP16_UDP_PORT = 2368
VLP16_RETURN_STRONGEST = 0x37
VLP16_PRODUCT_ID = 0x22
VLP16_DIST_STEP_M = 0.002  # 2 mm per raw distance count


@dataclass
class FiringCycle:
    """One 16-channel VLP-16 firing sequence (55.296 us) at a given azimuth."""
    timestamp_us: int
    azimuth_deg: float
    # Maps channel_id (0..15) -> (range_m, intensity 0..255). Missing = (0.0, 0).
    returns: Dict[int, Tuple[float, int]]


def _ipv4_checksum(header_bytes: bytes) -> int:
    """Compute standard 16-bit one's-complement IPv4 header checksum."""
    words = struct.unpack("!10H", header_bytes)
    total = sum(words)
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return (~total) & 0xFFFF


def _build_vlp16_payload(cycles_24: List[FiringCycle]) -> bytes:
    """Build one 1,206-byte Velodyne VLP-16 UDP data payload (12 blocks x 2 cycles)."""
    payload = bytearray()

    padded = list(cycles_24)
    while len(padded) < 24:
        last = padded[-1]
        padded.append(
            FiringCycle(last.timestamp_us + 55, (last.azimuth_deg + 0.2) % 360.0, {})
        )

    for block_idx in range(12):
        seq_a = padded[block_idx * 2]
        seq_b = padded[block_idx * 2 + 1]

        az_raw = int(round((seq_a.azimuth_deg % 360.0) * 100.0)) % 36000
        payload.extend(b"\xff\xee")
        payload.extend(struct.pack("<H", az_raw))

        for seq in (seq_a, seq_b):
            for ch in range(16):
                range_m, intensity = seq.returns.get(ch, (0.0, 0))
                dist_raw = min(65535, max(0, int(round(range_m / VLP16_DIST_STEP_M))))
                inten_raw = min(255, max(0, int(intensity)))
                payload.extend(struct.pack("<HB", dist_raw, inten_raw))

    pkt_ts_us = padded[0].timestamp_us & 0xFFFFFFFF
    payload.extend(struct.pack("<IBB", pkt_ts_us, VLP16_RETURN_STRONGEST, VLP16_PRODUCT_ID))
    assert len(payload) == 1206
    return bytes(payload)


def _wrap_eth_ip_udp(payload: bytes) -> bytes:
    """Wrap a 1,206-byte VLP-16 payload in Ethernet + IPv4 + UDP headers (1,248 bytes)."""
    eth_hdr = b"\xff\xff\xff\xff\xff\xff" + b"\x60\x76\x88\x00\x00\x01" + b"\x08\x00"

    ip_total_len = 20 + 8 + len(payload)
    ip_no_csum = struct.pack(
        "!BBHHHBBH4s4s",
        0x45, 0, ip_total_len, 0, 0x4000, 64, 17, 0,
        bytes([192, 168, 1, 201]),
        bytes([255, 255, 255, 255]),
    )
    csum = _ipv4_checksum(ip_no_csum)
    ip_hdr = ip_no_csum[:10] + struct.pack("!H", csum) + ip_no_csum[12:]

    udp_hdr = struct.pack("!HHHH", VLP16_UDP_PORT, VLP16_UDP_PORT, 8 + len(payload), 0)
    return eth_hdr + ip_hdr + udp_hdr + payload


def save_vlp16_pcap(cycles: Iterable[FiringCycle], pcap_path: Path) -> int:
    """Write FiringCycles to a VeloView-compatible .pcap file. Returns packet count."""
    cycle_list = list(cycles)
    pcap_path.parent.mkdir(parents=True, exist_ok=True)
    packet_count = 0

    with pcap_path.open("wb") as handle:
        # 24-byte Global PCAP Header (little-endian, linktype 1 = Ethernet)
        handle.write(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))

        for i in range(0, len(cycle_list), 24):
            chunk = cycle_list[i : i + 24]
            payload = _build_vlp16_payload(chunk)
            frame = _wrap_eth_ip_udp(payload)

            ts_us = chunk[0].timestamp_us
            ts_sec = ts_us // 1_000_000
            ts_rem = ts_us % 1_000_000

            handle.write(struct.pack("<IIII", ts_sec, ts_rem, len(frame), len(frame)))
            handle.write(frame)
            packet_count += 1

    return packet_count


def stream_vlp16_udp(cycles: Iterable[FiringCycle], host: str = "127.0.0.1") -> None:
    """Stream FiringCycles live to VeloView listening on UDP port 2368."""
    cycle_list = list(cycles)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        for i in range(0, len(cycle_list), 24):
            payload = _build_vlp16_payload(cycle_list[i : i + 24])
            sock.sendto(payload, (host, VLP16_UDP_PORT))
            time.sleep(0.001327)