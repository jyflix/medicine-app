import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'motion.dart';

/// Draws the two-tone capsule at the centre of everything: the logo, the loader, the
/// button while it works. [split] pulls the halves apart, 0 closed to 1 wide open.
class CapsulePainter extends CustomPainter {
  const CapsulePainter({
    required this.a,
    required this.b,
    this.split = 0,
    this.angle = 0,
    this.aspect = 2.3,
    this.grains = 0,
    this.gloss = true,
    this.opacity = 1,
  });

  /// Left half, or the lower half when tilted the usual way.
  final Color a;
  final Color b;
  final double split;

  /// Radians, clockwise.
  final double angle;

  /// Length over thickness when closed.
  final double aspect;

  /// How much of the medicine inside shows between the halves, 0 to 1.
  final double grains;

  /// Whether light falls on it, so that it looks solid. Without it the halves are flat.
  final bool gloss;
  final double opacity;

  static final _grains = [
    for (var i = 0, r = math.Random(4); i < 9; i++)
      (x: r.nextDouble() * 2 - 1, y: r.nextDouble() * 2 - 1, size: 0.05 + r.nextDouble() * 0.05),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Size the capsule so it still fits the box at this angle.
    final c = math.cos(angle).abs(), s = math.sin(angle).abs();
    final reach = 1 + split * 0.42;
    final spanX = (aspect * reach - 1) * c + 1, spanY = (aspect * reach - 1) * s + 1;
    final thick = math.min(size.width / spanX, size.height / spanY);
    final half = thick * aspect / 2, r = thick / 2;
    final gap = thick * aspect * 0.42 * split / 2;

    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(angle);

    if (grains > 0 && split > 0.02) {
      for (final (i, g) in _grains.indexed) {
        final paint = Paint()..color = (i.isEven ? a : b).withValues(alpha: opacity * grains);
        canvas.drawCircle(
          Offset(g.x * (gap + r * 0.35), g.y * r * 0.66),
          thick * g.size * (0.5 + 0.5 * grains),
          paint,
        );
      }
    }
    // Closed, one half reaches a little under the other, or the page shines through the seam.
    final tuck = opacity < 1 ? 0.0 : math.max(0.0, 0.8 - gap);
    _half(canvas, Rect.fromLTRB(-half - gap, -r, tuck - gap, r), a, left: true, r: r);
    _half(canvas, Rect.fromLTRB(gap, -r, half + gap, r), b, left: false, r: r);
    canvas.restore();
  }

  void _half(Canvas canvas, Rect box, Color color, {required bool left, required double r}) {
    final lip = Radius.circular(r * 0.16 * split.clamp(0, 1));
    final cap = Radius.circular(r);
    final shape = left
        ? RRect.fromRectAndCorners(
            box,
            topLeft: cap,
            bottomLeft: cap,
            topRight: lip,
            bottomRight: lip,
          )
        : RRect.fromRectAndCorners(
            box,
            topRight: cap,
            bottomRight: cap,
            topLeft: lip,
            bottomLeft: lip,
          );
    canvas.drawRRect(shape, Paint()..color = color.withValues(alpha: color.a * opacity));
    if (!gloss) return;
    canvas
      ..save()
      ..clipRRect(shape);
    // A soft underside and a bright line on top make it read as a solid object.
    final under = Path()
      ..addRect(box.inflate(1))
      ..addRRect(
        RRect.fromRectAndRadius(box.inflate(r).translate(0, -r * 1.36), Radius.circular(r * 2)),
      )
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(under, Paint()..color = Colors.black.withValues(alpha: 0.10 * opacity));
    final shine = Paint()
      ..color = Colors.white.withValues(alpha: 0.42 * opacity)
      ..strokeWidth = r * 0.2
      ..strokeCap = StrokeCap.round;
    final y = box.top + r * 0.46;
    canvas
      ..drawLine(
        Offset(box.left + (left ? r * 0.72 : r * 0.24), y),
        Offset(box.right - (left ? r * 0.24 : r * 0.72), y),
        shine,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(CapsulePainter old) =>
      a != old.a ||
      b != old.b ||
      split != old.split ||
      angle != old.angle ||
      aspect != old.aspect ||
      grains != old.grains ||
      gloss != old.gloss ||
      opacity != old.opacity;
}

/// The brand mark, still. Uses the current role's colours unless told otherwise.
class CapsuleMark extends StatelessWidget {
  const CapsuleMark({
    super.key,
    this.size = 48,
    this.split = 0,
    this.angle = -math.pi / 4,
    this.a,
    this.b,
  });

  final double size;
  final double split;
  final double angle;
  final Color? a;
  final Color? b;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: CapsulePainter(
      a: a ?? context.pal.primary,
      b: b ?? context.pal.accent,
      split: split,
      grains: split,
      angle: angle,
    ),
  );
}

/// The waiting animation: the capsule opens, tumbles half a turn and clicks shut. Uses the current
/// role's colours unless told otherwise.
class CapsuleLoader extends StatelessWidget {
  const CapsuleLoader({super.key, this.size = 40, this.a, this.b, this.label = 'Loading'});

  final double size;
  final Color? a;
  final Color? b;
  final String label;

  /// Where the halves are at [t], from 0 to 1 through one tumble.
  static ({double split, double turn}) pose(double t) {
    final open = t < 0.5
        ? Motion.out.transform((t / 0.5).clamp(0, 1))
        : 1 - Motion.travel.transform(((t - 0.5) / 0.32).clamp(0, 1));
    final turn = Motion.travel.transform(((t - 0.16) / 0.6).clamp(0, 1));
    return (split: open, turn: turn);
  }

  /// Seconds for one tumble.
  static const period = 1.25;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Ambient(
      rest: period * 0.3,
      builder: (context, seconds, _) {
        final beat = seconds / period;
        final (:split, :turn) = pose(beat % 1);
        return CustomPaint(
          size: Size.square(size),
          painter: CapsulePainter(
            a: a ?? context.pal.primary,
            b: b ?? context.pal.accent,
            split: split,
            grains: split,
            angle: -math.pi / 4 + math.pi * (beat.floor() + turn),
          ),
        );
      },
    ),
  );
}

/// A check mark that draws itself as [t] goes from 0 to 1.
class CheckPainter extends CustomPainter {
  const CheckPainter({required this.t, required this.color, this.width = 0.13});

  final double t;
  final Color color;

  /// Line width as a share of the box.
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final path = Path()
      ..moveTo(size.width * 0.2, size.height * 0.53)
      ..lineTo(size.width * 0.42, size.height * 0.74)
      ..lineTo(size.width * 0.8, size.height * 0.3);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t.clamp(0, 1)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(CheckPainter old) => t != old.t || color != old.color || width != old.width;
}
