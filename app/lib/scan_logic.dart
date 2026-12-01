// Pure logic from scan.py, kept free of Flutter and Bluetooth so it is easy to test.

const ftmsService = '00001826-0000-1000-8000-00805f9b34fb';
const treadmillData = '00002acd-0000-1000-8000-00805f9b34fb';

/// Same rule as scan.py `is_candidate`.
bool isCandidate(String name, List<String> uuids) =>
    uuids.map((u) => u.toLowerCase()).contains(ftmsService) ||
    name.toLowerCase().contains('tunturi') ||
    name.toUpperCase().startsWith('T90');

class ScanRow {
  ScanRow({
    required this.deviceId,
    required this.name,
    required this.rssi,
    required this.uuids,
  });

  final String deviceId;
  final String name;
  final int rssi;
  final List<String> uuids;

  bool get candidate => isCandidate(name, uuids);
  bool get hasFtms => uuids.map((u) => u.toLowerCase()).contains(ftmsService);
}

/// Candidates first, then strongest signal first (as in scan.py).
List<ScanRow> sortRows(Iterable<ScanRow> rows) {
  final list = rows.toList();
  list.sort((a, b) {
    if (a.candidate != b.candidate) return a.candidate ? -1 : 1;
    return b.rssi.compareTo(a.rssi);
  });
  return list;
}

/// Verdict text shown after listing services (as in scan.py `inspect`).
String verdict({required bool hasFtms, required bool hasData}) {
  if (hasFtms && hasData) {
    return '✔ Fitness Machine Service with Treadmill Data found.';
  }
  if (hasFtms) return '! FTMS found but no Treadmill Data characteristic.';
  return '✘ No FTMS – the treadmill uses a custom protocol.';
}
