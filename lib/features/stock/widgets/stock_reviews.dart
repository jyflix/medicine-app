import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/shelf.dart' show reviewsProvider;

/// What customers think of a product, in one line that opens into their own words.
class StockReviews extends ConsumerWidget {
  const StockReviews(this.product, {super.key});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reviewsProvider(product.id));
    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.star_rounded,
          title: 'Reviews',
          subtitle: all.isEmpty ? 'Nobody has reviewed it yet' : count(all.length, 'review'),
          value: product.ratingCount == 0 ? null : product.rating.toStringAsFixed(1),
          onTap: all.isEmpty
              ? null
              : () => showAppSheet<void>(
                  context,
                  title: count(all.length, 'review'),
                  tall: true,
                  padding: EdgeInsets.zero,
                  builder: (_) => _All(product.id),
                ).ignore(),
        ),
      ],
    );
  }
}

class _All extends ConsumerWidget {
  const _All(this.productId);

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reviewsProvider(productId));
    final now = ref.watch(clockProvider)();
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.xl),
      itemCount: all.length,
      separatorBuilder: (_, _) =>
          const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
      itemBuilder: (context, i) {
        final r = all[i];
        return MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                children: [
                  Expanded(child: Text(r.userName, style: context.text.titleSmall)),
                  const SizedBox(width: Gap.s),
                  Text(dayLabel(r.createdAt, now), style: context.text.bodySmall),
                ],
              ),
              StarRating(value: r.stars.toDouble(), size: 14),
              if (r.text.isNotEmpty) Text(r.text, style: context.text.bodyMedium),
            ],
          ),
        );
      },
    );
  }
}
