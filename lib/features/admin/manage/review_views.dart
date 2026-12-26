import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'review_facts.dart';

/// The average, and how many reviews gave each number of stars. A tap on a bar shows those.
class ReviewSpread extends StatelessWidget {
  const ReviewSpread(this.facts, {super.key, required this.stars, required this.onStars});

  final ReviewFacts facts;

  /// The bar that was tapped, or null.
  final int? stars;
  final ValueChanged<int?> onStars;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.textScalerOf(context).scale(16) < 23;
    final most = facts.spread.reduce((a, b) => a > b ? a : b);
    final figure = Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '${facts.average.toStringAsFixed(1)} out of 5 stars, from ${count(facts.shown, 'review')}',
      child: Column(
        children: [
          _Average(facts.average),
          const SizedBox(height: 4),
          StarRating(value: facts.average, size: 17),
          const SizedBox(height: 5),
          Text(count(facts.shown, 'review'), style: context.text.bodySmall),
        ],
      ),
    );
    final bars = Column(
      children: [
        for (var n = 5; n >= 1; n--)
          _Bar(
            stars: n,
            reviews: facts.spread[n - 1],
            share: most == 0 ? 0 : facts.spread[n - 1] / most,
            chosen: stars == n,
            quiet: stars != null && stars != n,
            onTap: () => onStars(stars == n ? null : n),
          ),
      ],
    );
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
      child: wide
          ? Row(
              children: [
                figure,
                const SizedBox(width: 14),
                Expanded(child: bars),
              ],
            )
          : Column(spacing: Gap.m, children: [figure, bars]),
    );
  }
}

/// The average rolls to its new value when a review is hidden.
class _Average extends StatelessWidget {
  const _Average(this.value);

  final double value;

  @override
  Widget build(BuildContext context) {
    final style = numberStyle(46, color: context.pal.ink), tenths = (value * 10).round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RollingNumber(value: tenths ~/ 10, style: style, suffix: '.'),
        RollingNumber(value: tenths % 10, style: style),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.stars,
    required this.reviews,
    required this.share,
    required this.chosen,
    required this.quiet,
    required this.onTap,
  });

  final int stars, reviews;
  final double share;
  final bool chosen, quiet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, small = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final style = numberStyle(14, weight: FontWeight.w600, color: chosen ? pal.onSoft : pal.ink);
    return Pressable(
      onTap: onTap,
      depth: 0.97,
      shape: const StadiumBorder(),
      selected: chosen,
      label: '${count(stars, 'star')}, ${count(reviews, 'review')}',
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: chosen ? pal.soft : pal.soft.withValues(alpha: 0),
        ),
        child: Row(
          children: [
            Text('$stars', textScaler: small, style: style),
            const SizedBox(width: 3),
            Icon(Icons.star_rounded, size: 15, color: chosen ? pal.onSoft : pal.muted),
            const SizedBox(width: 9),
            Expanded(
              child: Springy(
                target: share,
                from: 0,
                builder: (context, t, _) => CustomPaint(
                  size: const Size.fromHeight(12),
                  painter: _BarPainter(
                    t: t.clamp(0, 1),
                    empty: reviews == 0,
                    color: quiet ? Color.lerp(pal.primary, pal.surface, 0.6)! : pal.primary,
                    track: chosen ? pal.surface : pal.sunken,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 9),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 22),
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: 1,
                child: RollingNumber(value: reviews, style: style),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.t,
    required this.empty,
    required this.color,
    required this.track,
  });

  final double t;
  final bool empty;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final round = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, round), Paint()..color = track);
    if (empty) return;
    // The smallest bar is still a round dot.
    final wide = size.height + (size.width - size.height) * t;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & Size(wide, size.height), round),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      t != old.t || empty != old.empty || color != old.color || track != old.track;
}

/// A review, the product it is about, and the button that hides it from customers.
class ReviewCard extends ConsumerWidget {
  const ReviewCard(this.review, {super.key, required this.now});

  final Review review;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = review, pal = context.pal;
    final product = ref.row(Col.products, r.productId);
    final quiet = r.hidden ? pal.muted : null;
    // It has come to need a prescription since, and what a doctor chooses is not rated.
    final stays = r.hidden && !(product?.mayPromote ?? true);
    final roomy = MediaQuery.textScalerOf(context).scale(16) < 25;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            onTap: product == null
                ? null
                : () => context.push<void>(Paths.shopProduct(product.id)).ignore(),
            depth: 0.985,
            label: product == null ? null : 'Open ${product.name}',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  if (product != null && roomy) ...[
                    MedicineArt.product(product, size: 44),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      product?.name ?? 'A product that is gone',
                      style: context.text.titleMedium!.copyWith(color: quiet),
                    ),
                  ),
                  if (product != null) Icon(Icons.chevron_right_rounded, color: pal.muted),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Opacity(
                opacity: r.hidden ? 0.5 : 1,
                child: StarRating(value: r.stars.toDouble(), size: 17),
              ),
              Text('${r.userName}, ${dayLabel(r.createdAt, now)}', style: context.text.bodySmall),
            ],
          ),
          if (r.text.isNotEmpty) ...[
            const SizedBox(height: Gap.s),
            Text(r.text, style: context.text.bodyLarge!.copyWith(color: quiet)),
          ],
          const SizedBox(height: Gap.s),
          Row(
            children: [
              Expanded(
                child: Swap(
                  alignment: Alignment.centerLeft,
                  child: r.hidden
                      ? Row(
                          key: const ValueKey(true),
                          children: [
                            Icon(Icons.visibility_off_rounded, size: 17, color: pal.muted),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                stays
                                    ? 'Hidden, because it needs a prescription now'
                                    : 'Only ${r.userName.split(' ').first} still sees it',
                                style: context.text.bodySmall,
                              ),
                            ),
                          ],
                        )
                      : const SizedBox(key: ValueKey(false), width: double.infinity),
                ),
              ),
              if (!stays) ...[
                const SizedBox(width: Gap.s),
                CapsuleButton(
                  label: r.hidden ? 'Show again' : 'Hide',
                  tone: ButtonTone.soft,
                  small: true,
                  expand: false,
                  celebrate: false,
                  onPressed: () => ref.read(apiProvider).setReviewHidden(r.id, !r.hidden),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
