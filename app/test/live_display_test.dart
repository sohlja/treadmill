import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:treadmill_display/live_display.dart';

const _running = LiveValues(
  time: '1:02:05', // longest time format
  speed: '12.0',
  pace: '5:00',
  distance: '12.34',
  incline: '15',
);

Future<void> _render(WidgetTester tester, Size size, LiveValues values) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: LiveDisplay(
        title: 'SW6741CAI-0714',
        status: 'Press START on the console',
        connected: true,
        values: values,
        onClose: () {},
      ),
    ),
  ));
}

void main() {
  // Galaxy A33 in logical pixels, a small phone, and the Linux window.
  const sizes = {
    'A33 portrait': Size(393, 873),
    'A33 landscape': Size(873, 393),
    'small portrait': Size(320, 568),
    'small landscape': Size(568, 320),
    'desktop': Size(1280, 720),
  };

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    testWidgets('no overflow: $name', (tester) async {
      await _render(tester, size, _running);
      expect(tester.takeException(), isNull);
      for (final label in ['TIME', 'SPEED · KM/H', 'PACE · MIN/KM', 'DISTANCE · KM', 'INCLINE']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('12.34'), findsOneWidget);
    });
  }

  testWidgets('tap a card to show it alone, tap again for all', (tester) async {
    for (final size in [const Size(393, 873), const Size(873, 393)]) {
      await _render(tester, size, _running);
      await tester.tap(find.text('12.0'));
      await tester.pumpAndSettle();
      expect(find.text('SPEED · KM/H'), findsOneWidget);
      expect(find.text('TIME'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('12.0'));
      await tester.pumpAndSettle();
      expect(find.text('TIME'), findsOneWidget);
      expect(find.text('INCLINE'), findsOneWidget);
    }
  });

  testWidgets('shows dashes before workout data', (tester) async {
    await _render(tester, const Size(393, 873), const LiveValues());
    expect(find.text('--'), findsNWidgets(5));
  });
}
