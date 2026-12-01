"""Step 2: print live speed, time and distance from the treadmill.

Usage:
    python live.py D5:34:31:34:5D:8A           # Ctrl+C to stop
    python live.py D5:34:31:34:5D:8A --raw     # also print raw frames

The script registers with the treadmill the way the official app does, then
waits for you to press START on the console. It never starts, stops or
changes the speed of the belt itself.
"""

from __future__ import annotations

import argparse
import asyncio

from bleak import BleakClient

from fitshow import (AFTER_START, NOTIFY_CHAR, REGISTER, STATUS_QUERY,
                     WRITE_CHAR, DistanceEstimate, frame, parse_status)

POLL_INTERVAL_S = 0.3


def fmt_pace(speed_kmh: float) -> str:
    """Speed as pace in min/km, e.g. 12.0 km/h -> 5:00."""
    if speed_kmh <= 0:
        return "--:--"
    m, s = divmod(round(3600 / speed_kmh), 60)
    return f"{m}:{s:02d}"


def fmt_time(seconds: float) -> str:
    m, s = divmod(int(seconds), 60)
    h, m = divmod(m, 60)
    return f"{h}:{m:02d}:{s:02d}" if h else f"{m:02d}:{s:02d}"


async def release(client: BleakClient) -> None:
    """Always drop the link, also on Ctrl+C or an error.

    On Linux, BlueZ keeps the connection open after the script ends unless it
    is closed explicitly, and the treadmill then refuses every new connection.
    Only the Bluetooth link is closed; the belt is not affected.
    """
    if not client.is_connected:
        return
    try:
        await asyncio.wait_for(asyncio.shield(client.disconnect()), timeout=5)
    except Exception:
        pass


async def run(address: str, raw: bool) -> None:
    last_line = ""
    started = asyncio.Event()
    distance = DistanceEstimate()

    def on_packet(_char, data: bytearray) -> None:
        nonlocal last_line
        data = bytes(data)
        if raw:
            print(f"raw {data.hex(' ')}")
        status = parse_status(data)
        if status is None:
            return
        if status["state"] in ("starting", "running"):
            started.set()
        if "speed_kmh" in status:
            line = (f"time {fmt_time(status['elapsed_s']):>7} | speed {status['speed_kmh']:4.1f} km/h | "
                    f"pace {fmt_pace(status['speed_kmh']):>5} min/km | "
                    f"distance {distance.update(status['distance_km'], status['speed_kmh'], status['elapsed_s']):5.2f} km | incline {status['incline']}")
        elif status["state"] == "starting":
            line = f"starting in {status.get('countdown_s', '?')} s"
        else:
            line = status["state"]
        if line != last_line:
            print(line)
            last_line = line

    print(f"Connecting to {address}…")
    async with BleakClient(address, timeout=20) as client:

        async def send(payload: bytes, times: int = 1) -> None:
            for _ in range(times):
                await client.write_gatt_char(WRITE_CHAR, frame(payload), response=False)
                await asyncio.sleep(0.1)

        async def poll_until(event: asyncio.Event | None) -> None:
            while client.is_connected and not (event and event.is_set()):
                await client.write_gatt_char(WRITE_CHAR, STATUS_QUERY, response=False)
                await asyncio.sleep(POLL_INTERVAL_S)

        try:
            await client.start_notify(NOTIFY_CHAR, on_packet)
            for payload, times in REGISTER:
                await send(payload, times)
            print("Connected. Press START on the treadmill console. (Ctrl+C to quit)\n")

            await poll_until(started)
            for payload in AFTER_START:
                await send(payload)
            await poll_until(None)
        finally:
            await release(client)
    print("Disconnected.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("address", help="treadmill address from scan.py")
    parser.add_argument("--raw", action="store_true", help="print raw frames too")
    args = parser.parse_args()
    try:
        asyncio.run(run(args.address, args.raw))
    except KeyboardInterrupt:
        print("\nStopped.")


if __name__ == "__main__":
    main()
