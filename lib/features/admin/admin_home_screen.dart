import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/layout.dart' show Part;
import '../staff/detail_panels.dart';
import '../staff/figures.dart';
import '../staff/people_views.dart';
import '../staff/pulse.dart';
import '../staff/section.dart';
import '../staff/tiles.dart';
import '../staff/when_seen.dart';
import '../staff/words.dart';
import 'widgets/figures_sheet.dart';
import 'widgets/first_days.dart';
import 'widgets/first_steps.dart';
import 'widgets/needs.dart';
import 'widgets/needs_panel.dart';
import 'widgets/next_need.dart';
import 'widgets/order_views.dart';
import 'widgets/pulse_map.dart';
import 'widgets/remembered.dart';
import 'widgets/sale_drop.dart';
import 'widgets/sales_panels.dart';

/// The overview. A new pharmacy has nothing to look over yet, so until its first order it is the
/// list of what is left to do.
class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isNew = ref.watch(firstDaysProvider);
    // Counts from here on, so that the very first order drops into the total as well.
    if (isNew) ref.watch(landedProvider);
    return AnimatedSwitcher(
      duration: Motion.reduced(context) ? Duration.zero : Motion.base,
      // The new page lies below the old one, which clears away. So the map stands still, and
      // two texts are never read through each other.
      switchInCurve: const Threshold(0),
      switchOutCurve: const Interval(0.4, 1),
      layoutBuilder: (now, before) => Stack(children: [?now, ...before]),
      child: KeyedSubtree(key: ValueKey(isNew), child: isNew ? const FirstDays() : const _Pulse()),
    );
  }
}

/// The pulse of the pharmacy. Everything on it is live: when an order comes in anywhere, its
/// amount drops from the map into the total, the total rolls, the bar of this hour grows and
/// a scooter sets off along the road.
class _Pulse extends ConsumerStatefulWidget {
  const _Pulse();

  @override
  ConsumerState<_Pulse> createState() => _PulseState();
}

class _PulseState extends ConsumerState<_Pulse> with EveryMinute {
  final _map = GlobalKey(), _total = GlobalKey(), _needs = GlobalKey();
  Period _period = Period.today;

  /// How many times an amount has landed in the total.
  int _hits = 0;

  void _orders(OrderView view) {
    ref.read(orderViewProvider.notifier).show(view);
    context.go(Paths.adminOrders);
  }

  void _open(Need need) {
    if (need.kind == NeedKind.rating) ref.read(seenRatingsProvider.notifier).add(need.id);
    context.push<void>(need.path).ignore();
  }

  void _toNeeds() {
    if (_needs.currentContext case final list?) {
      Scrollable.ensureVisible(
        list,
        duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
        curve: Motion.out,
      ).ignore();
    }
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
    final needs = ref.watch(needsProvider(now)), height = MapHero.heightOn(context);
    return Stack(
      children: [
        AppPage(
          title: 'Overview',
          subtitle: pulseWords(
            open: ref.watch(openOrdersProvider.select((orders) => orders.length)),
            needs: needs.length,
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
            // What was dealt with elsewhere folds away when somebody is back to see it.
            WhenSeen(
              value: needs,
              builder: (context, needs) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Part(
                    needs.isEmpty ? null : NextNeed(needs: needs, onOpen: _open, onAll: _toNeeds),
                    gap: Gap.m,
                  ),
                  HoursPanel(today: today),
                  const SizedBox(height: Gap.l),
                  NeedsPanel(key: _needs, needs: needs, onOpen: _open),
                ],
              ),
            ),
            // Right above everything it changes, so that people see it change.
            Section(
              'How it is going',
              child: Column(
                children: [
                  CapsuleTabs(
                    options: [for (final p in Period.values) Choice(p, p.label)],
                    value: _period,
                    onChanged: (period) => setState(() => _period = period),
                  ),
                  // The sales of today are at the top of the page.
                  Unfold(
                    child: _period == Period.today
                        ? null
                        : Padding(
                            key: const ValueKey('sales'),
                            padding: const EdgeInsets.only(top: Gap.l),
                            child: SalesPanel(figures: figures),
                          ),
                  ),
                ],
              ),
            ),
            _Tiles(figures: figures, onOrders: _orders, onCustomers: _customers),
            StepsPanel(steps: figures.steps),
            PanelGroup(
              children: [
                PanelRow(
                  icon: Icons.insights_rounded,
                  title: 'Best sellers and busy hours',
                  subtitle: 'In the reports, with GST and how people paid',
                  onTap: () => context.push<void>(Paths.shopReports).ignore(),
                ),
              ],
            ),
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
        note: now.orders == 0 ? null : 'From ${now.ratings} of ${count(now.orders, 'order')}',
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
    return TileGrid(tiles: tiles);
  }
}
