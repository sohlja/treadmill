// Step 2 in Flutter: live time, speed, pace, distance and incline.
// Port of live.py. Registers the way the official app does, then waits for
// the user to press START on the console. It never starts, stops or changes
// the belt.

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connections.dart' as ble;
import 'fitshow.dart';

const pollInterval = Duration(milliseconds: 300);

class LivePage extends StatefulWidget {
  const LivePage({super.key, required this.deviceId, required this.name});
  final String deviceId;
  final String name;

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  StreamSubscription<Uint8List>? _valueSub;
  StreamSubscription<bool>? _connSub;
  bool _active = true;
  bool _connected = false;
  bool _started = false;
  String _message = 'Connecting…';
  TreadmillStatus? _workout; // last status with workout values
  final _distance = DistanceEstimate();
  double _distanceKm = 0;

  String get _id => widget.deviceId;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _active = false;
    _valueSub?.cancel();
    _connSub?.cancel();
    _keepScreenOn(false);
    ble.disconnect(_id);
    super.dispose();
  }

  // Keep the screen on only while connected. On Android this applies only
  // while the app is in front; the phone sleeps normally otherwise.
  void _keepScreenOn(bool on) {
    WakelockPlus.toggle(enable: on).catchError((_) {});
  }

  void _set(String message) {
    if (mounted) setState(() => _message = message);
  }

  Future<void> _send(List<int> payload, [int times = 1]) async {
    for (var i = 0; i < times && _active && _connected; i++) {
      await UniversalBle.write(_id, fitshowService, writeChar, frame(payload),
          withoutResponse: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _pollUntil(bool Function() done) async {
    while (_active && _connected && !done()) {
      await UniversalBle.write(_id, fitshowService, writeChar, statusQuery,
          withoutResponse: true);
      await Future<void>.delayed(pollInterval);
    }
  }

  void _onPacket(Uint8List data) {
    final s = parseStatus(data);
    if (s == null || !mounted) return;
    setState(() {
      if (s.state == TreadmillState.starting ||
          s.state == TreadmillState.running) {
        _started = true;
      }
      if (s.hasWorkout) {
        _workout = s;
        _distanceKm = _distance.update(s.distanceKm!, s.speedKmh!, s.elapsedS!);
      }
      _message = switch (s.state) {
        TreadmillState.idle => _started ? 'Stopped' : 'Press START on the console',
        TreadmillState.starting => 'Starting in ${s.countdownS ?? '?'} s',
        TreadmillState.running => 'Running',
        TreadmillState.other =>
          'State 0x${s.rawState.toRadixString(16).padLeft(2, '0')}',
      };
    });
  }

  Future<void> _run() async {
    try {
      _connSub = UniversalBle.connectionStream(_id).listen((c) {
        _connected = c;
        _keepScreenOn(c);
        if (!c) _set('Disconnected');
      });
      await ble.connect(_id);
      _connected = true;
      _keepScreenOn(true);
      await UniversalBle.discoverServices(_id);
      _valueSub = UniversalBle.characteristicValueStream(_id, notifyChar,
              serviceId: fitshowService)
          .listen(_onPacket);
      await UniversalBle.subscribeNotifications(_id, fitshowService, notifyChar);

      for (final (payload, times) in register) {
        await _send(payload, times);
      }
      _set('Press START on the console');

      await _pollUntil(() => _started);
      for (final payload in afterStart) {
        await _send(payload);
      }
      await _pollUntil(() => false);
    } catch (e) {
      _set('Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _workout;
    final speed = w?.speedKmh ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              Expanded(
                child: Column(children: [
                  _Field('Time', w == null ? '--:--' : fmtTime(w.elapsedS!), ''),
                  _Field('Speed', speed.toStringAsFixed(1), 'km/h'),
                  _Field('Pace', fmtPace(speed), 'min/km'),
                  _Field('Distance',
                      _distanceKm.toStringAsFixed(2), 'km'),
                  _Field('Incline', '${w?.incline ?? 0}', ''),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value, this.unit);
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 110, child: Text(label, style: theme.titleMedium)),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(value,
                  style: theme.displayLarge
                      ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
          SizedBox(
            width: 70,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(unit, style: theme.titleMedium),
            ),
          ),
        ],
      ),
    );
  }
}
