import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import 'product_card.dart' show spokenProduct;
import 'shelf_parts.dart';

/// Products somebody knows already, as small cards side by side that run off both edges of the
/// page.
class QuickShelf extends StatelessWidget {
  const QuickShelf({super.key, required this.products});

  final List<Product> products;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = pageInset(box.maxWidth);
      // Wide enough for the price beside the open stepper, and for words as they grow. The next card
      // always looks out of the edge.
      final width = math.min(
        284.0 + 160.0 * math.max(0, context.letters - 1),
        box.maxWidth - 2 * side - 20,
      );
      return SizedBox(
        height: QuickCard.heightOf(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: side),
          itemCount: products.length,
          separatorBuilder: (_, _) => const SizedBox(width: Gap.m),
          itemBuilder: (_, i) => SizedBox(
            width: width,
            child: QuickCard(key: ValueKey(products[i].id), product: products[i]),
          ),
        ),
      );
    },
  );
}

/// The shortest way back to a product: its picture, its name, and the button.
class QuickCard extends StatefulWidget {
  const QuickCard({super.key, required this.product});

  final Product product;

  static const double _pad = 10, _tile = 80, _foot = 48;

  /// Two lines of name above the price, or the picture where that is higher.
  static double heightOf(BuildContext context) {
    final name = context.text.titleSmall!;
    final words = MediaQuery.textScalerOf(context).scale(name.fontSize!) * name.height! * 2;
    return 2 * _pad + math.max(_tile, words + _foot + 2);
  }

  @override
  State<QuickCard> createState() => _QuickCardState();
}

class _QuickCardState extends State<QuickCard> {
  final _pack = GlobalKey<PackPictureState>();

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    const pad = QuickCard._pad, words = pad + QuickCard._tile + Gap.m;
    return Stack(
      children: [
        Positioned.fill(
          child: Panel(
            padding: const EdgeInsets.all(pad),
            onTap: () => _pack.currentState?.open(),
            label: spokenProduct(p),
            child: Row(
              children: [
                PackPicture(key: _pack, product: p, size: QuickCard._tile),
                const SizedBox(width: Gap.m),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4, bottom: QuickCard._foot),
                    child: LayoutBuilder(
                      builder: (context, box) => Align(
                        alignment: Alignment.bottomLeft,
                        child: Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textScaler: nameScaler(
                            context,
                            p.name,
                            style: context.text.titleSmall!,
                            room: box.maxWidth,
                          ),
                          style: context.text.titleSmall,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: words,
          right: pad,
          bottom: pad,
          height: QuickCard._foot,
          child: PriceRow(
            price: PriceTag(p),
            action: BasketStepper(product: p, pack: _pack),
          ),
        ),
      ],
    );
  }
}
