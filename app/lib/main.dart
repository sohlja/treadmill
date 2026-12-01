// Step 1 in Flutter: find the treadmill and list a device's services.
// Port of scan.py. Only scans, connects and reads the service list –
// it never writes anything to the treadmill.

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart';

import 'connections.dart' as ble;
import 'live_page.dart';
import 'scan_logic.dart';

void main() => runApp(const TreadmillApp());

class TreadmillApp extends StatefulWidget {
  const TreadmillApp({super.key});

  @override
  State<TreadmillApp> createState() => _TreadmillAppState();
}

class _TreadmillAppState extends State<TreadmillApp> {
  // Closing the window (Linux) asks the app first, so the treadmill
  // connection can be released before the app quits.
  late final _lifecycle = AppLifecycleListener(
    onExitRequested: () async {
      await ble.disconnectAll();
      return AppExitResponse.exit;
    },
    onDetach: ble.disconnectAll,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // create the listener
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Treadmill display',
        theme: ThemeData(colorSchemeSeed: Colors.blueGrey),
        darkTheme: ThemeData(
          colorSchemeSeed: Colors.blueGrey,
          brightness: Brightness.dark,
        ),
        home: const ScanPage(),
      );
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  static const scanTime = Duration(seconds: 10);

  final _found = <String, ScanRow>{};
  StreamSubscription<BleDevice>? _sub;
  Timer? _stopTimer;
  bool _scanning = false;
  bool _showAll = false;
  String? _error;

  Future<void> _startScan() async {
    setState(() {
      _found.clear();
      _error = null;
    });
    final state = await UniversalBle.getBluetoothAvailabilityState();
    if (state != AvailabilityState.poweredOn) {
      setState(() => _error = 'Bluetooth is not available ($state).');
      return;
    }
    _sub = UniversalBle.scanStream.listen((d) {
      setState(() => _found[d.deviceId] = ScanRow(
            deviceId: d.deviceId,
            name: d.name ?? '',
            rssi: d.rssi ?? -999,
            uuids: d.services,
          ));
    });
    try {
      await UniversalBle.startScan();
    } catch (e) {
      await _sub?.cancel();
      setState(() => _error = 'Scan failed: $e');
      return;
    }
    setState(() => _scanning = true);
    _stopTimer = Timer(scanTime, _stopScan);
  }

  Future<void> _stopScan() async {
    _stopTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _open(BuildContext context, WidgetBuilder page) async {
    await _stopScan();
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: page));
  }

  @override
  void dispose() {
    _stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = sortRows(
      _found.values.where((r) => _showAll || r.name.isNotEmpty),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Find the treadmill'),
        actions: [
          Row(children: [
            const Text('Unnamed'),
            Switch(
              value: _showAll,
              onChanged: (v) => setState(() => _showAll = v),
            ),
          ]),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _scanning ? _stopScan : _startScan,
        icon: Icon(_scanning ? Icons.stop : Icons.bluetooth_searching),
        label: Text(_scanning ? 'Stop' : 'Scan'),
      ),
      body: Column(children: [
        if (_scanning) const LinearProgressIndicator(),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
        if (!_scanning && rows.isEmpty && _error == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Turn the treadmill on, close other apps connected '
                'to it, then press Scan.'),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final r = rows[i];
              return ListTile(
                leading: Icon(
                  r.candidate ? Icons.directions_run : Icons.bluetooth,
                  color: r.candidate ? Colors.green : null,
                ),
                title: Text(r.name.isEmpty ? '(no name)' : r.name),
                subtitle: Text('${r.deviceId}   FTMS: '
                    '${r.hasFtms ? 'yes' : '-'}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${r.rssi} dBm'),
                  IconButton(
                    tooltip: 'Services',
                    icon: const Icon(Icons.info_outline),
                    onPressed: () =>
                        _open(context, (_) => ServicesPage(row: r)),
                  ),
                ]),
                // Tap a device to start live data from it.
                onTap: () => _open(
                  context,
                  (_) => LivePage(
                    deviceId: r.deviceId,
                    name: r.name.isEmpty ? r.deviceId : r.name,
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key, required this.row});
  final ScanRow row;

  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  List<BleService>? _services;
  String _status = 'Connecting…';

  String get _id => widget.row.deviceId;

  @override
  void initState() {
    super.initState();
    _inspect();
  }

  Future<void> _inspect() async {
    try {
      await ble.connect(_id);
      final services = await UniversalBle.discoverServices(_id);
      final hasFtms = services.any((s) => s.uuid.toLowerCase() == ftmsService);
      final hasData = services.any((s) => s.characteristics
          .any((c) => c.uuid.toLowerCase() == treadmillData));
      if (!mounted) return;
      setState(() {
        _services = services;
        _status = verdict(hasFtms: hasFtms, hasData: hasData);
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Failed: $e');
    } finally {
      await ble.disconnect(_id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = _services ?? const <BleService>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.row.name.isEmpty ? _id : widget.row.name),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_status, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          for (final s in services) ...[
            SelectableText(s.uuid,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            for (final c in s.characteristics)
              Padding(
                padding: const EdgeInsets.only(left: 24, top: 4),
                child: SelectableText('${c.uuid}  '
                    '[${c.properties.map((p) => p.name).join(', ')}]'),
              ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}
