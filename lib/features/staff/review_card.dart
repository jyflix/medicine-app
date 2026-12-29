import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'even_lines.dart';

/// A review, the product it is about, and the button that hides it from customers.
class ReviewCard extends ConsumerWidget {
  const ReviewCard(this.review, {super.key, required this.now});

  final Review review;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = review, pal = context.pal, words = context.text;
    final product = ref.row(Col.products, r.productId);
    final quiet = r.hidden ? pal.muted : null;
    // It has come to need a prescription since, and what a doctor chooses is not rated.
    final stays = r.hidden && !(product?.mayPromote ?? true);
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: product == null
                ? null
                : () => context.push<void>(Paths.shopProduct(product.id)).ignore(),
            depth: 0.985,
            child: Row(
              children: [
                if (product != null && context.roomy) ...[
                  _Pack(product, dim: r.hidden),
                  const SizedBox(width: Gap.m),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: Gap.xs,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              product?.name ?? 'Deleted product',
                              style: words.titleMedium!.copyWith(color: quiet),
                            ),
                          ),
                          const SizedBox(width: Gap.s),
                          Swap(
                            child: r.hidden
                                ? const Tag('Hidden', key: ValueKey(true), tone: Tone.plain)
                                : Icon(
                                    key: const ValueKey(false),
                                    Icons.chevron_right_rounded,
                                    color: product == null ? Colors.transparent : pal.muted,
                                  ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Opacity(
                            opacity: r.hidden ? 0.5 : 1,
                            child: StarRating(value: r.stars.toDouble(), size: 18),
                          ),
                          const SizedBox(width: 10),
                          Flexible(child: Text(dayLabel(r.createdAt, now), style: words.bodySmall)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (r.text.isNotEmpty) ...[
            const SizedBox(height: Gap.m),
            Align(
              alignment: Alignment.centerLeft,
              child: EvenLines(
                child: Text(r.text, style: words.bodyLarge!.copyWith(color: quiet)),
              ),
            ),
          ],
          const SizedBox(height: Gap.m),
          Row(
            children: [
              Expanded(child: Text(r.userName, style: words.bodySmall)),
              const SizedBox(width: Gap.m),
              if (stays)
                Flexible(child: Text('Needs a prescription', style: words.bodySmall))
              else
                CapsuleButton(
                  label: r.hidden ? 'Show' : 'Hide',
                  icon: r.hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                  tone: ButtonTone.soft,
                  small: true,
                  expand: false,
                  celebrate: false,
                  onPressed: () => ref.read(apiProvider).setReviewHidden(r.id, !r.hidden),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The product, on the well its pictures have in the shop.
class _Pack extends StatelessWidget {
  const _Pack(this.product, {required this.dim});

  final Product product;
  final bool dim;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: context.pal.sunken, borderRadius: Corner.small),
    child: Padding(
      padding: const EdgeInsets.all(5),
      child: Opacity(opacity: dim ? 0.5 : 1, child: MedicineArt.product(product, size: 42)),
    ),
  );
}
