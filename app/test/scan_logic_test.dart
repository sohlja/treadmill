import 'package:flutter_test/flutter_test.dart';
import 'package:treadmill_display/scan_logic.dart';

void main() {
  test('treadmill is a candidate because it advertises FTMS', () {
    // Real advertised name of the T90; FTMS exists on the device.
    expect(isCandidate('SW6741CAI-0714', [ftmsService.toUpperCase()]), isTrue);
  });

  test('name rules match scan.py', () {
    expect(isCandidate('Tunturi T90', []), isTrue);
    expect(isCandidate('t90-xyz', []), isTrue);
    expect(isCandidate('Headphones', []), isFalse);
  });

  test('candidates first, then strongest signal', () {
    ScanRow row(String id, String name, int rssi) =>
        ScanRow(deviceId: id, name: name, rssi: rssi, uuids: const []);
    final sorted = sortRows([
      row('a', 'Phone', -40),
      row('b', 'Tunturi', -80),
      row('c', 'Watch', -60),
    ]);
    expect(sorted.map((r) => r.deviceId), ['b', 'a', 'c']);
  });
}
