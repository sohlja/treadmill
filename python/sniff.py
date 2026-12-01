"""Diagnostic: record raw data from every notifying channel on the treadmill.

Usage:
    python sniff.py D5:34:31:34:5D:8A                # listen only
    python sniff.py D5:34:31:34:5D:8A --control      # also send FTMS "Request Control"
    python sniff.py D5:34:31:34:5D:8A --log run.txt  # also save to a file

Only packets that differ from the previous one on the same channel are printed,
so changes stand out. Change the belt speed a few times while it runs and note
the times you changed it.

--control sends only "Request Control" (opcode 0x00). It does not start the
belt or change speed.
"""

from __future__ import annotations

import argparse
import asyncio
import time

from bleak import BleakClient

CONTROL_POINT = "00002ad9-0000-1000-8000-00805f9b34fb"
LABELS = {
    "00002acd": "FTMS treadmill",
    "00002ad3": "FTMS training ",
    "00002ada": "FTMS status   ",
    "00002ad9": "FTMS ctrl resp",
    "0000ffe4": "vendor ffe4   ",
    "02f00000-0000-0000-0000-00000000ff02": "vendor ff02   ",
}


def label(uuid: str) -> str:
    uuid = uuid.lower()
    return LABELS.get(uuid) or LABELS.get(uuid[:8]) or uuid


async def run(address: str, control: bool, log_path: str | None) -> None:
    log = open(log_path, "a", encoding="utf-8") if log_path else None
    start = time.monotonic()
    last: dict[str, bytes] = {}

    def out(line: str) -> None:
        print(line)
        if log:
            log.write(line + "\n")
            log.flush()

    def handler(uuid: str):
        def on_packet(_char, data: bytearray) -> None:
            data = bytes(data)
            if last.get(uuid) == data:
                return
            last[uuid] = data
            out(f"{time.monotonic() - start:7.1f}s  {label(uuid)}  {data.hex(' ')}")
        return on_packet

    out(f"Connecting to {address}…")
    async with BleakClient(address, timeout=20) as client:
        for service in client.services:
            for char in service.characteristics:
                if "read" in char.properties and service.uuid.lower().startswith("0000180a"):
                    try:
                        value = await client.read_gatt_char(char)
                        out(f"info  {char.description}: {value.decode(errors='replace')}")
                    except Exception as exc:  # noqa: BLE001
                        out(f"info  {char.description}: read failed ({exc})")

        for service in client.services:
            for char in service.characteristics:
                if {"notify", "indicate"} & set(char.properties) and not char.uuid.lower().startswith("00002a05"):
                    try:
                        await client.start_notify(char, handler(char.uuid))
                        out(f"listening  {label(char.uuid)}  ({char.uuid})")
                    except Exception as exc:  # noqa: BLE001
                        out(f"could not listen to {char.uuid}: {exc}")

        if control:
            out("sending FTMS Request Control (0x00)…")
            await client.write_gatt_char(CONTROL_POINT, b"\x00", response=True)

        out("\nRecording – change the belt speed a few times. Ctrl+C to stop.\n")
        while client.is_connected:
            await asyncio.sleep(1)
    out("Disconnected.")
    if log:
        log.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("address")
    parser.add_argument("--control", action="store_true", help="send FTMS Request Control first")
    parser.add_argument("--log", help="append output to this file")
    args = parser.parse_args()
    try:
        asyncio.run(run(args.address, args.control, args.log))
    except KeyboardInterrupt:
        print("\nStopped.")


if __name__ == "__main__":
    main()
