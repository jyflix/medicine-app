import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/pickers.dart';
import 'search_screen.dart' show searchExamples;
import 'shelf.dart';
import 'widgets/live_order.dart';
import 'widgets/product_card.dart';
import 'widgets/promo_pager.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// The customer's front door: what is on its way, what they buy again and again, and the
/// shelves.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Someone who has bought before most likely wants the same again. Someone new needs to
    // see what the shop can do for them.
    final regular = ref.watch(buyAgainProvider.select((all) => all.isNotEmpty));
    final sections = <Widget>[
      const _Closed(),
      const LiveOrders(),
      const _BackInStock(),
      if (regular) const _BuyAgain(),
      const PromoPager(),
      if (!regular) const _PrescriptionCard(),
      const _Needs(),
      if (regular) const _PrescriptionCard(),
      const _GoodPrices(),
    ];
    return ShopPage(
      header: (context) => const _Header(),
      slivers: [
        for (final (i, section) in sections.indexed)
          SliverToBoxAdapter(
            child: i < 6 ? Arrive(index: i, child: section) : section,
          ),
        const SliverToBoxAdapter(
          child: _Inset(top: _Inset.section, child: SectionTitle('Popular')),
        ),
        PageSliver(
          top: Gap.m,
          child: Consumer(
            builder: (context, ref, _) => ShelfGrid(products: ref.watch(popularProvider)),
          ),
        ),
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

// ── Header ──────────────────────────────────────────────────────────────────

/// Where to deliver, a greeting and the search box. As the page scrolls, the search box
/// rises into the bar and stays there.
class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final text = MediaQuery.textScalerOf(context);
    final calm = text.clamp(maxScaleFactor: 1.6);
    final pill = ShopBar.pill(context);
    final hello = calm.scale(context.text.headlineLarge!.fontSize!) * 1.2;
    final bar = math.max(ShopBar.height, pill + 8);
    final name = ref.watch(meProvider.select((me) => me?.firstName ?? ''));
    final now = ref.watch(clockProvider)();
    final actions = Row(
      spacing: 4,
      children: [
        RoundButton(
          icon: Icons.favorite_border_rounded,
          label: 'Saved items',
          onTap: () => context.push<void>(Paths.favourites).ignore(),
        ),
        RoundButton(
          icon: Icons.notifications_none_rounded,
          label: 'Notifications',
          badge: ref.watch(unreadNoticesProvider),
          onTap: () => context.push<void>(Paths.notices).ignore(),
        ),
      ],
    );
    return SliverPersistentHeader(
      pinned: true,
      delegate: ShrinkingHeader(
        open: top + ShopBar.height + hello + 14 + pill + 8,
        shut: top + bar,
        builder: (context, t, height) {
          final width = MediaQuery.sizeOf(context).width;
          final inset = pageInset(width), side = ShopBar.side(width);
          // Out of the way of the buttons before it gets as high as they are.
          final aside = Curves.easeInOut.transform(const Interval(0.12, 0.5).transform(t));
          final gone = (1 - t * 2.6).clamp(0.0, 1.0);
          return DecoratedBox(
            decoration: ShopBar.fill(context.pal, t),
            child: Stack(
              children: [
                if (gone > 0) ...[
                  Positioned(
                    left: inset - 6,
                    right: side + 2 * ShopBar.button + 6,
                    top: top + 6 - t * 60,
                    child: Opacity(
                      opacity: gone,
                      child: const Align(alignment: Alignment.centerLeft, child: _AddressCapsule()),
                    ),
                  ),
                  Positioned(
                    left: inset,
                    right: inset,
                    top: height - 8 - pill - 14 - hello,
                    height: hello,
                    child: Opacity(
                      opacity: gone,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          header: true,
                          child: Text(
                            name.isEmpty ? greeting(now) : '${greeting(now)}, $name',
                            textScaler: calm,
                            style: context.text.headlineLarge,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                Positioned(
                  left: inset,
                  right: lerpDouble(inset, side + 2 * ShopBar.button + 4, aside),
                  bottom: lerpDouble(8, (bar - pill) / 2, t),
                  child: SearchPill(
                    hint: 'Search for',
                    examples: searchExamples,
                    onTap: () => context.push<void>(Paths.search).ignore(),
                  ),
                ),
                Positioned(right: side, top: top + 6, child: actions),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Where the basket goes. Opens the list of addresses.
class _AddressCapsule extends ConsumerWidget {
  const _AddressCapsule();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final to = ref.watch(cartViewProvider.select((v) => v.address));
    final far = to != null && !ref.watch(shopProvider).delivers(to.at);
    final area = to == null
        ? ''
        : [to.line2, to.city].firstWhere((part) => part.trim().isNotEmpty, orElse: () => to.line1);
    final label = to == null
        ? 'Add your address'
        : to.label.isEmpty
        ? to.line1
        : to.label;
    return Pressable(
      shape: const StadiumBorder(),
      label: to == null
          ? label
          : 'Deliver to $label, $area${far ? ', outside our delivery area' : ''}. Change',
      onTap: () => to == null
          ? context.push<void>(Paths.newAddress).ignore()
          : pickAddress(context).ignore(),
      child: SizedBox(
        height: 48,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconWell(
              far ? Icons.wrong_location_rounded : Icons.place_rounded,
              size: 34,
              color: far ? pal.warnSoft : null,
              ink: far ? pal.warn : null,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Text.rich(
                  TextSpan(
                    text: label,
                    children: [
                      if (area.isNotEmpty)
                        TextSpan(
                          text: far ? ', outside our area' : ', $area',
                          style: context.text.bodyMedium!.copyWith(
                            color: far ? pal.warn : pal.muted,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleSmall,
                ),
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: pal.muted),
          ],
        ),
      ),
    );
  }
}

// ── Sections ────────────────────────────────────────────────────────────────

/// Says when the shop opens again, and that ordering for later still works.
class _Closed extends ConsumerStatefulWidget {
  const _Closed();

  @override
  ConsumerState<_Closed> createState() => _ClosedState();
}

class _ClosedState extends ConsumerState<_Closed> {
  /// Opening time comes while someone is looking.
  late final Timer _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick; // Starts with the first look.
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
    return Unfold(
      child: shop.openOn(now)
          ? null
          : _Inset(
              key: const ValueKey('closed'),
              top: Gap.l,
              child: Panel(
                color: pal.infoSoft,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    IconWell(Icons.bedtime_rounded, color: pal.surface, ink: pal.info),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(closedWords(shop, now), style: context.text.titleMedium),
                          Text(
                            'You can still order and choose a time.',
                            style: context.text.bodySmall,
                          ),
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

/// "Closed now. We open at 8 am", as exact as the shop's own settings allow.
String closedWords(ShopSettings shop, DateTime now) {
  // The shutter is down during opening hours, and only the shopkeeper knows for how long.
  if (shop.withinHours(now)) return 'The pharmacy is closed for the moment';
  final later = now.hour * 60 + now.minute >= shop.opensAt;
  return 'Closed now. We open ${later ? 'tomorrow ' : ''}at ${minuteLabel(shop.opensAt)}';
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
                : 'Show ${rest.length} more',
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
                Text('Have a prescription?', style: context.text.titleLarge),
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

/// The shelves by what they are good for: the first eight here, all of them in a sheet.
class _Needs extends ConsumerWidget {
  const _Needs();

  static const _few = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(categoriesProvider);
    if (all.isEmpty) return const SizedBox.shrink();
    return _Inset(
      top: _Inset.section - Gap.s,
      child: Column(
        spacing: Gap.m,
        children: [
          SectionTitle(
            'Shop by need',
            action: all.length > _few ? 'See all' : null,
            onAction: () => showAppSheet<void>(
              context,
              title: 'Shop by need',
              builder: (sheet) => Padding(
                padding: const EdgeInsets.only(bottom: Gap.l),
                child: _NeedsGrid(
                  all,
                  onOpen: (path) {
                    Navigator.pop(sheet);
                    context.push<void>(path).ignore();
                  },
                ),
              ),
            ).ignore(),
          ),
          _NeedsGrid(all.take(_few).toList(), onOpen: (path) => context.push<void>(path).ignore()),
        ],
      ),
    );
  }
}

class _NeedsGrid extends StatelessWidget {
  const _NeedsGrid(this.all, {required this.onOpen});

  final List<Category> all;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 1.7);
      // Four in a row on a phone and eight on a tablet, so the first eight always fill
      // their rows.
      final fit = box.maxWidth ~/ (68 * scale);
      final across = fit >= 8
          ? 8
          : fit >= 4
          ? 4
          : math.max(fit, 2);
      final width = box.maxWidth / across;
      return Wrap(
        runSpacing: Gap.l,
        children: [
          for (final c in all)
            SizedBox(
              width: width,
              child: Pressable(
                onTap: () => onOpen(Paths.category(c.id)),
                label: c.name,
                depth: 0.93,
                shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
                child: Column(
                  children: [
                    CategoryArt(c.art, tint: Color(c.tint), size: math.min(68, width - 14)),
                    const SizedBox(height: 7),
                    Text(
                      c.name,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.7),
                      style: context.text.bodySmall!.copyWith(
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: context.pal.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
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
