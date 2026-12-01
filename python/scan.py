"""Step 1: find the treadmill over Bluetooth LE.

Usage:
    python scan.py                 # list nearby BLE devices, treadmill candidates first
    python scan.py --all           # also list devices without a name
    python scan.py AA:BB:CC:...    # connect to one device and list its services

A treadmill that apps like Zwift can use advertises the Fitness Machine
Service (FTMS, UUID 0x1826) and has a Treadmill Data characteristic (0x2ACD).
"""

from __future__ import annotations

import argparse
import asyncio

from bleak import BleakClient, BleakScanner

FTMS_SERVICE = "00001826-0000-1000-8000-00805f9b34fb"
TREADMILL_DATA = "00002acd-0000-1000-8000-00805f9b34fb"


def is_candidate(name: str, uuids: list[str]) -> bool:
    return FTMS_SERVICE in uuids or "tunturi" in name.lower() or name.upper().startswith("T90")


async def scan(timeout: float, show_all: bool) -> None:
    print(f"Scanning for {timeout:.0f} s… (make sure the treadmill is on and no other app is connected to it)")
    found = await BleakScanner.discover(timeout=timeout, return_adv=True)

    rows = []
    for address, (device, adv) in found.items():
        name = device.name or adv.local_name or ""
        uuids = [u.lower() for u in adv.service_uuids]
        if not name and not show_all:
            continue
        rows.append((is_candidate(name, uuids), adv.rssi, address, name or "(no name)", FTMS_SERVICE in uuids))

    if not rows:
        print("No devices found. Is Bluetooth on? (WSL2 has no Bluetooth access – see README.)")
        return

    rows.sort(key=lambda r: (not r[0], -r[1]))
    print(f"\n{'':2}{'ADDRESS':<38}{'RSSI':>5}  {'FTMS':<5} NAME")
    for candidate, rssi, address, name, ftms in rows:
        print(f"{'*' if candidate else ' ':2}{address:<38}{rssi:>5}  {'yes' if ftms else '-':<5} {name}")
    print("\n* = likely treadmill. Next: python scan.py <ADDRESS> to check its services.")


async def inspect(address: str) -> None:
    print(f"Connecting to {address}…")
    async with BleakClient(address, timeout=20) as client:
        print(f"Connected. Services:\n")
        has_ftms = has_data = False
        for service in client.services:
            print(f"  {service.uuid}  {service.description}")
            has_ftms |= service.uuid.lower() == FTMS_SERVICE
            for char in service.characteristics:
                print(f"      {char.uuid}  {char.description}  [{', '.join(char.properties)}]")
                has_data |= char.uuid.lower() == TREADMILL_DATA

    print()
    if has_ftms and has_data:
        print("✔ Fitness Machine Service with Treadmill Data found – this device can stream speed, time and distance.")
    elif has_ftms:
        print("! FTMS found but no Treadmill Data characteristic – share this output so we can check.")
    else:
        print("✘ No FTMS – the treadmill uses a custom protocol. Share this output so we can check.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("address", nargs="?", help="device address to inspect")
    parser.add_argument("--all", action="store_true", help="include devices without a name")
    parser.add_argument("--timeout", type=float, default=10.0, help="scan time in seconds (default 10)")
    args = parser.parse_args()
    asyncio.run(inspect(args.address) if args.address else scan(args.timeout, args.all))


if __name__ == "__main__":
    main()
