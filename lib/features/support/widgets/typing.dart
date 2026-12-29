import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Three grains that hop inside a capsule, while the other side writes.
class TypingCapsule extends StatelessWidget {
  const TypingCapsule({super.key, required this.pal});

  /// The colours of whoever is writing.
  final Pal pal;

  static const size = Size(76, 44);

  /// The space above it, and the height it takes in a conversation together with that.
  static const above = Gap.m, room = 44 + above;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Typing',
    liveRegion: true,
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.soft),
      child: Ambient(
        rest: 0.4,
        builder: (context, seconds, _) => CustomPaint(size: size, painter: _Hop(seconds, pal)),
      ),
    ),
  );
}

class _Hop extends CustomPainter {
  _Hop(this.seconds, this.pal);

  final double seconds;
  final Pal pal;

  static const _beat = 1.15;

  @override
  void paint(Canvas canvas, Size size) {
    final floor = size.height / 2 + 6;
    for (var i = 0; i < 3; i++) {
      final t = (seconds / _beat - i * 0.14) % 1;
      // Up and down in the first half of the beat, then a rest until its turn comes again.
      final up = toss(t, 0, 0.5);
      // A grain that lands gets flat for a moment.
      final flat = math.max(0.0, 1 - (t - 0.5).abs() * 14) * 0.28;
      final wide = 10.0 * (1 + flat), high = 10.0 * (1 - flat);
      canvas.drawOval(
        Rect.fromLTWH(size.width / 2 + (i - 1) * 15 - wide / 2, floor - high - up * 11, wide, high),
        Paint()..color = i == 1 ? pal.accent : pal.primary,
      );
    }
  }

  @override
  bool shouldRepaint(_Hop old) => old.seconds != seconds || old.pal != pal;
}
