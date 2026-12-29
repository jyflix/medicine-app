import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/layout.dart' show paired;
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

  /// The height every card of this [width] needs, whatever is on it.
  static double heightFor(BuildContext context, double width) =>
      width + _gap + _wordsHeight(context) + _footHeight(context);

  /// Two lines of name and one of pack. A short name leaves its second line to the maker, where
  /// that tells two products apart.
  static double _wordsHeight(BuildContext context) {
    final name = context.text.titleSmall!, pack = _packStyle(context);
    final text = MediaQuery.textScalerOf(context);
    return text.scale(name.fontSize!) * name.height! * 2 +
        text.scale(pack.fontSize!) * pack.height! +
        4;
  }

  static double _footHeight(BuildContext context) => math.max(48, PriceTag.heightOf(context) + 6);

  static TextStyle _packStyle(BuildContext context) =>
      context.text.bodySmall!.copyWith(fontSize: 13);

  /// What the picture says at its foot: that only the store hands it over, or how much is off. That
  /// only for a price worth calling an offer, as nearly everything costs a little less than what is
  /// printed on it.
  static Widget? _note(BuildContext context, Product p) {
    final pal = context.pal;
    if (p.schedule.counterOnly) return Tag('Store only', color: pal.surface, ink: pal.ink);
    if (!p.inStock || !p.mayPromote || p.offPercent < kOfferPercent) return null;
    return Tag('${p.offPercent}% off', color: pal.accent, ink: pal.onAccent);
  }

  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  final _pack = GlobalKey<PackPictureState>();

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    return LayoutBuilder(
      builder: (context, box) => Stack(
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
                      if (ProductCard._note(context, p) case final note?)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: StaysHere(
                            on: _pack,
                            child: MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.3,
                              child: note,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: ProductCard._gap),
                  SizedBox(
                    height: ProductCard._wordsHeight(context),
                    child: ClipRect(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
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
                          const SizedBox(height: 1),
                          // Shows as many whole lines as the name has left.
                          Expanded(
                            child: PackWords(
                              p,
                              style: ProductCard._packStyle(context),
                              room: box.maxWidth,
                              lines: 2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: ProductCard._footHeight(context),
            child: PriceRow(
              price: PriceTag(p),
              action: BasketStepper(product: p, pack: _pack, place: AddPlace.card),
            ),
          ),
          if (widget.corner case final corner?)
            Positioned(
              top: 4,
              right: 4,
              child: StaysHere(on: _pack, child: corner),
            ),
        ],
      ),
    );
  }
}

/// What is in the pack, and who makes it where another product goes by the same name.
class PackWords extends ConsumerWidget {
  const PackWords(this.product, {super.key, required this.room, this.style, this.lines});

  final Product product;

  /// How wide a line may be.
  final double room;
  final TextStyle? style;

  /// The most lines it may take.
  final int? lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shared = ref.watch(namesakesProvider.select((all) => all.contains(product.name)));
    final style = this.style ?? context.text.bodySmall!, size = style.fontSize!;
    final words = [paired(product.pack), if (shared) product.maker];
    return Text(
      words.join('\n'),
      maxLines: lines,
      overflow: lines == null ? null : TextOverflow.ellipsis,
      textScaler: [
        for (final line in words) nameScaler(context, line, style: style, room: room, least: 0.94),
      ].reduce((a, b) => a.scale(size) < b.scale(size) ? a : b),
      style: style,
    );
  }
}

/// A product in a list, with room for a long name.
class ProductRow extends StatefulWidget {
  const ProductRow({super.key, required this.product, this.query = '', this.corner, this.onUse});

  final Product product;

  /// What was typed to find it. The letters it matched stand out.
  final String query;

  /// Sits at the end of the name, such as a heart.
  final Widget? corner;

  /// It was opened or put into the basket.
  final VoidCallback? onUse;

  @override
  State<ProductRow> createState() => _ProductRowState();
}

class _ProductRowState extends State<ProductRow> {
  static const double _gap = 14;

  final _pack = GlobalKey<PackPictureState>();

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final foot = math.max(48.0, PriceTag.heightOf(context) + 6);
    final why = widget.query.isEmpty ? null : whyFound(p, widget.query);
    // Whoever looks for "fever" knows what all of these are for. "Bukhar" has to be explained.
    final reason = saysUse(p, widget.query) ? null : why;
    return LayoutBuilder(
      builder: (context, box) {
        final tile = box.maxWidth < 300 ? 72.0 : 88.0;
        final aside = widget.corner == null ? 0.0 : 44.0;
        final room = box.maxWidth - tile - _gap;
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
                  const SizedBox(width: _gap),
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
                            textScaler: nameScaler(
                              context,
                              p.name,
                              // Measured with the widest letters it may get.
                              style: widget.query.isEmpty
                                  ? context.text.titleMedium!
                                  : context.text.titleMedium!.copyWith(fontWeight: kLoud),
                              room: room - aside,
                            ),
                            style: context.text.titleMedium,
                          ),
                        ),
                        if (reason != null)
                          Text(
                            reason,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall!.copyWith(
                              color: context.pal.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        PackWords(p, room: room),
                        SizedBox(height: foot),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: tile + _gap,
              right: 0,
              bottom: 0,
              height: foot,
              child: PriceRow(
                gap: Gap.m,
                price: PriceTag(p, percent: true),
                action: BasketStepper(product: p, pack: _pack, onAdded: widget.onUse),
              ),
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
  if (p.schedule.counterOnly) 'only sold in the store' else if (!p.inStock) 'out of stock',
].join(', ');
