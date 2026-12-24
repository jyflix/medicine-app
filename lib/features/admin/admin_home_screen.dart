import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'widgets/detail_panels.dart';
import 'widgets/figures.dart';
import 'widgets/figures_sheet.dart';
import 'widgets/needs.dart';
import 'widgets/needs_panel.dart';
import 'widgets/order_views.dart';
import 'widgets/people_views.dart';
import 'widgets/pulse.dart';
import 'widgets/pulse_map.dart';
import 'widgets/sale_drop.dart';
import 'widgets/sales_panels.dart';
import 'widgets/words.dart';

/// The pulse of the pharmacy. Everything on it is live: when an order comes in anywhere, its
/// amount drops from the map into the total, the total rolls, the bar of this hour grows and
/// a scooter sets off along the road.
class AdminHomeScreen extends ConsumerStatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  ConsumerState<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends ConsumerState<AdminHomeScreen> with EveryMinute {
  final _map = GlobalKey(), _total = GlobalKey();
  Period _period = Period.today;

  /// How many times an amount has landed in the total.
  int _hits = 0;

  void _orders(OrderView view) {
    ref.read(orderViewProvider.notifier).show(view);
    context.go(Paths.adminOrders);
  }

  void _customers() {
    ref.read(peopleViewProvider.notifier).show(PeopleView.customers);
    context.go(Paths.adminPeople);
  }

  @override
  Widget build(BuildContext context) {
    final now = this.now;
    final today = ref.watch(figuresProvider((Period.today, now)));
    final figures = ref.watch(figuresProvider((_period, now)));
    // Leaves room for the total and the chart, so that a phone shows all of it at once.
    final room = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical;
    final height = (room - 392).clamp(200.0, 400.0);
    return Stack(
      children: [
        AppPage(
          title: 'Overview',
          subtitle: pulseWords(
            open: ref.watch(openOrdersProvider).length,
            needs: ref.watch(needsProvider(now)).length,
          ),
          actions: [
            RoundButton(
              icon: Icons.info_outline_rounded,
              label: 'What the figures mean',
              onTap: () => showFigureNotes(context),
            ),
            RoundButton(
              icon: Icons.notifications_none_rounded,
              label: 'Notices',
              badge: ref.watch(unreadNoticesProvider),
              onTap: () => context.push<void>(Paths.notices).ignore(),
            ),
          ],
          hero: MapHero(
            map: PulseMap(key: _map, height: height),
            height: height,
            child: TodayTotal(today: today, number: _total, hits: _hits),
          ),
          children: [
            HoursPanel(today: today),
            NeedsPanel(now: now),
            // Right above everything it changes, so that people see it change.
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('How it is going'),
                CapsuleTabs(
                  options: [for (final p in Period.values) Choice(p, p.label)],
                  value: _period,
                  onChanged: (period) => setState(() => _period = period),
                ),
              ],
            ),
            SalesPanel(figures: figures),
            _Tiles(figures: figures, onOrders: _orders, onCustomers: _customers),
            StepsPanel(steps: figures.steps),
            SellersPanel(sellers: figures.sellers),
            BusyPanel(figures: figures),
          ],
        ),
        Positioned.fill(
          child: SaleDrop(from: _map, into: _total, onLand: () => setState(() => _hits++)),
        ),
      ],
    );
  }
}

/// Six figures with where each is heading. Those that stand for a list open it.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.figures, required this.onOrders, required this.onCustomers});

  final Figures figures;
  final ValueChanged<OrderView> onOrders;
  final VoidCallback onCustomers;

  @override
  Widget build(BuildContext context) {
    final now = figures.total, before = figures.before, basis = figures.basis;
    List<num> trail(num? Function(Tally t) read) => [
      for (final tally in figures.trail) read(tally) ?? double.nan,
    ];
    String? was(Object? value) =>
        value == null ? null : '${value == 0 ? 'None' : '$value'} ${figures.then}';
    Widget number(int value, {String suffix = ''}) =>
        RollingNumber(value: value, suffix: suffix, style: StatTile.figureStyle);
    final onTime = now.onTime, rating = now.rating, basket = now.basket;

    final tiles = [
      StatTile(
        label: 'Orders',
        icon: Icons.receipt_long_rounded,
        figure: number(now.orders),
        note: was(before?.orders),
        change: changeOf(now.orders, basis?.orders),
        trend: trail((t) => t.orders),
        onTap: () => onOrders(OrderView.all),
      ),
      StatTile(
        label: 'Average basket',
        icon: Icons.shopping_basket_rounded,
        value: basket == null ? 'None yet' : null,
        figure: basket == null
            ? null
            : RollingMoney(value: whole(basket), style: StatTile.figureStyle),
        note: was(before?.basket?.format(decimals: false)),
        change: changeOf(basket?.minor, basis?.basket?.minor),
        trend: trail((t) => t.basket?.minor),
      ),
      StatTile(
        label: 'On time',
        icon: Icons.timer_rounded,
        value: onTime == null ? 'None yet' : null,
        figure: onTime == null ? null : number((onTime * 100).round(), suffix: '%'),
        note: onTime == null ? null : '${now.kept} of ${now.promises} deliveries',
        trend: trail((t) => t.onTime),
        onTap: () => onOrders(OrderView.late),
      ),
      StatTile(
        label: 'New customers',
        icon: Icons.person_add_alt_1_rounded,
        figure: number(now.newcomers),
        note: was(before?.newcomers),
        change: changeOf(now.newcomers, before?.newcomers, little: 4),
        trend: trail((t) => t.newcomers),
        onTap: onCustomers,
      ),
      StatTile(
        label: 'Rating',
        icon: Icons.star_rounded,
        value: rating?.toStringAsFixed(1) ?? 'None yet',
        note: now.ratings == 0 ? null : 'From ${now.ratings} of ${now.orders} orders',
        trend: trail((t) => t.rating),
      ),
      StatTile(
        label: 'Cancelled',
        icon: Icons.cancel_rounded,
        figure: number(now.cancelled),
        note: was(before?.cancelled),
        change: changeOf(now.cancelled, before?.cancelled, little: 4),
        upIsGood: false,
        trend: trail((t) => t.cancelled),
        onTap: () => onOrders(OrderView.cancelled),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final wide = MediaQuery.textScalerOf(context).scale(1);
        final columns = (box.maxWidth / (150 * math.max(1, wide * 0.75))).floor().clamp(1, 3);
        return Column(
          spacing: Gap.m,
          children: [
            for (var i = 0; i < tiles.length; i += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Gap.m,
                  children: [
                    for (var k = i; k < i + columns; k++)
                      Expanded(child: k < tiles.length ? tiles[k] : const SizedBox()),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
