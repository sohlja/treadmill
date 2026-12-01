// Same real frames as test_fitshow.py (from the official app's Bluetooth log).

import 'package:flutter_test/flutter_test.dart';
import 'package:treadmill_display/fitshow.dart';

List<int> hx(String s) =>
    s.split(' ').map((b) => int.parse(b, radix: 16)).toList();

void main() {
  test('status query matches app', () {
    expect(statusQuery, hx('02 51 51 03'));
  });

  test('frame checksum matches app', () {
    expect(frame(hx('50 05')), hx('02 50 05 55 03'));
    expect(frame(hx('52 01 aa 13 00 00')), hx('02 52 01 aa 13 00 00 ea 03'));
  });

  test('broken checksum rejected', () {
    expect(unframe(hx('02 51 00 52 03')), isNull);
  });

  test('idle', () {
    expect(parseStatus(hx('02 51 00 51 03'))!.state, TreadmillState.idle);
  });

  test('countdown', () {
    final s = parseStatus(hx('02 51 02 05 56 03'))!;
    expect((s.state, s.countdownS), (TreadmillState.starting, 5));
  });

  test('running', () {
    final s = parseStatus(
        hx('02 51 03 3c 00 00 0a 00 00 00 01 00 00 00 01 64 03'))!;
    expect(s.state, TreadmillState.running);
    expect((s.speedKmh, s.elapsedS, s.distanceKm, s.incline), (6.0, 10, 0.0, 0)); // under 10 m
  });

  test('running slow', () {
    final s = parseStatus(
        hx('02 51 03 08 00 00 25 00 00 00 03 00 00 00 01 7d 03'))!;
    expect((s.speedKmh, s.elapsedS, s.distanceKm), (0.8, 37, 0.0));
  });

  test('time is minutes and seconds', () {
    // Console showed 1:00 where big-endian decoding gave 4:16.
    expect(parseStatus(frame(hx('51 03 3c 00 01 00 00 00 00 05 00 00')))!.elapsedS, 60);
    expect(parseStatus(frame(hx('51 03 3c 00 0c 22 00 00 00 05 00 00')))!.elapsedS,
        12 * 60 + 34);
  });

  test('distance is bytes 6-7 in 0.1 km, not calories in 8-9', () {
    // Real frames: console went 0.19 -> 0.20 km at 1:10; 14 kcal in 8-9.
    final before =
        parseStatus(hx('02 51 03 78 00 01 0a 00 01 00 0e 00 00 00 02 2c 03'))!;
    final after =
        parseStatus(hx('02 51 03 78 00 01 0a 00 02 00 0e 00 00 00 02 2f 03'))!;
    expect((before.distanceKm, after.distanceKm, after.elapsedS), (0.1, 0.2, 70));
  });

  test('distance estimate fills in hundredths', () {
    final d = DistanceEstimate();
    expect(d.update(0.1, 12.0, 40), 0.10);
    expect(d.update(0.1, 12.0, 49), 0.13); // 9 s at 12 km/h = 30 m
    expect(d.update(0.1, 12.0, 90), 0.19); // never passes the next step
    expect(d.update(0.2, 12.0, 91), 0.20); // treadmill step resets it
    expect(d.update(0.0, 0.0, 0), 0.00); // new workout
  });

  test('padded reply from Windows', () {
    final data =
        hx('02 51 00 51 03 00 00 00 00 00 00 00 52 03 91 9e 70 22 ce 58 01 a4');
    expect(parseStatus(data)!.state, TreadmillState.idle);
  });

  test('running with padding', () {
    final data =
        hx('02 51 03 3c 00 00 0a 00 00 00 01 00 00 00 01 64 03 00 00 52 03 91');
    expect(parseStatus(data)!.speedKmh, 6.0);
  });

  test('pace', () {
    expect([12.0, 6.0, 0.8, 9.5, 0.0].map(fmtPace),
        ['5:00', '10:00', '75:00', '6:19', '--:--']);
  });

  test('time', () {
    expect([0, 65, 3725].map(fmtTime), ['00:00', '01:05', '1:02:05']);
  });

  test('other frames ignored', () {
    expect(parseStatus(hx('02 50 05 f0 08 0f 00 01 10 b3 03')), isNull);
  });
}
