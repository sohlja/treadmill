// Big-number live screen: time, speed, pace, distance, incline.
// Pure UI (no Bluetooth), so it can be tested on any screen size.
//
// Time, pace and distance are large; speed and incline share a smaller row.
// Portrait: speed + incline on top, then time, pace and distance in a column.
// Landscape: time, pace and distance on top; speed and incline below.
// Tap a card to show it alone on the whole screen; tap again to go back.

import 'package:material_ui/material_ui.dart';

class LiveColors {
  static const background = Color(0xFF09090B);
  static const card = Color(0xFF18181B);
  static const border = Color(0xFF27272A);
  static const text = Color(0xFFFAFAFA);
  static const muted = Color(0xFFA1A1AA);
  static const time = Color(0xFFC084FC);
  static const speed = Color(0xFF38BDF8);
  static const pace = Color(0xFF4ADE80);
  static const distance = Color(0xFFFACC15);
  static const incline = Color(0xFFFB923C);
}

/// Values already formatted for display. Null means "no workout data yet".
class LiveValues {
  const LiveValues({
    this.time,
    this.speed,
    this.pace,
    this.distance,
    this.incline,
  });

  final String? time;
  final String? speed;
  final String? pace;
  final String? distance;
  final String? incline;
}

class LiveDisplay extends StatefulWidget {
  const LiveDisplay({
    super.key,
    required this.title,
    required this.status,
    required this.values,
    required this.connected,
    this.onClose,
  });

  final String title;
  final String status;
  final LiveValues values;
  final bool connected;
  final VoidCallback? onClose;

  @override
  State<LiveDisplay> createState() => _LiveDisplayState();
}

class _LiveDisplayState extends State<LiveDisplay> {
  int? _focused; // index of the card shown alone, or null for all cards

  void _toggle(int i) => setState(() => _focused = _focused == i ? null : i);

  @override
  Widget build(BuildContext context) {
    final v = widget.values;
    final specs = [
      ('Time', v.time, '', LiveColors.time),
      ('Speed', v.speed, 'km/h', LiveColors.speed),
      ('Pace', v.pace, 'min/km', LiveColors.pace),
      ('Distance', v.distance, 'km', LiveColors.distance),
      ('Incline', v.incline, '', LiveColors.incline),
    ];
    final cards = [
      for (var i = 0; i < specs.length; i++)
        _Card(specs[i].$1, specs[i].$2, specs[i].$3, specs[i].$4,
            focused: _focused == i, onTap: () => _toggle(i)),
    ];
    final focused = _focused;
    return ColoredBox(
      color: LiveColors.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StatusBar(
                title: widget.title,
                status: widget.status,
                connected: widget.connected,
                onClose: widget.onClose,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: focused != null
                      ? KeyedSubtree(
                          key: ValueKey(focused), child: cards[focused])
                      : OrientationBuilder(
                          key: const ValueKey('all'),
                          builder: (context, orientation) {
                            final [time, speed, pace, distance, incline] =
                                cards;
                            return orientation == Orientation.portrait
                                ? _rows([
                                    (2, [speed, incline]),
                                    (3, [time]),
                                    (3, [pace]),
                                    (3, [distance]),
                                  ])
                                : _rows([
                                    (3, [time, pace, distance]),
                                    (2, [speed, incline]),
                                  ]);
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rows of cards; each row is (relative height, cards side by side).
  static Widget _rows(List<(int, List<Widget>)> rows) => Column(
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 12),
            Expanded(
              flex: rows[r].$1,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < rows[r].$2.length; c++) ...[
                    if (c > 0) const SizedBox(width: 12),
                    Expanded(child: rows[r].$2[c]),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.title,
    required this.status,
    required this.connected,
    this.onClose,
  });

  final String title;
  final String status;
  final bool connected;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          if (onClose != null)
            IconButton(
              tooltip: 'Disconnect',
              onPressed: onClose,
              icon: const Icon(Icons.close, color: LiveColors.muted),
            ),
          Icon(
            Icons.circle,
            size: 12,
            color: connected ? LiveColors.pace : LiveColors.muted,
            semanticLabel: connected ? 'Connected' : 'Not connected',
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: LiveColors.text,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Flexible(
            child: Text(
              title,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: LiveColors.muted, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.label, this.value, this.unit, this.color,
      {required this.focused, required this.onTap});

  final String label;
  final String? value;
  final String unit;
  final Color color;
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null;
    return Semantics(
      button: true,
      label: focused ? 'Show all values' : 'Show $label full screen',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: _box(hasValue),
      ),
    );
  }

  Widget _box(bool hasValue) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LiveColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LiveColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            _Caption(unit.isEmpty ? label : '$label · $unit'),
            Expanded(
              child: FittedBox(
                fit: BoxFit.contain,
                child: Text(
                  value ?? '--',
                  style: TextStyle(
                    // Large base size; FittedBox scales it to the card.
                    fontSize: 200,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: hasValue ? color : LiveColors.border,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            color: LiveColors.muted,
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
      );
}
