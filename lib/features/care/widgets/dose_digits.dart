import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// How much a doctor wants taken in the morning, at noon and at night, the way it stands on the
/// paper: "1-0-1".
///
/// Below it the same is said in words, so no screen reader hears this.
class DoseDigits extends StatelessWidget {
  const DoseDigits(this.amounts, {super.key, required this.places, this.gone = const {}});

  /// Three of them: 0, a half, 1 or 2.
  final List<double> amounts;

  /// Keys for the three digits, to find them on the screen.
  final List<GlobalKey> places;

  /// The digits that have just turned into capsules and flown away. They come back by and by.
  final Set<int> gone;

  static String _digit(double amount) => switch (amount) {
    0 => '0',
    0.5 => '½',
    _ => '${amount.round()}',
  };

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final style = numberStyle(20, weight: FontWeight.w600);
    final dash = Text(
      '-',
      style: style.copyWith(color: pal.muted, fontWeight: FontWeight.w400),
    );
    return ExcludeSemantics(
      // The words below grow in full. Where digits do too, they take the room of the name.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, amount) in amounts.indexed) ...[
              if (i > 0) dash,
              AnimatedOpacity(
                opacity: gone.contains(i) ? 0 : 1,
                // Its place is taken by the capsule at once.
                duration: gone.contains(i) || Motion.reduced(context)
                    ? const Duration(milliseconds: 60)
                    : Motion.slow,
                child: Padding(
                  key: places[i],
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    _digit(amount),
                    style: style.copyWith(color: amount == 0 ? pal.muted : pal.ink),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Turns a digit into a capsule that leaps up and drops into its place in a ring.
abstract final class DoseFlight {
  static const _time = Duration(milliseconds: 820);

  /// The capsule grows out of the digit at [from]. [to] is asked again on every frame, because the
  /// page may scroll under it, and gives the place and how the ring runs there. [thick] is what
  /// fits into the ring. An [amount] of 2 flies as two capsules, a half as half of one. [onLand]
  /// runs once, at once when less movement is asked for.
  static void launch(
    BuildContext context, {
    required Rect from,
    required (Offset, double) Function() to,
    required double thick,
    required double amount,
    required (Color, Color) halves,
    required VoidCallback onLand,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || Motion.reduced(context)) return onLand();
    final ink = context.pal.ink;
    Flight.launch(
      overlay,
      time: _time,
      at: 0.98,
      onReach: onLand,
      builder: (way) => RepaintBoundary(
        child: CustomPaint(
          painter: _DosePainter(
            way,
            from: from,
            to: to,
            thick: thick,
            amount: amount,
            halves: halves,
            ink: ink,
          ),
        ),
      ),
    );
  }
}

class _DosePainter extends CustomPainter {
  _DosePainter(
    this.way, {
    required this.from,
    required this.to,
    required this.thick,
    required this.amount,
    required this.halves,
    required this.ink,
  }) : super(repaint: way);

  final Animation<double> way;
  final Rect from;
  final (Offset, double) Function() to;
  final double thick, amount;
  final (Color, Color) halves;
  final Color ink;

  /// How much of the time the digit needs to become a capsule.
  static const _swell = 0.24;

  /// How far the leap goes above whichever end is higher.
  static const _lift = 46.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = way.value;
    if (t >= 1) return;
    final two = amount > 1;
    for (final side in two ? const [-1.0, 1.0] : const [0.0]) {
      // Of two, one is a little ahead of the other.
      _one(canvas, (t - (side > 0 ? 0.05 : 0)).clamp(0.0, 1.0), side);
    }
  }

  void _one(Canvas canvas, double t, double side) {
    final grown = Motion.out.transform((t / _swell).clamp(0, 1));
    final p = ((t - _swell * 0.8) / (1 - _swell * 0.8)).clamp(0.0, 1.0);
    final (end, along) = to();

    // From the stroke of the digit to a capsule as tall as the digit was.
    final tall = from.height * 0.62;
    final small = tall / 2.3;
    final start = from.center + Offset(side * small * 0.62, 0);
    // It gives in a little before it leaps.
    final crouch = math.sin((t / _swell).clamp(0, 1) * math.pi) * 3.5;

    final top = math.min(start.dy, end.dy) - _lift;
    final up = start.dy - top, down = end.dy - top;
    final turn = math.sqrt(up) / (math.sqrt(up) + math.sqrt(down));
    // Thrown up and falling down again, as everything that is thrown.
    final y = p < turn
        ? top + up * math.pow(1 - p / turn, 2)
        : top + down * math.pow((p - turn) / (1 - turn), 2);
    final x = lerpDouble(start.dx, end.dx, Curves.easeInOutSine.transform(p))!;

    // Upright as the digit, then it turns until it lies as the ring runs there.
    final angle = lerpDouble(-math.pi / 2, along, Curves.easeInOut.transform(p))!;
    final wide = lerpDouble(3.2, lerpDouble(small, thick, p)!, grown)!;
    final long = lerpDouble(tall, lerpDouble(tall, thick * 2.3, p)!, grown)!;

    canvas
      ..save()
      ..translate(x, y + crouch)
      ..rotate(angle)
      ..translate(-long / 2, -wide / 2);
    if (amount == 0.5) canvas.clipRect(Rect.fromLTWH(0, -1, long / 2, wide + 2));
    CapsulePainter(
      a: Color.lerp(ink, halves.$1, grown)!,
      b: Color.lerp(ink, halves.$2, grown)!,
      aspect: long / wide,
    ).paint(canvas, Size(long, wide));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DosePainter old) => false;
}
