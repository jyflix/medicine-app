import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Opens the page of a product: the one in the shop window for customers, the one on the shelf
/// for the people behind the counter. Nobody else has products on their phone.
void _open(BuildContext context, WidgetRef ref, Product product) => context
    .push<void>(
      ref.read(roleProvider) == Role.customer
          ? Paths.product(product.id)
          : Paths.shopProduct(product.id),
    )
    .ignore();

String _named(Product p) => '${p.name}, ${p.pack}, ${p.price}';

/// A product that somebody shows in a message, the way it stands on the shelf.
class ProductCard extends ConsumerWidget {
  const ProductCard(this.product, {super.key});

  final Product product;

  /// As wide as a photo with a little more, so the name has room beside the picture.
  static const width = 270.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.text, roomy = context.roomy;
    final picture = MedicineArt.product(product, size: 58);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.name, style: roomy ? text.titleMedium : text.titleSmall),
        Text(product.pack, style: text.bodySmall),
        const SizedBox(height: 3),
        Text('${product.price}', style: text.titleSmall),
      ],
    );
    return SizedBox(
      width: width,
      child: Panel(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
        onTap: () => _open(context, ref, product),
        label: _named(product),
        // Large letters take the whole width.
        child: roomy
            ? Row(
                spacing: Gap.m,
                children: [
                  picture,
                  Expanded(child: words),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Gap.s,
                children: [picture, words],
              ),
      ),
    );
  }
}

/// The product that a conversation is about, in a line above it.
class ProductStrip extends ConsumerWidget {
  const ProductStrip(this.product, {super.key});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.text, roomy = context.roomy;
    final price = Text('${product.price}', style: text.titleSmall);
    return Panel(
      radius: Corner.m,
      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
      onTap: () => _open(context, ref, product),
      label: '${_named(product)}. Opens the product',
      child: Row(
        spacing: Gap.s,
        children: [
          if (roomy) MedicineArt.product(product, size: 42),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: roomy ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall,
                ),
                if (roomy)
                  Text(
                    product.pack,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall,
                  )
                else
                  price,
              ],
            ),
          ),
          if (roomy) price,
          Icon(Icons.chevron_right_rounded, color: context.pal.muted),
        ],
      ),
    );
  }
}
