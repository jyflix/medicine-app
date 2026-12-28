import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/shelf.dart';
import '../match.dart';
import 'shelf_parts.dart';

/// A product in a grid or a row that scrolls sideways. Give it the height from [heightFor].
class ProductCard extends StatefulWidget {
  const ProductCard({super.key, required this.product, this.corner});

  final Product product;

  /// Sits on the top right corner of the picture, such as a heart.
  final Widget? corner;

  static const double _gap = 10;

  /// With little room the price gets a line of its own above the stepper.
  static bool _isNarrow(BuildContext context, double width) =>
      width - 108 < MediaQuery.textScalerOf(context).scale(56);

  /// The height every card of this [width] needs, whatever is on it.
  static double heightFor(BuildContext context, double width) {
    final text = MediaQuery.textScalerOf(context);
    final price = PriceTag.heightOf(context);
    return width +
        _gap +
        _wordsHeight(text) +
        (_isNarrow(context, width) ? 6 + price.line + 48 : 4 + math.max(48, price.stacked));
  }

  /// Two lines of name and one of pack. A short name leaves room for the maker, which is
  /// what tells the same medicine from two companies apart.
  static double _wordsHeight(TextScaler text) => text.scale(14) * (1.3 * 2 + 1.42) + 5;

  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  final _pack = GlobalKey<PackPictureState>();

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = ProductCard._isNarrow(context, box.maxWidth);
        return Stack(
          children: [
            Positioned.fill(
              child: Pressable(
                onTap: () => _pack.currentState?.open(),
                label: spokenProduct(p),
                depth: 0.975,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        PackPicture(key: _pack, product: p, size: box.maxWidth),
                        if (p.inStock && p.offPercent > 0 && p.mayPromote)
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: StaysHere(on: _pack, child: _Off(p.offPercent)),
                          ),
                      ],
                    ),
                    const SizedBox(height: ProductCard._gap),
                    SizedBox(
                      height: ProductCard._wordsHeight(MediaQuery.textScalerOf(context)),
                      child: ClipRect(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            // Shows as many whole lines as the name has left.
                            Expanded(
                              child: Text('${p.pack}\n${p.maker}', style: context.text.bodySmall),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (narrow) ...[
                      const SizedBox(height: 6),
                      PriceTag(p, inline: true),
                    ] else
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: SizedBox(
                            height: math.max(48, PriceTag.heightOf(context).stacked),
                            width: box.maxWidth - 108,
                            child: Align(alignment: Alignment.centerLeft, child: PriceTag(p)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: narrow ? null : 0,
              left: narrow ? 0 : null,
              bottom: 0,
              child: BasketStepper(product: p, pack: _pack),
            ),
            if (widget.corner case final corner?)
              Positioned(
                top: 4,
                right: 4,
                child: StaysHere(on: _pack, child: corner),
              ),
          ],
        );
      },
    );
  }
}

/// How much is off, on the picture. It takes a real discount to get the bright colour.
class _Off extends StatelessWidget {
  const _Off(this.percent);

  final int percent;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final good = percent >= kOfferPercent;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Tag(
        '$percent% off',
        color: good ? pal.accent : pal.surface,
        ink: good ? pal.onAccent : pal.ink,
      ),
    );
  }
}

/// A product in a list, with room for a long name.
class ProductRow extends StatefulWidget {
  const ProductRow({
    super.key,
    required this.product,
    this.query = '',
    this.note,
    this.corner,
    this.onUse,
  });

  final Product product;

  /// What was typed to find it. The letters it matched stand out.
  final String query;

  /// Something worth knowing about it here, instead of the pack and the maker.
  final String? note;

  /// Sits at the end of the name, such as a heart.
  final Widget? corner;

  /// It was opened or put into the basket.
  final VoidCallback? onUse;

  @override
  State<ProductRow> createState() => _ProductRowState();
}

class _ProductRowState extends State<ProductRow> {
  final _pack = GlobalKey<PackPictureState>();

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final why = widget.query.isEmpty ? null : whyFound(p, widget.query);
    return LayoutBuilder(
      builder: (context, box) {
        final tile = box.maxWidth < 300 ? 64.0 : 78.0;
        final room = box.maxWidth - tile - 14;
        final aside = widget.corner == null ? 0.0 : 44.0;
        return Stack(
          children: [
            Pressable(
              onTap: () {
                widget.onUse?.call();
                _pack.currentState?.open();
              },
              label: '${spokenProduct(p)}${why == null ? '' : ', $why'}',
              depth: 0.98,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PackPicture(key: _pack, product: p, size: tile),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 2),
                        Padding(
                          padding: EdgeInsets.only(right: aside),
                          child: Text.rich(
                            emphasise(context, p.name, widget.query),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textScaler: wholeWords(
                              context,
                              p.name,
                              // Measured with the widest letters it may get.
                              style: widget.query.isEmpty
                                  ? context.text.titleMedium!
                                  : context.text.titleMedium!.copyWith(fontWeight: kLoud),
                              room: room - aside,
                              most: 2,
                            ),
                            style: context.text.titleMedium,
                          ),
                        ),
                        Text(
                          why ?? widget.note ?? '${p.pack}, ${p.maker}',
                          maxLines: large ? 3 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall,
                        ),
                        // The stepper is laid over the row, so taps on it never open the page.
                        if (large) ...[
                          const SizedBox(height: 4),
                          PriceTag(p, inline: true, percent: true),
                          const SizedBox(height: 52),
                        ] else
                          SizedBox(
                            height: 48,
                            width: room - 112,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: PriceTag(p, inline: true, percent: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: large ? null : 0,
              left: large ? tile + 14 : null,
              bottom: 0,
              child: BasketStepper(product: p, pack: _pack, onAdded: widget.onUse),
            ),
            if (widget.corner case final corner?) Positioned(top: -10, right: -6, child: corner),
          ],
        );
      },
    );
  }
}

/// Everything a card shows, in the order you would say it.
String spokenProduct(Product p) => [
  p.name,
  p.pack,
  p.maker,
  '${p.price}',
  if (p.offPercent > 0 && p.mayPromote) '${p.offPercent}% off',
  if (p.needsRx) 'needs a prescription' else if (p.fromYears != null) 'from ${p.fromYears} years',
  if (!p.inStock) 'out of stock',
].join(', ');
