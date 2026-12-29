import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/living_list.dart';
import '../common/pack_photo.dart';
import '../staff/sales_figures.dart' show salesProvider;
import '../staff/shelves.dart';
import 'widgets/batch_sheets.dart';
import 'widgets/clear_expired.dart';
import 'widgets/recall_sheets.dart';
import 'widgets/shelf_gauge.dart';
import 'widgets/stock_reviews.dart';
import 'widgets/stock_row.dart';

/// One product as the shop sees it: what is left and how long it lasts, what it costs, which
/// batch goes next and how fast it sells.
class StockProductScreen extends ConsumerWidget {
  const StockProductScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(onShelfProvider(id));
    if (p == null) return const ProductGone();
    final now = ref.watch(clockProvider)();
    final batches = p.inSellingOrder, next = p.nextOut(now);
    return AppPage(
      title: p.name,
      subtitle: p.maker,
      actions: [
        RoundButton(
          icon: Icons.edit_rounded,
          label: 'Edit',
          onTap: () => context.push<void>(Paths.editProduct(id)).ignore(),
        ),
      ],
      bottom: CapsuleButton(
        label: 'Add stock',
        icon: Icons.add_rounded,
        onPressed: () => addStock(context, id),
        celebrate: false,
      ),
      children: [
        Arrive(index: 0, child: _OnTheShelf(p, now)),
        Arrive(index: 1, child: _Price(p)),
        // An empty shelf has nothing more to say than the figure on top.
        Unfold(
          child: batches.isEmpty && p.calledBack.isEmpty
              ? null
              : Column(
                  key: const ValueKey('batches'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionTitle('Batches'),
                    const SizedBox(height: Gap.s),
                    LivingList(
                      // A recall is what somebody has to see to first.
                      items: [...p.calledBack, ...batches],
                      idOf: (b) => b.batchNo,
                      builder: (context, b) => Unfold(
                        child: b.recalled != null
                            ? RecalledBatch(key: const ValueKey('recalled'), product: p, batch: b)
                            : _Batch(
                                key: const ValueKey('sold'),
                                product: p,
                                batch: b,
                                sellsFirst: b == next && batches.length > 1,
                                expired: b.expiredOn(now),
                              ),
                      ),
                    ),
                  ],
                ),
        ),
        _Pace(p, now),
        _Showing(p),
        _More(p),
      ],
    );
  }
}

/// The product was deleted, or the link is an old one.
class ProductGone extends StatelessWidget {
  const ProductGone({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Product',
    children: [
      EmptyState(
        art: const Spot(SpotKind.search),
        title: 'Product not found',
        action: 'Back to stock',
        onAction: () => context.go(Paths.shopStock),
      ),
    ],
  );
}

/// The pack beside how many of it are left, which is what this page is opened for.
class _OnTheShelf extends ConsumerWidget {
  const _OnTheShelf(this.product, this.now);

  final Product product;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, p = product;
    final left = p.stockOn(now), low = p.isLowOn(now);
    final sold = ref.watch(unitsSoldProvider.select((s) => s[p.id] ?? 0));
    final pace = left == 0 ? null : paceWords(p, sold, now);
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Pack(p, size: context.roomy ? 124 : 84),
              const SizedBox(width: Gap.m),
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: RollingNumber(
                            value: left,
                            style: numberStyle(64, color: low ? pal.bad : pal.ink),
                          ),
                        ),
                      ),
                      Unfold(
                        alignment: Alignment.topRight,
                        child: Column(
                          key: ValueKey((left == 0, low)),
                          crossAxisAlignment: CrossAxisAlignment.end,
                          spacing: Gap.s,
                          children: [
                            if (left > 0)
                              Text(
                                'in stock',
                                style: context.text.bodyMedium!.copyWith(color: pal.muted),
                              ),
                            if (low)
                              Tag(left == 0 ? 'Out of stock' : 'Low stock', tone: Tone.bad),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.l),
          LayoutBuilder(
            builder: (context, box) =>
                ShelfGauge(product: p, now: now, size: Size(box.maxWidth, 18)),
          ),
          Unfold(
            alignment: Alignment.topLeft,
            child: pace == null
                ? null
                : Padding(
                    key: ValueKey(pace),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: Text(pace, style: context.text.titleSmall),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The pack, with its photo in the corner when there is one.
class _Pack extends StatelessWidget {
  const _Pack(this.product, {required this.size});

  final Product product;
  final double size;

  @override
  Widget build(BuildContext context) {
    final art = PackHero(product, size: size);
    final photo = product.photo;
    if (photo == null) return art;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          art,
          Positioned(right: 0, bottom: 0, child: PackPhoto(photo)),
        ],
      ),
    );
  }
}

/// What customers pay for a pack, and how far that is under the printed price.
class _Price extends StatelessWidget {
  const _Price(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final p = product, off = p.offPercent, quiet = context.text.bodySmall;
    return Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    spacing: 10,
                    children: [
                      RollingMoney(
                        value: p.price,
                        style: numberStyle(28, color: context.pal.ink),
                      ),
                      if (p.needsRx) const RxBadge(height: 24),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(p.pack, style: quiet),
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 6,
            children: [
              if (off > 0) Tag('$off% off', tone: Tone.good),
              Text('MRP ${p.mrp}', style: quiet),
            ],
          ),
        ],
      ),
    );
  }
}

/// One delivery on the shelf. Tap it to count it.
class _Batch extends ConsumerWidget {
  const _Batch({
    super.key,
    required this.product,
    required this.batch,
    required this.sellsFirst,
    required this.expired,
  });

  final Product product;
  final StockBatch batch;
  final bool sellsFirst;
  final bool expired;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    if (expired) {
      return ExpiredStrip(
        batches: [batch],
        title: batch.batchNo,
        name: product.name,
        onClear: () => clearExpired(context, ref, {
          product: [batch],
        }),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.medium),
      child: Pressable(
        onTap: () => countBatch(context, product.id, batch.batchNo),
        hint: 'Opens the batch',
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        spacing: 10,
                        children: [
                          Text(batch.batchNo, style: context.text.titleMedium),
                          Swap(child: sellsFirst ? const Tag('Sells first') : const SizedBox()),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text('Expires ${monthLabel(batch.expiry)}', style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gap.m),
              RollingNumber(
                value: batch.qty,
                style: numberStyle(22, color: pal.ink),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// What sold on each of the last thirty days.
class _Pace extends ConsumerWidget {
  const _Pace(this.product, this.now);

  final Product product;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = dailyUnits(ref.watch(salesProvider), product.id, now);
    final total = days.fold(0, (sum, n) => sum + n);
    final today = dayOf(now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Sales'),
        const SizedBox(height: Gap.s),
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                TextSpan(
                  text: '$total',
                  style: numberStyle(24, color: context.pal.ink),
                  children: [
                    TextSpan(text: '  sold in $paceDays days', style: context.text.bodyMedium),
                  ],
                ),
              ),
              if (total > 0) ...[
                const SizedBox(height: Gap.s),
                BarChart(
                  label: '${product.name} sold in the last $paceDays days',
                  height: 132,
                  highlight: paceDays - 1,
                  points: [
                    for (final (i, units) in days.indexed)
                      if (DateTime(today.year, today.month, today.day - paceDays + 1 + i)
                          case final day)
                        ChartPoint('${day.day}', units, name: dateLabel(day, now)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Whether customers see it, and how prominently.
class _Showing extends ConsumerWidget {
  const _Showing(this.product);

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    return PanelGroup(
      children: [
        SwitchRow(
          icon: Icons.storefront_rounded,
          title: 'Show in shop',
          subtitle: p.active ? null : 'Cannot be ordered or sold',
          value: p.active,
          onChanged: (on) => ref.read(apiProvider).setProductActive(p.id, on),
        ),
        SwitchRow(
          icon: Icons.push_pin_rounded,
          title: 'Featured',
          subtitle: p.needsRx ? 'Not for prescription medicines' : null,
          value: p.featured && !p.needsRx,
          onChanged: p.needsRx
              ? null
              : (on) {
                  // Only this one thing changes, whatever a colleague saved in the meantime.
                  final latest = ref.read(backendProvider).db.find(Col.products, p.id);
                  return ref.read(apiProvider).saveProduct((latest ?? p).copyWith(featured: on));
                },
        ),
      ],
    );
  }
}

/// What customers think of it, and the way to call a batch back.
class _More extends StatelessWidget {
  const _More(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      StockReviews(product),
      PanelRow(
        icon: Icons.front_hand_rounded,
        title: 'Recall batch',
        onTap: () => recallAny(context, product.id),
      ),
    ],
  );
}
