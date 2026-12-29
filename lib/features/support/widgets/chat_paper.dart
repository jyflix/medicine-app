import 'dart:math' as math;
import 'dart:typed_data' show Float64List;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// What a conversation is written on: the colour of the page, with faint drawings of what lies on
/// the shelves of a pharmacy. It is drawn once and lies still, so it never takes the eye away from
/// the messages.
class ChatPaper extends StatelessWidget {
  const ChatPaper({super.key});

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        painter: _Drawings(pal.muted.withValues(alpha: pal.isDark ? 0.11 : 0.13)),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _Drawings extends CustomPainter {
  const _Drawings(this.color);

  final Color color;

  /// How far they are apart, and how far a corner is from the middle of the smallest one.
  static const _across = 60.0, _down = 52.0, _least = 10.0;

  static final _kinds = [_capsule, _heart, _bottle, _leaf, _tablet, _drop, _cross];

  // Each of them fits into a square from -1 to 1.

  static final _capsule = Path()
    ..addRRect(RRect.fromLTRBR(-1, -0.45, 1, 0.45, const Radius.circular(0.45)))
    ..moveTo(0, -0.45)
    ..lineTo(0, 0.45);

  static final _tablet = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 0.74))
    ..moveTo(-0.36, 0)
    ..lineTo(0.36, 0);

  static final _cross = Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromLTRBR(-0.27, -0.8, 0.27, 0.8, const Radius.circular(0.16))),
    Path()..addRRect(RRect.fromLTRBR(-0.8, -0.27, 0.8, 0.27, const Radius.circular(0.16))),
  );

  static final _drop = Path()
    ..moveTo(0, -0.95)
    ..cubicTo(0.18, -0.5, 0.62, -0.1, 0.62, 0.3)
    ..arcToPoint(const Offset(-0.62, 0.3), radius: const Radius.circular(0.62))
    ..cubicTo(-0.62, -0.1, -0.18, -0.5, 0, -0.95)
    ..close();

  static final _leaf = Path()
    ..moveTo(-0.72, 0.78)
    ..cubicTo(-1, -0.3, -0.1, -0.85, 0.85, -0.85)
    ..cubicTo(0.9, 0.2, 0.2, 0.95, -0.72, 0.78)
    ..quadraticBezierTo(-0.1, 0.2, 0.28, -0.26);

  static final _heart = Path()
    ..moveTo(0, 0.78)
    ..cubicTo(-1.05, 0.1, -0.95, -0.74, -0.44, -0.74)
    ..cubicTo(-0.16, -0.74, 0, -0.54, 0, -0.36)
    ..cubicTo(0, -0.54, 0.16, -0.74, 0.44, -0.74)
    ..cubicTo(0.95, -0.74, 1.05, 0.1, 0, 0.78)
    ..close();

  static final _bottle = Path()
    ..addRRect(RRect.fromLTRBR(-0.54, -0.36, 0.54, 0.95, const Radius.circular(0.2)))
    ..addRRect(RRect.fromLTRBR(-0.34, -0.95, 0.34, -0.36, const Radius.circular(0.1)))
    ..moveTo(-0.54, 0.12)
    ..lineTo(0.54, 0.12);

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5;
    for (var row = 0; row * _down < size.height + _down; row++) {
      for (var column = 0; column * _across < size.width + _across; column++) {
        // The same dice for the same place, so that every page looks alike.
        final dice = math.Random(row * 61 + column), half = _least + dice.nextDouble() * 2.5;
        final middle = Offset(
          (column + (row.isOdd ? 0.5 : 0)) * _across + dice.nextDouble() * 14 - 7,
          row * _down + dice.nextDouble() * 12 - 6,
        );
        final turn = dice.nextDouble() * 1.6 - 0.8;
        // Two that are alike never stand side by side.
        final kind = _kinds[(row * 3 + column * 2) % _kinds.length];
        canvas.drawPath(kind.transform(_placed(middle, turn, half)), pen);
      }
    }
  }

  static Float64List _placed(Offset middle, double turn, double half) {
    final c = math.cos(turn) * half, s = math.sin(turn) * half;
    return Float64List.fromList([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, middle.dx, middle.dy, 0, 1]);
  }

  @override
  bool shouldRepaint(_Drawings old) => old.color != color;
}
