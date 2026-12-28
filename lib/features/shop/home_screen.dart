import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/due_doses.dart';
import '../common/open_hours.dart';
import '../common/promo_pager.dart';
import '../common/shelf.dart';
import 'category_screen.dart' show popularShelf;
import 'kept.dart';
import 'widgets/home_header.dart';
import 'widgets/live_order.dart';
import 'widgets/needs.dart';
import 'widgets/product_card.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// The customer's front door: what is due and what is on its way, what they buy again and
/// again, and the shelves.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Whoever has bought before most likely wants the same again. For somebody new, that
    // others buy a thing says something.
    final regular = ref.watch(buyAgainProvider.select((all) => all.isNotEmpty));
    final sections = <Widget>[
      const _Closed(),
      const DueDoses(),
      const LiveOrders(),
      const _BackInStock(),
      if (regular) const _BuyAgain(),
      const _PrescriptionCard(),
      const PromoPager(),
      const _Inset(top: _Inset.section - Gap.s, child: ShopByNeed()),
      const _GoodPrices(),
    ];
    return ShopPage(
      header: (context) => const HomeHeader(),
      slivers: [
        for (final (i, section) in sections.indexed)
          SliverToBoxAdapter(
            child: i < 7 ? Arrive(index: i, child: section) : section,
          ),
        if (!regular) ...[
          SliverToBoxAdapter(
            child: _Inset(
              top: _Inset.section - Gap.s,
              child: SectionTitle(
                'Popular',
                action: 'See all',
                onAction: () => context.push<void>(Paths.category(popularShelf.id)).ignore(),
              ),
            ),
          ),
          PageSliver(
            top: Gap.m,
            child: Consumer(
              builder: (context, ref, _) =>
                  ShelfGrid(products: ref.watch(popularProvider), least: 6),
            ),
          ),
        ],
      ],
    );
  }
}

/// Page margins, and the space above a section. Sections that have nothing to show take up
/// no room at all, so each brings its own.
class _Inset extends StatelessWidget {
  const _Inset({super.key, this.top = 0, required this.child});

  static const double section = 26;

  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: child);
  }
}

/// Says when the shop opens again, and that ordering for later still works. Or that nobody
/// can order yet.
class _Closed extends ConsumerStatefulWidget {
  const _Closed();

  @override
  ConsumerState<_Closed> createState() => _ClosedState();
}

class _ClosedState extends ConsumerState<_Closed> {
  /// Looks at the clock every half minute, because the shop may open while the page is on show.
  late final Timer _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick; // A late field is only made when it is first read.
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopProvider);
    final now = ref.watch(clockProvider)();
    final pal = context.pal;
    final (title, body) = shop.onTheMap
        ? (closedWords(shop, now), 'You can still order and choose a time.')
        : (notReadyTitle, notReadyBody);
    return Unfold(
      child: shop.onTheMap && shop.openOn(now)
          ? null
          : _Inset(
              key: const ValueKey('closed'),
              top: Gap.l,
              child: Panel(
                color: pal.infoSoft,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    IconWell(
                      shop.onTheMap ? Icons.bedtime_rounded : Icons.handyman_rounded,
                      color: pal.surface,
                      ink: pal.info,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: context.text.titleMedium),
                          Text(body, style: context.text.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Saved things that had run out and can be bought again.
class _BackInStock extends ConsumerWidget {
  const _BackInStock();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final back = ref.watch(backInStockProvider);
    return Unfold(
      child: back.isEmpty
          ? null
          : _Inset(
              key: const ValueKey('back'),
              top: _Inset.section - Gap.s,
              child: Column(
                spacing: Gap.l,
                children: [
                  SectionTitle(
                    'Back in stock',
                    action: 'Hide',
                    onAction: () {
                      for (final p in back) {
                        ref.read(waitingProvider.notifier).seen(p.id);
                      }
                    },
                  ),
                  for (final p in back.take(3)) ProductRow(key: ValueKey(p.id), product: p),
                ],
              ),
            ),
    );
  }
}

/// What this person buys, one tap away. The rest unfolds when asked for.
class _BuyAgain extends ConsumerStatefulWidget {
  const _BuyAgain();

  @override
  ConsumerState<_BuyAgain> createState() => _BuyAgainState();
}

class _BuyAgainState extends ConsumerState<_BuyAgain> {
  static const _few = 2;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final bought = ref.watch(buyAgainProvider);
    final rest = bought.skip(_few).take(18).toList();
    Widget row(Bought b) => Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: ProductRow(
        key: ValueKey(b.product.id),
        product: b.product,
        note: b.times == 1
            ? 'Bought ${_when(b.last, now)}'
            : 'Bought ${b.times} times, last ${_when(b.last, now)}',
      ),
    );
    return _Inset(
      top: _Inset.section - Gap.s,
      child: Column(
        children: [
          SectionTitle(
            'Buy again',
            action: rest.isEmpty
                ? null
                : _all
                ? 'Show less'
                : 'Show all',
            onAction: () => setState(() => _all = !_all),
          ),
          for (final b in bought.take(_few)) row(b),
          Unfold(
            child: _all
                ? Column(key: const ValueKey('rest'), children: [for (final b in rest) row(b)])
                : null,
          ),
        ],
      ),
    );
  }

  /// "yesterday", "on 3 Mar".
  static String _when(DateTime t, DateTime now) {
    final day = dayLabel(t, now);
    return day.startsWith(RegExp(r'\d')) ? 'on $day' : day.toLowerCase();
  }
}

/// The quickest way through a long list from the doctor.
class _PrescriptionCard extends StatelessWidget {
  const _PrescriptionCard();

  @override
  Widget build(BuildContext context) => _Inset(
    top: _Inset.section,
    child: Panel(
      onTap: () => context.push<void>(Paths.newPrescription).ignore(),
      label: 'Have a prescription? Send a photo and we fill the basket for you',
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      child: Row(
        children: [
          const Spot(SpotKind.prescription, size: 88),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWords(child: Text('Have a prescription?', style: context.text.titleLarge)),
                const SizedBox(height: 2),
                Text('Send a photo and we fill the basket for you.', style: context.text.bodySmall),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.pal.muted),
        ],
      ),
    ),
  );
}

class _GoodPrices extends ConsumerWidget {
  const _GoodPrices();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(goodPricesProvider);
    if (products.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        _Inset(
          top: _Inset.section - Gap.s,
          child: SectionTitle(
            'Good prices today',
            action: 'See all',
            onAction: () => context.push<void>(Paths.offers).ignore(),
          ),
        ),
        const SizedBox(height: Gap.m),
        ShelfRow(products: products.take(10).toList()),
      ],
    );
  }
}
