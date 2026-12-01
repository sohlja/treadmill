"""Parser for the Bluetooth Fitness Machine Service (FTMS) Treadmill Data characteristic (0x2ACD).

Each packet starts with a 16-bit flags field saying which values follow. A
treadmill may split one update over several packets, so the parser returns
only the fields present and the caller merges them.

Reference: Bluetooth SIG, Fitness Machine Service 1.0, section 4.9.
"""

from __future__ import annotations

FTMS_SERVICE = "00001826-0000-1000-8000-00805f9b34fb"
TREADMILL_DATA = "00002acd-0000-1000-8000-00805f9b34fb"

# (flag bit, [(field name, byte size, signed, scale)]) in packet order.
# Bit 0 is "More Data": instantaneous speed is present when it is 0.
_FIELDS = [
    (1, [("avg_speed_kmh", 2, False, 0.01)]),
    (2, [("distance_m", 3, False, 1)]),
    (3, [("incline_pct", 2, True, 0.1), ("ramp_angle_deg", 2, True, 0.1)]),
    (4, [("elevation_gain_m", 2, False, 0.1), ("elevation_loss_m", 2, False, 0.1)]),
    (5, [("inst_pace_km_min", 1, False, 0.1)]),
    (6, [("avg_pace_km_min", 1, False, 0.1)]),
    (7, [("energy_kcal", 2, False, 1), ("energy_kcal_h", 2, False, 1), ("energy_kcal_min", 1, False, 1)]),
    (8, [("heart_rate_bpm", 1, False, 1)]),
    (9, [("met", 1, False, 0.1)]),
    (10, [("elapsed_s", 2, False, 1)]),
    (11, [("remaining_s", 2, False, 1)]),
    (12, [("belt_force_n", 2, True, 1), ("power_w", 2, True, 1)]),
]


def parse_treadmill_data(data: bytes) -> dict[str, float]:
    """Return the fields present in one packet. A truncated packet returns what was complete."""
    if len(data) < 2:
        return {}
    flags = int.from_bytes(data[0:2], "little")
    out: dict[str, float] = {}
    pos = 2

    def take(size: int, signed: bool) -> int | None:
        nonlocal pos
        if pos + size > len(data):
            return None
        value = int.from_bytes(data[pos:pos + size], "little", signed=signed)
        pos += size
        return value

    if not flags & 0x01:
        raw = take(2, False)
        if raw is None:
            return out
        out["speed_kmh"] = round(raw * 0.01, 2)

    for bit, fields in _FIELDS:
        if not flags & (1 << bit):
            continue
        for name, size, signed, scale in fields:
            raw = take(size, signed)
            if raw is None:
                return out
            out[name] = round(raw * scale, 2) if scale != 1 else raw
    return out
