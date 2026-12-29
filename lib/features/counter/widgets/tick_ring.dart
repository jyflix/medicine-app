import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A round box that fills up when it is ticked, and the check draws itself.
class TickRing extends StatelessWidget {
  const TickRing(this.on, {super.key, this.size = 36});

  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: on ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, _) => CustomPaint(
        size: Size.square(size),
        painter: _RingPainter(
          t: t,
          ring: pal.muted.withValues(alpha: 0.7),
          fill: pal.primary,
          ink: pal.onPrimary,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.t, required this.ring, required this.fill, required this.ink});

  final double t;
  final Color ring, fill, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.drawCircle(
      middle,
      r - 1.25,
      Paint()
        ..color = Color.lerp(ring, fill, t.clamp(0, 1))!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    if (t <= 0) return;
    canvas
      ..drawCircle(middle, r * t, Paint()..color = fill)
      ..save()
      ..translate(size.width * 0.21, size.height * 0.21);
    CheckPainter(t: part(t, 0.35, 1), color: ink).paint(canvas, size * 0.58);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) => t != old.t || ring != old.ring || fill != old.fill;
}
