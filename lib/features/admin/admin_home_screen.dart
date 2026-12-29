import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/layout.dart' show Part;
import '../staff/day_bar.dart';
import '../staff/detail_panels.dart';
import '../staff/figures.dart';
import '../staff/past_orders.dart';
import '../staff/people_views.dart';
import '../staff/pulse.dart';
import '../staff/report_link.dart';
import '../staff/sales_figures.dart';
import '../staff/sales_parts.dart';
import '../staff/tiles.dart';
import '../staff/when_seen.dart';
import '../staff/words.dart';
import 'widgets/figures_sheet.dart';
import 'widgets/first_days.dart';
import 'widgets/first_steps.dart';
import 'widgets/needs.dart';
import 'widgets/needs_panel.dart';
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
/// a scooter sets off along the road. With a day of the calendar chosen, all of it is about that
/// day.
class _Pulse extends ConsumerStatefulWidget {
  const _Pulse();

  @override
  ConsumerState<_Pulse> createState() => _PulseState();
}

class _PulseState extends ConsumerState<_Pulse> with MinutePage {
  final _map = GlobalKey(), _total = GlobalKey();

  /// The day on show when it is over. Null is today, and goes on being that at midnight.
  DateTime? _day;
  Period _period = Period.today;

  /// How many times an amount has landed in the total.
  int _hits = 0;

  void _show(DateTime day) => setState(() {
    _day = day == dayOf(now) ? null : day;
    _period = Period.today;
  });

  void _orders(OrderView view) {
    ref.read(orderViewProvider.notifier).show(view);
    ref.read(orderDayProvider.notifier).show(_day);
    context.go(Paths.adminOrders);
  }

  void _open(Need need) {
    if (need.kind == NeedKind.rating) ref.read(seenRatingsProvider.notifier).add(need.id);
    context.push<void>(need.path).ignore();
  }

  void _customers() {
    ref.read(peopleViewProvider.notifier).show(PeopleView.customers);
    context.go(Paths.adminPeople);
  }

  @override
  Widget build(BuildContext context) {
    final now = this.now, day = _day;
    final today = ref.watch(figuresProvider((Period.today, now)));
    final past = day == null ? null : ref.watch(dayFiguresProvider(day));
    // Half the figures must not pass for all of them, so a failure hides what was there.
    final figures = past == null
        ? ref.watch(figuresProvider((_period, now)))
        : past.hasError
        ? null
        : past.value;
    final needs = ref.watch(needsProvider(now)), height = MapHero.heightOn(context);
    return Stack(
      children: [
        AppPage(
          title: 'Overview',
          actions: [
            RoundButton(
              icon: Icons.info_outline_rounded,
              label: 'Definitions',
              onTap: () => showFigureNotes(context),
            ),
            RoundButton(
              icon: Icons.notifications_none_rounded,
              label: 'Notifications',
              badge: ref.watch(unreadNoticesProvider),
              onTap: () => context.push<void>(Paths.notices).ignore(),
            ),
          ],
          hero: MapHero(
            map: PulseMap(key: _map, height: height, past: day == null ? null : figures),
            height: height,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: [
                DayBar(day: day ?? dayOf(now), onChanged: _show),
                DayTotal(figures: day == null ? today : figures, number: _total, hits: _hits),
              ],
            ),
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // What was dealt with elsewhere folds away when somebody is back to see it.
                Unfold(
                  child: day != null
                      ? null
                      : Padding(
                          key: const ValueKey('to do'),
                          padding: const EdgeInsets.only(bottom: Gap.l),
                          child: WhenSeen(
                            value: needs,
                            builder: (context, needs) => ToDoPanel(needs: needs, onOpen: _open),
                          ),
                        ),
                ),
                const SectionTitle('Performance'),
                Unfold(
                  child: day != null
                      ? null
                      : Padding(
                          key: const ValueKey('periods'),
                          padding: const EdgeInsets.only(top: Gap.m),
                          child: CapsuleTabs(
                            options: [for (final p in Period.values) Choice(p, p.label)],
                            value: _period,
                            onChanged: (period) => setState(() => _period = period),
                          ),
                        ),
                ),
                // The sales of a single day are at the top of the page.
                Unfold(
                  child: _period == Period.today || figures == null
                      ? null
                      : Padding(
                          key: const ValueKey('sales'),
                          padding: const EdgeInsets.only(top: Gap.l),
                          child: SalesPanel(figures: figures),
                        ),
                ),
              ],
            ),
            if (figures != null)
              ..._parts(figures)
            else if (past case AsyncError(:final error))
              ErrorState(error: error, onRetry: () => askForPastOrders(ref, daysAround(day!)))
            else
              const SkeletonList(3),
          ],
        ),
        // A sale of today has nothing to do with the day on show. It waits until today is back.
        if (day == null)
          Positioned.fill(
            child: SaleDrop(from: _map, into: _total, onLand: () => setState(() => _hits++)),
          ),
      ],
    );
  }

  List<Widget> _parts(Figures figures) {
    final categories = salesByCategory(
      figures.orders,
      products: ref.rows(Col.products),
      categories: ref.rows(Col.categories),
    );
    final sellers = bestSellers(figures.orders).take(3);
    return [
      SalesBars(figures: figures),
      _Tiles(figures: figures, onOrders: _orders, onCustomers: _customers),
      StepsPanel(steps: figures.steps),
      if (categories.isNotEmpty) CategoryPanel(categories),
      if (sellers.isNotEmpty) ...[
        const SectionTitle('Top products'),
        PanelGroup(children: [for (final seller in sellers) SellerRow(seller)]),
      ],
      CapsuleButton(
        label: 'Full report',
        icon: Icons.insights_rounded,
        tone: ButtonTone.soft,
        onPressed: () => context
            .push<void>(
              reportPath(
                day: _day ?? (_period == Period.today ? dayOf(now) : null),
                days: _period == Period.today ? null : _period.days,
              ),
            )
            .ignore(),
      ),
    ];
  }
}

/// The figures of a time with where each is heading. Those that stand for a list open it.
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
    String? versus(Object? value) => value == null ? null : 'vs $value';
    Widget number(int value, {String suffix = ''}) =>
        RollingNumber(value: value, suffix: suffix, style: StatTile.figureStyle);
    Widget money(Money value) => RollingMoney(value: whole(value), style: StatTile.figureStyle);
    // A day that is over has none for good.
    final nothing = figures.day == null ? 'None yet' : 'None';
    final onTime = now.onTime, rating = now.rating, basket = now.basket, profit = now.profit;

    return Column(
      children: [
        Part(
          gap: Gap.m,
          profit == null
              ? null
              : StatTile(
                  label: 'Profit',
                  icon: Icons.savings_rounded,
                  figure: money(profit),
                  note: now.priced < now.finished
                      ? 'From ${now.priced} of ${count(now.finished, 'order')}'
                      : versus(before?.profit == null ? null : whole(before!.profit!)),
                  change: changeOf(profit.minor, basis?.profit?.minor),
                  trend: trail((t) => t.profit?.minor),
                ),
        ),
        TileGrid(
          tiles: [
            StatTile(
              label: 'Orders',
              icon: Icons.receipt_long_rounded,
              figure: number(now.orders),
              note: versus(before?.orders),
              change: changeOf(now.orders, basis?.orders),
              trend: trail((t) => t.orders),
              onTap: () => onOrders(OrderView.all),
            ),
            StatTile(
              label: 'Average order',
              icon: Icons.shopping_basket_rounded,
              value: basket == null ? nothing : null,
              figure: basket == null ? null : money(basket),
              note: versus(before?.basket == null ? null : whole(before!.basket!)),
              change: changeOf(basket?.minor, basis?.basket?.minor),
              trend: trail((t) => t.basket?.minor),
            ),
            StatTile(
              label: 'On time',
              icon: Icons.timer_rounded,
              value: onTime == null ? nothing : null,
              figure: onTime == null ? null : number((onTime * 100).round(), suffix: '%'),
              note: onTime == null ? null : '${now.kept} of ${now.promises}',
              trend: trail((t) => t.onTime),
              onTap: () => onOrders(OrderView.late),
            ),
            StatTile(
              label: 'New customers',
              icon: Icons.person_add_alt_1_rounded,
              figure: number(now.newcomers),
              note: versus(before?.newcomers),
              change: changeOf(now.newcomers, before?.newcomers, little: 4),
              trend: trail((t) => t.newcomers),
              onTap: onCustomers,
            ),
            StatTile(
              label: 'Rating',
              icon: Icons.star_rounded,
              value: rating?.toStringAsFixed(1) ?? nothing,
              note: rating == null ? null : count(now.ratings, 'rating'),
              trend: trail((t) => t.rating),
            ),
            StatTile(
              label: 'Cancelled',
              icon: Icons.cancel_rounded,
              figure: number(now.cancelled),
              note: versus(before?.cancelled),
              change: changeOf(now.cancelled, before?.cancelled, little: 4),
              upIsGood: false,
              trend: trail((t) => t.cancelled),
              onTap: () => onOrders(OrderView.cancelled),
            ),
          ],
        ),
      ],
    );
  }
}
