// Products on a page: in a grid, in a list, or side by side in a row that scrolls.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import 'glide.dart';
import 'product_card.dart';

/// Products in a grid that gains columns with the width, as a sliver. With very large text it turns
/// into a list, because whole words do not fit on a card then.
class ShelfGrid extends StatelessWidget {
  const ShelfGrid({
    super.key,
    required this.products,
    this.least,
    this.leaving = const {},
    this.corner,
  });

  final List<Product> products;

  /// Only the first few of them, and as many more as it takes to fill the last row.
  final int? least;

  /// Ids of products on their way out. They shrink away while they are still in [products].
  final Set<String> leaving;

  /// Something for the corner of each picture.
  final Widget Function(Product product)? corner;

  static const double _gap = 14;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) > 13.5) {
      return ShelfList(
        products: [...products.take(least ?? products.length)],
        leaving: leaving,
        corner: corner,
      );
    }
    return SliverWidthBuilder(
      builder: (context, wide) {
        final across = math.max(2, (wide + _gap) ~/ (160 + _gap));
        final width = (wide - _gap * (across - 1)) / across;
        final least = this.least;
        final shown = least == null
            ? products
            : [...products.take((least / across).ceil() * across)];
        return SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: across,
            crossAxisSpacing: _gap,
            mainAxisSpacing: Gap.xl,
            mainAxisExtent: ProductCard.heightFor(context, width),
          ),
          delegate: _gliding(
            shown,
            leaving,
            (p) => ProductCard(product: p, corner: corner?.call(p)),
          ),
        );
      },
    );
  }
}

/// Products under each other, as a sliver.
class ShelfList extends StatelessWidget {
  const ShelfList({
    super.key,
    required this.products,
    this.query = '',
    this.leaving = const {},
    this.corner,
    this.onUse,
  });

  final List<Product> products;

  /// What was typed to find them.
  final String query;

  /// Both as in [ShelfGrid].
  final Set<String> leaving;
  final Widget Function(Product product)? corner;

  /// One of them was opened or put into the basket.
  final VoidCallback? onUse;

  @override
  Widget build(BuildContext context) => SliverList(
    delegate: _gliding(
      products,
      leaving,
      (p) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: ProductRow(product: p, query: query, corner: corner?.call(p), onUse: onUse),
      ),
    ),
  );
}

/// Builds only what is on the screen, and lets what stays travel to its new place.
SliverChildBuilderDelegate _gliding(
  List<Product> products,
  Set<String> leaving,
  Widget Function(Product) build,
) {
  final places = {for (final (i, p) in products.indexed) p.id: i};
  return SliverChildBuilderDelegate(
    (context, i) => Glide(
      key: ValueKey(products[i].id),
      child: Springy(
        target: leaving.contains(products[i].id) ? 0 : 1,
        builder: (context, t, child) => Opacity(
          opacity: t.clamp(0, 1),
          child: Transform.scale(scale: 0.8 + 0.2 * t, child: child),
        ),
        child: build(products[i]),
      ),
    ),
    childCount: products.length,
    findChildIndexCallback: (key) => places[(key as ValueKey<String>).value],
    addRepaintBoundaries: false,
  );
}

/// A few products side by side, running off both edges of the page.
class ShelfRow extends StatelessWidget {
  const ShelfRow({super.key, required this.products});

  final List<Product> products;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final width = 164 * scale.clamp(1.0, 1.5);
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: ProductCard.heightFor(context, width),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: pageInset(box.maxWidth)),
          itemCount: products.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (_, i) => SizedBox(
            width: width,
            child: ProductCard(key: ValueKey(products[i].id), product: products[i]),
          ),
        ),
      ),
    );
  }
}
