"""Tunturi T90 vendor protocol (FitShow-style) on the ffe0 service.

Decoded from a Bluetooth HCI snoop log of the official app. The app writes
commands to ffe1 and the treadmill answers on ffe4. The treadmill sends
nothing unless asked, so the app polls a status query about every 0.3 s.

Frame: 02 <payload…> <XOR of payload> 03

Status reply (payload starts with 0x51):
    51 00                       idle
    51 02 NN                    starting, NN = countdown seconds
    51 03 <13 bytes>            running, see parse_status()
    51 <other>                  stopping/paused – meaning not yet confirmed
"""

from __future__ import annotations

WRITE_CHAR = "0000ffe1-0000-1000-8000-00805f9b34fb"
NOTIFY_CHAR = "0000ffe4-0000-1000-8000-00805f9b34fb"

STATES = {0x00: "idle", 0x02: "starting", 0x03: "running"}


def _xor(payload: bytes) -> int:
    x = 0
    for b in payload:
        x ^= b
    return x


def frame(payload: bytes) -> bytes:
    return b"\x02" + payload + bytes([_xor(payload)]) + b"\x03"


# Ask for status. Harmless; the official app sends it every ~0.3 s.
STATUS_QUERY = frame(b"\x51")  # 02 51 51 03

# Workout hand-shake, copied byte for byte from the official app's log.
# The app never starts the belt: it registers, the user presses START on the
# console, and only then does the treadmill answer the 52 01 request and start
# its countdown. Workouts started without this registration are reported as
# "idle". Byte meanings are not confirmed: "aa 13" looks like a user ID.
REGISTER = [
    (bytes.fromhex("50 05"), 2),               # device info
    (bytes.fromhex("52 01 aa 13 00 00"), 14),  # register; answered when START is pressed
]
# Sent by the app right after the countdown begins. Probably speed table and
# user profile (90, 25, 75, 175: perhaps age/weight/height for calories).
AFTER_START = [
    bytes.fromhex("52 02 00"),
    bytes.fromhex("53 00 aa 13 5a 19 4b af"),
]


def unframe(data: bytes) -> bytes | None:
    """Return the payload of the frame at the start of `data`, or None.

    Over Windows the treadmill pads replies with leftover buffer bytes
    (e.g. "02 51 00 51 03 00 00 52 03 91 …"), so the frame end is found by
    the first 03 that has a valid checksum before it.
    """
    if len(data) < 4 or data[0] != 0x02:
        return None
    for end in range(3, min(len(data), 64)):
        if data[end] == 0x03 and _xor(data[1:end - 1]) == data[end - 1]:
            return data[1:end - 1]
    return None



def parse_status(data: bytes) -> dict | None:
    """Decode a status reply frame. Returns None for other frames.

    Running layout (payload offsets). Verified on the T90: state, speed, time,
    distance, calories.
        2      speed, 0.1 km/h                    verified
        3      incline (signed)                   unverified, stayed 0
        4      elapsed time, minutes              verified (01 00 = 1:00)
        5      elapsed time, seconds              verified
        6-7    distance, 0.1 km, big-endian       verified (00 02 at console 0.20 km)
        8-9    calories, kcal                     verified (not shown on the display)
        10-11  not used (stayed 0; steps?)
    """
    payload = unframe(data)
    if not payload or payload[0] != 0x51 or len(payload) < 2:
        return None
    state = payload[1]
    out: dict = {"state": STATES.get(state, f"state {state:#04x}")}
    if state == 0x02 and len(payload) >= 3:
        out["countdown_s"] = payload[2]
    if state == 0x03 and len(payload) >= 12:
        p = payload
        out.update(
            speed_kmh=p[2] / 10,
            incline=int.from_bytes(p[3:4], "big", signed=True),
            elapsed_s=p[4] * 60 + p[5],
            distance_km=int.from_bytes(p[6:8], "big") / 10,
        )
    return out


class DistanceEstimate:
    """Distance with 0.01 km resolution.

    The treadmill reports distance only in 0.1 km steps. Between steps the
    hundredths are filled in from speed x time, and every new step from the
    treadmill resets the estimate, so it cannot drift. The estimate never
    reaches the next step on its own.
    """

    def __init__(self) -> None:
        self._tenths: int | None = None
        self._extra_km = 0.0
        self._last_s: int | None = None

    def update(self, distance_km: float, speed_kmh: float, elapsed_s: int) -> float:
        tenths = round(distance_km * 10)
        if self._last_s is not None and elapsed_s < self._last_s:
            self._tenths = None  # new workout
        if tenths != self._tenths:
            self._tenths, self._extra_km = tenths, 0.0
        elif self._last_s is not None and elapsed_s > self._last_s:
            self._extra_km += speed_kmh * (elapsed_s - self._last_s) / 3600
        self._last_s = elapsed_s
        hundredths = min(int(self._extra_km * 100), 9)
        return (tenths * 10 + hundredths) / 100
