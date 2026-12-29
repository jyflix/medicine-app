import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/reviews.dart';
import '../../common/shelf.dart' show reviewsProvider;

/// What customers think of a product, in one line that opens into their own words.
class StockReviews extends ConsumerWidget {
  const StockReviews(this.product, {super.key});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Whoever reported all of them still sees the stars.
    final readable = ref.watch(reviewsProvider(product.id)).isNotEmpty, p = product;
    return PanelRow(
      icon: Icons.star_rounded,
      title: 'Reviews',
      value: p.ratingCount == 0 ? 'None' : '${p.rating.toStringAsFixed(1)} (${p.ratingCount})',
      onTap: readable ? () => showAllReviews(context, p.id).ignore() : null,
    );
  }
}
