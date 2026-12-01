// Tunturi T90 vendor protocol (FitShow-style) on the ffe0 service.
// Port of fitshow.py – see that file for how it was decoded.
//
// The app writes commands to ffe1 and the treadmill answers on ffe4.
// The treadmill sends nothing unless asked, so the app polls a status query
// about every 0.3 s.
//
// Frame: 02 <payload…> <XOR of payload> 03

import 'dart:typed_data';

const fitshowService = '0000ffe0-0000-1000-8000-00805f9b34fb';
const writeChar = '0000ffe1-0000-1000-8000-00805f9b34fb';
const notifyChar = '0000ffe4-0000-1000-8000-00805f9b34fb';

int _xor(Iterable<int> payload) => payload.fold(0, (x, b) => x ^ b);

Uint8List frame(List<int> payload) =>
    Uint8List.fromList([0x02, ...payload, _xor(payload), 0x03]);

/// Ask for status. Harmless; the official app sends it every ~0.3 s.
final statusQuery = frame([0x51]); // 02 51 51 03

/// Workout hand-shake, copied byte for byte from the official app's log.
/// It never starts the belt: the user presses START on the console, and only
/// then does the treadmill answer the 52 01 request and start its countdown.
/// (payload, number of times to send)
const register = <(List<int>, int)>[
  ([0x50, 0x05], 2), // device info
  ([0x52, 0x01, 0xaa, 0x13, 0x00, 0x00], 14), // answered when START is pressed
];

/// Sent by the official app right after the countdown begins.
/// Probably speed table and user profile, not a start command.
const afterStart = <List<int>>[
  [0x52, 0x02, 0x00],
  [0x53, 0x00, 0xaa, 0x13, 0x5a, 0x19, 0x4b, 0xaf],
];

/// Payload of the frame at the start of [data], or null.
///
/// Over Windows the treadmill pads replies with leftover buffer bytes, so the
/// frame end is the first 03 that has a valid checksum before it.
Uint8List? unframe(List<int> data) {
  if (data.length < 4 || data[0] != 0x02) return null;
  final last = data.length < 64 ? data.length : 64;
  for (var end = 3; end < last; end++) {
    if (data[end] == 0x03 && _xor(data.sublist(1, end - 1)) == data[end - 1]) {
      return Uint8List.fromList(data.sublist(1, end - 1));
    }
  }
  return null;
}

enum TreadmillState { idle, starting, running, other }

class TreadmillStatus {
  const TreadmillStatus(
    this.state, {
    this.rawState = 0,
    this.countdownS,
    this.speedKmh,
    this.incline,
    this.elapsedS,
    this.distanceKm,
  });

  final TreadmillState state;
  final int rawState;
  final int? countdownS;
  final double? speedKmh;
  final int? incline;
  final int? elapsedS;
  final double? distanceKm;

  bool get hasWorkout => speedKmh != null;
}

int _u16(List<int> p, int i) => (p[i] << 8) | p[i + 1]; // assumed big-endian
int _s8(int b) => b >= 0x80 ? b - 0x100 : b;

/// Decode a status reply. Returns null for other frames.
///
/// Running layout (payload offsets), as in fitshow.py:
///   2     speed, 0.1 km/h      verified
///   3     incline (signed)     unverified, stayed 0
///   4     elapsed time, min    verified (01 00 = 1:00)
///   5     elapsed time, s      verified
///   6-7   distance, 0.1 km     verified (00 02 at console 0.20 km)
///   8-9   calories, kcal       verified (not shown on the display)
TreadmillStatus? parseStatus(List<int> data) {
  final p = unframe(data);
  if (p == null || p.length < 2 || p[0] != 0x51) return null;
  final s = p[1];
  switch (s) {
    case 0x00:
      return const TreadmillStatus(TreadmillState.idle);
    case 0x02:
      return TreadmillStatus(TreadmillState.starting,
          rawState: s, countdownS: p.length >= 3 ? p[2] : null);
    case 0x03:
      if (p.length < 12) return TreadmillStatus(TreadmillState.running, rawState: s);
      return TreadmillStatus(
        TreadmillState.running,
        rawState: s,
        speedKmh: p[2] / 10,
        incline: _s8(p[3]),
        elapsedS: p[4] * 60 + p[5],
        distanceKm: _u16(p, 6) / 10,
      );
    default:
      return TreadmillStatus(TreadmillState.other, rawState: s);
  }
}

/// Speed as pace in min/km, e.g. 12.0 km/h -> 5:00.
String fmtPace(double speedKmh) {
  if (speedKmh <= 0) return '--:--';
  final total = (3600 / speedKmh).round();
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
}

String fmtTime(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// Distance with 0.01 km resolution.
///
/// The treadmill reports distance only in 0.1 km steps. Between steps the
/// hundredths are filled in from speed x time, and every new step from the
/// treadmill resets the estimate, so it cannot drift. The estimate never
/// reaches the next step on its own.
class DistanceEstimate {
  int? _tenths;
  double _extraKm = 0;
  int? _lastS;

  double update(double distanceKm, double speedKmh, int elapsedS) {
    final tenths = (distanceKm * 10).round();
    final last = _lastS;
    if (last != null && elapsedS < last) _tenths = null; // new workout
    if (tenths != _tenths) {
      _tenths = tenths;
      _extraKm = 0;
    } else if (last != null && elapsedS > last) {
      _extraKm += speedKmh * (elapsedS - last) / 3600;
    }
    _lastS = elapsedS;
    final hundredths = (_extraKm * 100).floor().clamp(0, 9);
    return (tenths * 10 + hundredths) / 100;
  }
}
