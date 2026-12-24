import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';

/// The way to free delivery: an open capsule whose first half grows with the basket, with
/// the scooter riding on its edge. When it reaches the other half, it clicks shut.
class FreeDelivery extends ConsumerWidget {
  const FreeDelivery({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final shop = ref.watch(shopProvider);
    final left = ref.watch(cartViewProvider.select((v) => v.quote.toFreeDelivery));
    ref.listen(cartViewProvider.select((v) => v.quote.toFreeDelivery.isZero), (before, free) {
      if (before == false && free) Haptics.success();
    });
    final done = left.isZero;
    final share = shop.freeDeliveryAbove.minor <= 0
        ? 1.0
        : (1 - left.minor / shop.freeDeliveryAbove.minor).clamp(0.0, 1.0);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Swap(
                alignment: Alignment.centerLeft,
                child: Text(
                  done ? 'Delivery is free' : 'Free delivery',
                  key: ValueKey(done),
                  style: context.text.labelLarge,
                ),
              ),
              Swap(
                alignment: Alignment.centerRight,
                child: done
                    ? Icon(
                        Icons.check_circle_rounded,
                        key: const ValueKey('done'),
                        size: 20,
                        color: pal.good,
                      )
                    : Row(
                        key: const ValueKey('left'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RollingMoney(
                            value: left,
                            style: numberStyle(15, color: pal.ink),
                          ),
                          Text(' to go', style: context.text.bodySmall),
                        ],
                      ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Springy(
            target: share,
            spring: Motion.bouncy,
            builder: (context, filled, scooter) => LayoutBuilder(
              builder: (context, box) => Stack(
                clipBehavior: Clip.none,
                children: [
                  CustomPaint(
                    size: Size(box.maxWidth, 26),
                    painter: _TubePainter(filled: filled, pal: pal),
                  ),
                  Positioned(
                    left: _TubePainter.edge(filled, box.maxWidth) - 29,
                    top: 1.5,
                    child: scooter!,
                  ),
                ],
              ),
            ),
            child: ScooterMark(size: 23, a: pal.onPrimary, b: pal.accent, ink: pal.onPrimary),
          ),
        ],
      ),
    );
  }
}

class _TubePainter extends CustomPainter {
  const _TubePainter({required this.filled, required this.pal});

  final double filled;
  final Pal pal;

  /// The half that waits at the end.
  static const _rest = 30.0;

  /// Where the growing half ends.
  static double edge(double filled, double width) => 38 + (width - _rest - 38) * filled;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final lip = Radius.circular(filled > 0.99 ? 0 : 5);
    // Overshooting, the halves press into each other instead of leaving the tube.
    final x = edge(filled, size.width);
    final whole = RRect.fromRectAndRadius(Offset.zero & size, r);
    final shine = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawRRect(whole, Paint()..color = pal.isDark ? pal.sunken : pal.line)
      ..save()
      ..clipRRect(whole)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          size.width - _rest,
          0,
          size.width,
          size.height,
          topRight: r,
          bottomRight: r,
          topLeft: lip,
          bottomLeft: lip,
        ),
        Paint()..color = pal.accent,
      )
      ..drawLine(Offset(size.width - _rest + 5, 6.5), Offset(size.width - 12, 6.5), shine)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          0,
          0,
          x,
          size.height,
          topLeft: r,
          bottomLeft: r,
          topRight: lip,
          bottomRight: lip,
        ),
        Paint()..color = pal.primary,
      )
      ..drawLine(
        const Offset(12, 6.5),
        Offset((x - 38).clamp(12, size.width), 6.5),
        shine..color = Colors.white.withValues(alpha: 0.28),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_TubePainter old) => filled != old.filled || pal != old.pal;
}
