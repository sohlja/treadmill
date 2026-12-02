# Treadmill display (Tunturi T90)

A remote display for the Tunturi T90 (2020) treadmill over Bluetooth LE. It shows time, speed (km/h), pace (min/km), distance (km) and incline in large numbers on a phone or a Linux desktop.

The app only reads data. It never starts, stops or changes the belt: you start the belt with START on the console.

| Folder | What it is |
|---|---|
| [`app/`](app/) | The Flutter app for Android, iOS and Linux. This is the product. |
| [`python/`](python/) | Python scripts used to find the treadmill and work out its protocol. For testing and trying things out, not for daily use. |

## How the treadmill talks

- **Treadmill:** advertises as `SW6741CAI-0714`, address `D5:34:31:34:5D:8A`.
- **Protocol:** the standard fitness service (FTMS) is present but sends only zeros. Data comes over a FitShow-style vendor protocol instead:
  - **Channels:** the app writes to `ffe1` and the treadmill replies on `ffe4`.
  - **Frame:** `02 <payload> <XOR of payload> 03`.
  - **Polling:** the treadmill answers only when asked, so the app sends a status query every 0.3 s.
  - **Registering:** the treadmill reports a workout only if the app registers before START is pressed. The app sends the same registration messages as the official Tunturi app.
- **One connection at a time:** close the Tunturi app, Kinomap or Zwift before connecting.

The decoded byte layout is in `python/fitshow.py` and `app/lib/fitshow.dart`.

## Flutter app (`app/`)

### Requirements

- **Flutter:** 3.50 or newer (Dart 3.14).
- **Linux:**
  ```bash
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev
  ```
- **Android:** Android SDK 36 with its build tools.
  - **Phone setup:** turn on USB debugging (Settings → About phone → Software information → tap Build number 7 times, then Developer options → USB debugging).
- **iOS:** a Mac with Xcode. Not tried yet.

### Run

```bash
cd app
flutter run -d linux                   # Linux desktop
flutter run                            # connected Android phone
flutter build apk --debug              # APK in build/app/outputs/flutter-apk/
flutter test                           # protocol and scan tests
```

### Using it

1. Turn on the treadmill and press **Scan**. The treadmill is listed first, with a running icon.
2. Tap the treadmill to open the live screen. The ⓘ button lists its Bluetooth services instead.
3. Press **START** on the console when the app asks. The countdown and then the live values appear.
4. Tap any value to show it alone on the whole screen. Tap it again to go back.

On Android, allow **Nearby devices** the first time you scan. The screen stays on while the live screen is connected. Leaving the live screen or closing the window disconnects from the treadmill. The belt keeps running.

### Code

| File | Purpose |
|---|---|
| `lib/main.dart` | Scan list and services view |
| `lib/live_page.dart` | Live screen: connect, register, poll, full screen |
| `lib/live_display.dart` | Live screen layout: big coloured numbers for time, pace and distance, a smaller row for speed and incline; tap a card to show it alone |
| `lib/fitshow.dart` | Protocol: framing, status decoding, distance estimate |
| `lib/connections.dart` | Tracks open connections and closes them on exit |
| `lib/scan_logic.dart` | Picks and sorts likely treadmills in the scan |
| `test/` | Tests built from real frames recorded on the treadmill |

The app uses [`universal_ble`](https://pub.dev/packages/universal_ble) for Bluetooth and [`wakelock_plus`](https://pub.dev/packages/wakelock_plus) to keep the screen on. Both use the BSD-3 licence.

## Python tools (`python/`)

These scripts were the first tryout. Use them to check the treadmill quickly from a terminal, see raw frames, and test protocol changes before porting them to the app.

### Setup

```bash
cd python
python3 -m venv .venv          # Ubuntu: sudo apt install python3-venv first, if needed
source .venv/bin/activate      # Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

### Scripts

| Script | Purpose |
|---|---|
| `scan.py` | Lists nearby Bluetooth devices, likely treadmills first. With an address, connects and lists the device's services. |
| `live.py` | Registers with the treadmill, waits for START and prints time, speed, pace, distance and incline. `--raw` also prints every raw frame, which is the quickest way to decode a new field. |
| `fitshow.py` | The vendor protocol: framing, status decoding and the distance estimate. Used by `live.py`. |
| `sniff.py` | Diagnostic: records raw data from every notifying channel. Used to find the vendor protocol. |
| `ftms.py` | Parser for the standard FTMS treadmill data. Kept for reference: the T90 sends only zeros there. |
| `test_fitshow.py`, `test_ftms.py` | Tests built from real frames. |

```bash
python scan.py                          # find the treadmill
python scan.py D5:34:31:34:5D:8A        # list its services
python live.py D5:34:31:34:5D:8A --raw  # live values and raw frames
python -m unittest                      # all tests
```

Stop `live.py` with Ctrl+C; it always disconnects from the treadmill.

### Bluetooth notes

- **WSL2:** it can't see the PC's Bluetooth adapter. Use Windows Python (`py live.py …` in PowerShell) or a real Ubuntu machine.
- **Linux:** if a script or app is killed hard, BlueZ may keep the link open and the treadmill refuses new connections. Release it with:
  ```bash
  bluetoothctl disconnect D5:34:31:34:5D:8A
  ```

## Status

1. ✔ Find the treadmill.
2. ✔ Live data: time, speed, pace and distance match the console, in the terminal and in the app on a Galaxy A33 (Android 16).
   - **Still to check:**
     - the incline value
     - time past 59 minutes
3. **In progress:** large, readable live screen (dark, full screen, portrait and landscape). Next: reconnecting automatically when the link drops.
