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
      subtitle: '${p.pack}, ${p.maker}',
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('Batches'),
            const SizedBox(height: Gap.s),
            LivingList(
              // A recall is what somebody has to see to first.
              items: [...p.calledBack, ...batches],
              idOf: (b) => b.batchNo,
              gap: Gap.s,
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
            Unfold(
              child: batches.isNotEmpty
                  ? null
                  : Text(
                      key: const ValueKey('none'),
                      'Nothing on the shelf. Customers can ask to be told when it is back.',
                      style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                    ),
            ),
          ],
        ),
        _Pace(p, now),
        _Showing(p),
        StockReviews(p),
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
        title: 'This product is no longer here',
        body: 'Somebody may have taken it out of the shop.',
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
    final big = numberStyle(64, color: low ? pal.bad : pal.ink);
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
                          child: RollingNumber(value: left, style: big),
                        ),
                      ),
                      Text(
                        low && left > 0 ? 'left, running low' : 'on the shelf',
                        textAlign: TextAlign.end,
                        style: context.text.bodyMedium!.copyWith(color: low ? pal.bad : pal.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, box) =>
                ShelfGauge(product: p, now: now, size: Size(box.maxWidth, 18)),
          ),
          const SizedBox(height: 10),
          Swap(
            alignment: Alignment.centerLeft,
            child: Text(
              paceWords(p, sold, now),
              key: ValueKey(paceWords(p, sold, now)),
              style: context.text.titleSmall,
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

/// What customers pay, and how far that is under the printed price.
class _Price extends StatelessWidget {
  const _Price(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final p = product, off = p.offPercent;
    return Panel(
      child: Wrap(
        spacing: Gap.m,
        runSpacing: Gap.s,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          RollingMoney(
            value: p.price,
            style: numberStyle(28, color: context.pal.ink),
          ),
          Text('MRP ${p.mrp}', style: context.text.bodyLarge!.copyWith(color: context.pal.muted)),
          Tag(off > 0 ? '$off% below MRP' : 'Sold at MRP', tone: off > 0 ? Tone.good : Tone.plain),
          if (p.needsRx) const RxBadge(height: 24),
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
        hint: 'Opens the count',
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(batch.batchNo, style: context.text.titleMedium),
                    ),
                    Text('Good until ${monthLabel(batch.expiry)}', style: context.text.bodySmall),
                    Unfold(
                      alignment: Alignment.topLeft,
                      child: !sellsFirst
                          ? null
                          : const Padding(
                              key: ValueKey('first'),
                              padding: EdgeInsets.only(top: 6),
                              child: Tag(
                                'Sells first',
                                icon: Icons.keyboard_double_arrow_up_rounded,
                              ),
                            ),
                    ),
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
        const SectionTitle('Last $paceDays days'),
        const SizedBox(height: Gap.s),
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RollingNumber(
                value: total,
                suffix: ' sold',
                style: numberStyle(24, color: context.pal.ink),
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
          title: 'On sale',
          subtitle: p.active
              ? 'Customers can find and order it'
              : 'Hidden, and it cannot be sold at the counter',
          value: p.active,
          onChanged: (on) => ref.read(apiProvider).setProductActive(p.id, on),
        ),
        SwitchRow(
          icon: Icons.push_pin_rounded,
          title: 'Put forward',
          subtitle: p.needsRx
              ? 'Prescription medicines are never recommended'
              : 'First under "Popular" on the home page',
          value: p.featured && !p.needsRx,
          onChanged: p.needsRx
              ? null
              : (on) {
                  // Only this one thing changes, whatever a colleague saved in the meantime.
                  final latest = ref.read(backendProvider).db.find(Col.products, p.id);
                  return ref.read(apiProvider).saveProduct((latest ?? p).copyWith(featured: on));
                },
        ),
        PanelRow(
          icon: Icons.front_hand_rounded,
          title: 'Recall a batch',
          subtitle: 'When the maker calls it back, also if it is sold out',
          onTap: () => recallAny(context, p.id),
        ),
      ],
    );
  }
}
