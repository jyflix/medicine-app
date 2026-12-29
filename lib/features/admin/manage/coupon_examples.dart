import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/coupon_words.dart';

/// What a coupon does to three orders. Every bar is an order, and its end in the second colour is
/// what comes off.
class CouponExamples extends ConsumerWidget {
  const CouponExamples(this.coupon, {super.key});

  final Coupon coupon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    final baskets = exampleBaskets(coupon);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 20,
        children: [
          for (final (i, basket) in baskets.indexed)
            _Example(
              key: ValueKey(i),
              example: exampleOf(coupon, basket, shop),
              kind: coupon.kind,
              longest: baskets.last,
            ),
        ],
      ),
    );
  }
}

class _Example extends StatelessWidget {
  const _Example({super.key, required this.example, required this.kind, required this.longest});

  final CouponExample example;
  final CouponKind kind;
  final Money longest;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, e = example;
    final counts = !e.short.isPositive && !e.idle;
    final result = e.short.isPositive
        ? '${e.short} short'
        : e.idle
        ? kind == CouponKind.freeDelivery
              ? 'Already free'
              : 'Not used'
        : '${e.saves} off';
    // Free delivery comes on top of the basket, everything else out of it.
    final all = kind == CouponKind.freeDelivery ? e.basket + e.saves : e.basket;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Gap.m,
              children: [
                Text('${e.basket} order', style: context.text.bodyMedium),
                Text(
                  result,
                  style: numberStyle(
                    15,
                    weight: FontWeight.w600,
                    color: counts ? pal.ink : pal.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          OrderBar(
            length: all.ratioOf(Money.max(longest, all)),
            off: counts ? e.saves.ratioOf(all) : 0,
            quiet: !counts,
          ),
          Unfold(
            child: switch (e) {
              _ when e.idle && kind != CouponKind.freeDelivery => const _Remark(
                'Free delivery saves more',
                key: ValueKey('idle'),
              ),
              _ when e.losesFreeDelivery => _Remark(
                'Loses free delivery, pays ${e.pays}',
                key: const ValueKey('fee'),
              ),
              _ => null,
            },
          ),
        ],
      ),
    );
  }
}

/// A few words about an order for which more changes than its price.
class _Remark extends StatelessWidget {
  const _Remark(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(words, style: context.text.bodySmall),
  );
}

/// A capsule for a basket, with an end in the second colour. Both parts move to their new place when
/// something changes.
class OrderBar extends StatelessWidget {
  const OrderBar({super.key, required this.length, required this.off, this.quiet = false});

  /// Shares: of the widest bar, and of this one for its end.
  final double length, off;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: length,
      builder: (context, length, _) => Springy(
        target: off,
        builder: (context, off, _) => TweenAnimationBuilder(
          tween: ColorTween(end: quiet ? pal.line : pal.primary),
          duration: Motion.reduced(context) ? Duration.zero : Motion.base,
          builder: (context, color, _) => CustomPaint(
            size: const Size(double.infinity, 16),
            painter: _BarPainter(
              length: length.clamp(0.0, 1.0),
              off: off.clamp(0.0, 1.0),
              track: pal.sunken,
              pays: color!,
              saves: pal.accent,
            ),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.length,
    required this.off,
    required this.track,
    required this.pays,
    required this.saves,
  });

  final double length, off;
  final Color track, pays, saves;

  @override
  void paint(Canvas canvas, Size size) {
    final round = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, round), Paint()..color = track);
    final wide = size.height + (size.width - size.height) * length;
    final basket = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, wide, size.height), round);
    canvas
      ..save()
      ..clipRRect(basket)
      ..drawRect(Offset.zero & size, Paint()..color = pays);
    if (off > 0) {
      final from = wide * (1 - off);
      canvas.drawRect(Rect.fromLTRB(from, 0, wide, size.height), Paint()..color = saves);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      length != old.length ||
      off != old.off ||
      track != old.track ||
      pays != old.pays ||
      saves != old.saves;
}
