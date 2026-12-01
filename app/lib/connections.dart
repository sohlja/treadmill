// Keeps track of open Bluetooth connections so they can be closed on exit.
//
// On Linux, BlueZ keeps a connection open after the app ends unless it is
// closed explicitly, and the treadmill then refuses every new connection.
// Closing the link does not affect the belt.

import 'package:universal_ble/universal_ble.dart';

final _open = <String>{};

Future<void> connect(String deviceId) async {
  _open.add(deviceId);
  await UniversalBle.connect(deviceId, timeout: const Duration(seconds: 20));
}

Future<void> disconnect(String deviceId) async {
  _open.remove(deviceId);
  try {
    await UniversalBle.disconnect(deviceId)
        .timeout(const Duration(seconds: 3));
  } catch (_) {}
}

/// Close every open connection. Called when the app is asked to quit.
Future<void> disconnectAll() =>
    Future.wait(_open.toList().map(disconnect));
