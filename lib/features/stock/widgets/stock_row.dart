import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/sales_figures.dart' show expirySoonDays;
import '../../staff/shelves.dart';
import 'product_name.dart';
import 'shelf_gauge.dart';

/// One product in the stock list: what it is, what it costs and how full its shelf is. If
/// something on the shelf is past its date the row asks to have it taken away.
class StockRow extends StatelessWidget {
  const StockRow({
    super.key,
    required this.product,
    required this.now,
    required this.onTap,
    required this.onClear,
  });

  final Product product;
  final DateTime now;
  final VoidCallback onTap;

  /// Takes the expired batches off the shelf.
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final expired = product.expiredOn(now);
    return DecoratedBox(
      decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.medium),
      child: Column(
        children: [
          Pressable(
            onTap: onTap,
            depth: 0.985,
            shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
            child: _What(product: product, now: now),
          ),
          Unfold(
            child: expired.isEmpty
                ? null
                : Padding(
                    key: const ValueKey('expired'),
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                    child: ExpiredStrip(batches: expired, onClear: onClear, name: product.name),
                  ),
          ),
        ],
      ),
    );
  }
}

class _What extends StatelessWidget {
  const _What({required this.product, required this.now});

  final Product product;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = product, tag = _tag();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 16, 14),
      child: Row(
        children: [
          if (context.roomy) ...[
            Opacity(opacity: p.active ? 1 : 0.45, child: PackHero(p, size: 52)),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWords(
                  child: Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    text: '${p.price}',
                    style: numberStyle(15, weight: FontWeight.w600, color: context.pal.ink),
                    children: [
                      TextSpan(text: '  ${shortMaker(p.maker)}', style: context.text.bodySmall),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (tag != null) Padding(padding: const EdgeInsets.only(top: 6), child: tag),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ShelfCount(product: p, now: now),
        ],
      ),
    );
  }

  /// The one thing out of the ordinary, if there is any.
  Widget? _tag() {
    final recalled = product.calledBack.fold(0, (sum, b) => sum + b.qty);
    if (recalled > 0) {
      return Tag('$recalled recalled', tone: Tone.bad, icon: Icons.front_hand_rounded);
    }
    if (!product.active) {
      return const Tag('Hidden', tone: Tone.plain, icon: Icons.visibility_off_rounded);
    }
    final soon = product.inSellingOrder
        .where((b) => b.expiresWithin(now, expirySoonDays))
        .firstOrNull;
    return soon == null ? null : Tag('Expires ${monthLabel(soon.expiry)}', tone: Tone.warn);
  }
}

/// Says what is past its date, with the one thing to do about it.
class ExpiredStrip extends StatelessWidget {
  const ExpiredStrip({
    super.key,
    required this.batches,
    required this.onClear,
    required this.name,
    this.title,
  });

  final List<StockBatch> batches;
  final VoidCallback onClear;

  /// Of the product, for screen readers.
  final String name;

  /// Above the words, such as the batch number.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final units = batches.fold(0, (sum, b) => sum + b.qty);
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.badSoft, borderRadius: Corner.small),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, title == null ? 4 : 8, 6, title == null ? 4 : 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) Text(title!, style: context.text.titleMedium),
                  Text(
                    '$units expired',
                    style: context.text.titleSmall!.copyWith(color: pal.bad),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Semantics(
              button: true,
              label: 'Remove $units expired $name',
              onTap: onClear,
              excludeSemantics: true,
              child: CapsuleButton(
                label: 'Remove',
                tone: ButtonTone.light,
                small: true,
                expand: false,
                celebrate: false,
                onPressed: onClear,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture of a pack, which travels from the list to the product's own page.
class PackHero extends StatelessWidget {
  const PackHero(this.product, {super.key, required this.size});

  final Product product;
  final double size;

  @override
  Widget build(BuildContext context) {
    final art = MedicineArt.product(product, size: size);
    if (Motion.reduced(context)) return art;
    return Hero(
      tag: ('pack', product.id),
      createRectTween: (from, to) => MaterialRectCenterArcTween(begin: from, end: to),
      child: SizedBox.square(
        dimension: size,
        // On its way it is a different size on every frame.
        child: FittedBox(child: art),
      ),
    );
  }
}
