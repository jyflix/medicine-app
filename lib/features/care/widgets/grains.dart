import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Sends what was inside a capsule up into the ring that counts the doses of the day.
abstract final class GrainFlight {
  /// The grains leave [from] in the medicine's [own] colours and take on those of the [ring] on
  /// the way. [to] is asked again on every frame, because the page may scroll under them.
  ///
  /// [onLand] runs once, as the first of them arrive. When less movement is asked for nothing
  /// flies, and it runs at once.
  static Future<void> launch(
    BuildContext context, {
    required Offset from,
    required Offset Function() to,
    required (Color, Color) own,
    required (Color, Color) ring,
    required VoidCallback onLand,
  }) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || Motion.reduced(context)) return onLand();
    final run = AnimationController(vsync: overlay, duration: const Duration(milliseconds: 860));
    var landed = false;
    void land() {
      if (landed || run.value < _GrainPainter.firstLanding) return;
      landed = true;
      onLand();
    }

    run.addListener(land);
    final entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _GrainPainter(run, from: from, to: to, own: own, ring: ring),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    await run.forward().orCancel.catchError((_) {});
    if (!landed) onLand();
    entry
      ..remove()
      ..dispose();
    run.dispose();
  }
}

/// One grain: when it leaves, how far to the side it swings and how big it is.
typedef _Grain = ({double wait, double side, double rise, double size, Offset seat});

class _GrainPainter extends CustomPainter {
  _GrainPainter(
    this.run, {
    required this.from,
    required this.to,
    required this.own,
    required this.ring,
  }) : super(repaint: run);

  final Animation<double> run;
  final Offset from;
  final Offset Function() to;
  final (Color, Color) own, ring;

  /// How long the last grain waits before it leaves.
  static const _spread = 0.3;

  /// The first ones are nearly there by now.
  static const firstLanding = (1 - _spread) * 0.94;

  static final List<_Grain> _grains = [
    for (var i = 0, r = math.Random(11); i < 18; i++)
      (
        wait: _spread * i / 17,
        side: (i.isEven ? 1 : -1) * (0.25 + r.nextDouble() * 0.75),
        rise: 0.5 + r.nextDouble() * 0.5,
        size: 2.2 + r.nextDouble() * 2.4,
        seat: Offset((r.nextDouble() * 2 - 1) * 11, (r.nextDouble() * 2 - 1) * 8),
      ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final end = to(), away = (end - from).distance;
    for (final (i, g) in _grains.indexed) {
      final t = ((run.value - g.wait) / (1 - _spread)).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1) continue;
      // Thrown out of the capsule, then drawn in from the side, so the stream has a belly.
      final start = from + g.seat;
      final a = start + Offset(g.side * 46, -away * 0.22 * g.rise - 26);
      final b = end + Offset(g.side * 26, away * 0.2 * g.rise + 12);
      final p = const Cubic(0.36, 0.02, 0.5, 1).transform(t), u = 1 - p;
      final at =
          start * (u * u * u) + a * (3 * u * u * p) + b * (3 * u * p * p) + end * (p * p * p);
      final born = (t / 0.1).clamp(0.0, 1.0), gone = ((t - 0.88) / 0.12).clamp(0.0, 1.0);
      final colour = Color.lerp(
        i.isEven ? own.$1 : own.$2,
        i.isEven ? ring.$1 : ring.$2,
        ((p - 0.45) / 0.4).clamp(0, 1),
      )!;
      canvas.drawCircle(at, g.size * born * (1 - gone * 0.7), Paint()..color = colour);
    }
  }

  @override
  bool shouldRepaint(_GrainPainter old) => false;
}

/// Where dose [i] of [total] starts to fill in a [DoseRing] of this [size], measured from its
/// top left corner. Grains land here, because this is where the colour pours in.
Offset ringMouth(int i, int total, double size) {
  // The same measures as the ring itself.
  final edge = size / 2 - math.max(3, size * 0.03), least = math.max(1, total);
  final thick = math.min(size * 0.135, math.pi * 2 * edge * 0.86 / least * 0.62);
  return Offset(size / 2, size / 2) +
      Offset.fromDirection(-math.pi / 2 + math.pi * 2 * (i + 0.22) / least, edge - thick / 2);
}
