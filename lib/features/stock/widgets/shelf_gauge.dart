import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/shelves.dart';

/// A capsule that is as full as the shelf. The front half is what is left, and it turns red
/// when it is time to buy more. Say the number beside it: the picture alone tells nobody
/// enough.
class ShelfGauge extends StatelessWidget {
  const ShelfGauge({
    super.key,
    required this.product,
    required this.now,
    this.size = const Size(52, 14),
  });

  final Product product;
  final DateTime now;
  final Size size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Springy(
      target: product.fullnessOn(now),
      spring: Motion.bouncy,
      builder: (context, full, _) => CustomPaint(
        size: size,
        painter: _GaugePainter(full: full.clamp(0, 1), low: product.isLowOn(now), pal: context.pal),
      ),
    ),
  );
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({required this.full, required this.low, required this.pal});

  final double full;
  final bool low;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final shell = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2));
    canvas
      ..save()
      ..clipRRect(shell)
      ..drawColor(low ? pal.badSoft : pal.sunken, BlendMode.srcOver);
    if (full > 0) {
      // Even the last unit is worth a visible drop.
      final to = math.max(full * w, h * 0.42);
      final gap = full < 1 ? h * 0.12 : 0.0;
      canvas.drawRect(Rect.fromLTRB(0, 0, to, h), Paint()..color = low ? pal.bad : pal.primary);
      if (gap > 0) {
        canvas.drawRect(Rect.fromLTWH(to, 0, gap, h), Paint()..color = pal.surface);
      }
      if (to > h * 1.3) {
        canvas.drawLine(
          Offset(h * 0.5, h * 0.3),
          Offset(to - h * 0.45, h * 0.3),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.4)
            ..strokeWidth = h * 0.13
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GaugePainter old) => full != old.full || low != old.low || pal != old.pal;
}

/// How many are left, with the capsule under it.
class ShelfCount extends StatelessWidget {
  const ShelfCount({super.key, required this.product, required this.now});

  final Product product;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final left = product.stockOn(now), low = product.isLowOn(now);
    return Semantics(
      label: left == 0 ? 'Out of stock' : '$left in stock${low ? ', low' : ''}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.6,
            child: RollingNumber(
              value: left,
              style: numberStyle(22, color: low ? pal.bad : pal.ink),
            ),
          ),
          const SizedBox(height: 4),
          ShelfGauge(product: product, now: now),
        ],
      ),
    );
  }
}
