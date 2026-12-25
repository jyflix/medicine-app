import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// The measures of a dose's capsule.
abstract final class CapsuleSize {
  static const thick = 28.0;

  /// The proportions every capsule in the app has.
  static const long = thick * 2.3;
}

/// A capsule on its side that can be pulled open, burst, thinned out and put back together.
class DoseCapsulePainter extends CustomPainter {
  const DoseCapsulePainter({
    required this.a,
    required this.b,
    this.gap = 0,
    this.pop = 0,
    this.skipped = false,
    required this.pocket,
    required this.check,
    required this.line,
    this.faint = false,
  });

  final Color a, b;

  /// Pixels between the halves. The left one stays where it is.
  final double gap;

  /// 0 is the capsule, 1 is what is left of it.
  final double pop;
  final bool skipped;

  /// The empty place a taken capsule leaves, and the check in it.
  final Color pocket, check;

  /// The thin line a skipped one leaves.
  final Color line;

  /// Still sealed: a dose of a day that has not come.
  final bool faint;

  static const _thick = CapsuleSize.thick, _long = CapsuleSize.long;

  /// How far a kit capsule opens at a split of 1, as a share of its length.
  static const _reach = 0.42;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(0, (size.height - _thick) / 2);
    if (pop <= 0) {
      _whole(canvas, gap, faint ? 0.5 : 1);
    } else if (skipped) {
      _thinned(canvas, Motion.travel.transform(pop));
    } else {
      _pocket(canvas);
      _burst(canvas);
    }
    canvas.restore();
  }

  void _whole(Canvas canvas, double gap, double opacity) => CapsulePainter(
    a: a,
    b: b,
    split: gap / (_long * _reach),
    grains: (gap / 20).clamp(0, 1),
    opacity: opacity,
  ).paint(canvas, Size(_long + gap, _thick));

  /// Both halves swing outwards, drop and fade.
  void _burst(Canvas canvas) {
    // First they are flung open, so a quick tap also shows the capsule coming apart.
    final open = Motion.out.transform((pop / 0.24).clamp(0, 1));
    final wide = lerpDouble(gap, math.max(gap, 26), open)!;
    final fall = ((pop - 0.12) / 0.56).clamp(0.0, 1.0);
    if (fall >= 1) return;
    final fade = 1 - Curves.easeIn.transform(((fall - 0.25) / 0.75).clamp(0, 1));
    final drop = fall * fall * 40 - math.sin(fall * math.pi) * 9;
    _half(canvas, Offset(_long / 4 - fall * 12, _thick / 2 + drop), -fall * 1.1, fade, left: true);
    _half(
      canvas,
      Offset(_long * 0.75 + wide + fall * 16, _thick / 2 + drop * 0.9),
      fall * 1.3,
      fade,
      left: false,
    );
  }

  /// One half, turned round its own middle. The kit draws both at once, so the other is cut off.
  void _half(Canvas canvas, Offset middle, double angle, double opacity, {required bool left}) {
    const apart = _long * _reach, whole = _long + apart;
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(angle)
      ..translate((left ? 1 : -1) * (_long / 4 + apart / 2), 0)
      ..clipRect(
        left
            ? const Rect.fromLTRB(-whole, -_thick, 0, _thick)
            : const Rect.fromLTRB(0, -_thick, whole, _thick),
      )
      ..translate(-whole / 2, -_thick / 2);
    CapsulePainter(a: a, b: b, split: 1, opacity: opacity).paint(canvas, const Size(whole, _thick));
    canvas.restore();
  }

  void _pocket(Canvas canvas) {
    final grow = ((pop - 0.3) / 0.45).clamp(0.0, 1.0);
    if (grow <= 0) return;
    final scale = lerpDouble(0.5, 1, Motion.pop.transform(grow))!;
    const middle = Offset(_long / 2, _thick / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: middle, width: _long * scale, height: _thick * scale),
        const Radius.circular(_thick / 2),
      ),
      Paint()..color = pocket.withValues(alpha: pocket.a * grow),
    );
    const mark = Size.square(22);
    canvas
      ..save()
      ..translate(middle.dx - mark.width / 2, middle.dy - mark.height / 2);
    CheckPainter(t: ((pop - 0.46) / 0.42).clamp(0, 1), color: check).paint(canvas, mark);
    canvas.restore();
  }

  void _thinned(Canvas canvas, double t) {
    if (t < 1) {
      canvas
        ..save()
        ..translate(0, _thick / 2)
        ..scale(1, lerpDouble(1, 0.18, t)!)
        ..translate(0, -_thick / 2);
      _whole(canvas, 0, 1 - t);
      canvas.restore();
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(_long / 2, _thick / 2),
          width: lerpDouble(_long, 26, t)!,
          height: 5,
        ),
        const Radius.circular(2.5),
      ),
      Paint()..color = line.withValues(alpha: line.a * t),
    );
  }

  @override
  bool shouldRepaint(DoseCapsulePainter old) =>
      a != old.a ||
      b != old.b ||
      gap != old.gap ||
      pop != old.pop ||
      skipped != old.skipped ||
      pocket != old.pocket ||
      check != old.check ||
      line != old.line ||
      faint != old.faint;
}
