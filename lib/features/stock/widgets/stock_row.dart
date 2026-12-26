import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/sales_figures.dart' show expirySoonDays;
import '../../staff/shelves.dart';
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
    final pal = context.pal, p = product;
    final soon = p.inSellingOrder.where((b) => b.expiresWithin(now, expirySoonDays)).firstOrNull;
    final recalled = p.calledBack.fold(0, (sum, b) => sum + b.qty);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
      child: Row(
        children: [
          if (context.roomy) ...[
            Opacity(opacity: p.active ? 1 : 0.45, child: PackHero(p, size: 52)),
            const SizedBox(width: 12),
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
                Text(p.pack, style: context.text.bodySmall),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    text: '${p.price}',
                    style: numberStyle(15, weight: FontWeight.w600, color: pal.ink),
                    children: [TextSpan(text: '   ${p.maker}', style: context.text.bodySmall)],
                  ),
                ),
                if (recalled > 0)
                  _Note(Icons.front_hand_rounded, 'Put $recalled recalled aside', pal.bad)
                else if (!p.active)
                  _Note(Icons.visibility_off_rounded, 'Hidden from customers', pal.muted)
                else if (soon != null)
                  _Note(
                    Icons.hourglass_bottom_rounded,
                    '${soon.qty} expire in ${monthLabel(soon.expiry)}',
                    pal.warn,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ShelfCount(product: p, now: now),
        ],
      ),
    );
  }
}

/// Something to know about a product, in one line.
class _Note extends StatelessWidget {
  const _Note(this.icon, this.words, this.color);

  final IconData icon;
  final String words;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            words,
            style: context.text.bodySmall!.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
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
    final when = batches.last.expiry;
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.badSoft, borderRadius: Corner.small),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, title == null ? 4 : 8, 6, title == null ? 4 : 8),
        child: Row(
          children: [
            Icon(Icons.event_busy_rounded, size: 20, color: pal.bad),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) Text(title!, style: context.text.titleMedium),
                  Text(
                    '$units expired ${dateLabel(when, when)}',
                    style: context.text.titleSmall!.copyWith(color: pal.bad),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _Remove(onTap: onClear, label: 'Remove $units expired $name'),
          ],
        ),
      ),
    );
  }
}

class _Remove extends StatelessWidget {
  const _Remove({required this.onTap, required this.label});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: label,
    shape: const StadiumBorder(),
    depth: 0.94,
    child: SizedBox(
      height: 48,
      child: Center(
        widthFactor: 1,
        child: DecoratedBox(
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.surface),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            child: Text('Remove', style: context.text.titleSmall!.copyWith(color: context.pal.bad)),
          ),
        ),
      ),
    ),
  );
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
