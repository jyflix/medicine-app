import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/reviews.dart';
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
          subtitle: all.isNotEmpty
              ? count(all.length, 'review')
              // Whoever reported all of them still sees the stars.
              : product.ratingCount > 0
              ? 'Nothing else to read here'
              : 'Nobody has reviewed it yet',
          value: product.ratingCount == 0 ? null : product.rating.toStringAsFixed(1),
          onTap: all.isEmpty ? null : () => showAllReviews(context, product.id).ignore(),
        ),
      ],
    );
  }
}
