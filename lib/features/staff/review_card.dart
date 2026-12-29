import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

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
