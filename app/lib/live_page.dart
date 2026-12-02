// Step 2 in Flutter: live time, speed, pace, distance and incline.
// Port of live.py. Registers the way the official app does, then waits for
// the user to press START on the console. It never starts, stops or changes
// the belt.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connections.dart' as ble;
import 'fitshow.dart';
import 'live_display.dart';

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
    // Full screen: hide the phone's status and navigation bars.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _run();
  }

  @override
  void dispose() {
    _active = false;
    _valueSub?.cancel();
    _connSub?.cancel();
    _keepScreenOn(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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
        if (mounted) setState(() {});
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
    final speed = w?.speedKmh;
    return Scaffold(
      backgroundColor: LiveColors.background,
      body: LiveDisplay(
        title: widget.name,
        status: _message,
        connected: _connected,
        onClose: () => Navigator.of(context).maybePop(),
        values: w == null
            ? const LiveValues()
            : LiveValues(
                time: fmtTime(w.elapsedS!),
                speed: speed!.toStringAsFixed(1),
                pace: fmtPace(speed),
                distance: _distanceKm.toStringAsFixed(2),
                incline: '${w.incline}',
              ),
      ),
    );
  }
}
