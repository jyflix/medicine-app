import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/large_text.dart';
import '../staff/minute_builder.dart';
import '../staff/notice_bell.dart';
import '../staff/order_steps.dart';
import '../staff/riders_here.dart';
import '../staff/sales_figures.dart';
import '../staff/shelves.dart';
import '../staff/unpack_bag.dart';
import '../staff/when_seen.dart';
import '../staff/words.dart';
import 'widgets/needs_you.dart';

/// Today at the counter: the shutter, what needs a person now, how the day is going and
/// what is running out.
class ShopHomeScreen extends ConsumerWidget {
  const ShopHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Today',
      subtitle: me == null ? null : '${greeting(now)}, ${me.firstName}',
      actions: const [NoticeBell()],
      children: [
        Arrive(
          child: MinuteBuilder(
            builder: (_, now) => _Door(
              waits:
                  watchWaiting(ref, now).rows +
                  RidersHere.others(context, ref).length +
                  ref.watch(comingBackProvider).length,
            ),
          ),
        ),
        Arrive(
          index: 1,
          child: MinuteBuilder(
            builder: (_, now) => WhenSeen(
              value: watchWaiting(ref, now),
              builder: (_, waiting) => NeedsYou(waiting, now: now),
            ),
          ),
        ),
        const SectionTitle('Today so far'),
        Arrive(
          index: 2,
          child: MinuteBuilder(builder: (context, now) => _Figures(now: now)),
        ),
        const SectionTitle('Stock'),
        _Stock(now: now),
      ],
    );
  }
}

/// The shutter, and what it means for customers when it is up or down. With much to do the
/// shop is smaller, so that the work fits below it.
class _Door extends ConsumerStatefulWidget {
  const _Door({required this.waits});

  /// How many things wait for a person.
  final int waits;

  @override
  ConsumerState<_Door> createState() => _DoorState();
}

class _DoorState extends ConsumerState<_Door> {
  static const _tall = 214.0, _low = 150.0, _many = 4;

  /// Decided when somebody comes to the page, and not while they look at it: what they are
  /// about to touch stays where it is. Only once all is done the shop has its place back.
  late bool _isBusy = widget.waits >= _many;
  late bool _here = TickerMode.valuesOf(context).enabled;
  Timer? _soon;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final here = TickerMode.valuesOf(context).enabled;
    if (here == _here) return;
    _here = here;
    _soon?.cancel();
    // Together with the rows that fold up then.
    if (here) _soon = Timer(Motion.base, () => setState(() => _isBusy = widget.waits >= _many));
  }

  @override
  void didUpdateWidget(_Door old) {
    super.didUpdateWidget(old);
    if (widget.waits == 0) _isBusy = false;
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopProvider);
    // A tablet has the room for both.
    final isShort = MediaQuery.sizeOf(context).height < 960;
    return Column(
      children: [
        TweenAnimationBuilder(
          tween: Tween<double>(end: _isBusy && isShort ? _low : _tall),
          duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
          curve: Motion.travel,
          // A day off begins and ends at midnight, also while nobody touches the phone.
          builder: (context, height, _) => MinuteBuilder(
            builder: (context, now) => ShopShutter(
              open: shop.shutterUpOn(now),
              name: shop.name,
              height: height,
              onChanged: (open) async {
                await ref.read(apiProvider).setShopOpen(open);
                // Orders can come in from now on, so this is the moment to ask.
                if (open && context.mounted) unawaited(askForAlerts(context, AlertTopic.work));
              },
            ),
          ),
        ),
        const SizedBox(height: Gap.m),
        MinuteBuilder(
          builder: (context, now) {
            final open = ref.watch(openOrdersProvider.select((orders) => orders.length));
            final (title, text) = _meaning(shop, now, open);
            return Semantics(
              liveRegion: true,
              child: Stretch(
                child: Swap(
                  child: Column(
                    key: ValueKey(title),
                    spacing: 2,
                    children: [
                      Text(title, textAlign: TextAlign.center, style: context.text.titleLarge),
                      if (text != null)
                        Text(
                          text,
                          textAlign: TextAlign.center,
                          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  static (String title, String? text) _meaning(ShopSettings shop, DateTime now, int open) {
    final hours = '${minuteLabel(shop.opensAt)} to ${minuteLabel(shop.closesAt)}';
    if (shop.openOn(now)) return ('Open', null);
    final day = shop.shopDayOf(now);
    if (!shop.opensOnDay(day)) {
      return (
        'Closed today, ${weekdayLabel(day.weekday)}',
        'Customers can only order for a later day. Pull the shutter up to open for today.',
      );
    }
    if (shop.open) {
      return ('Outside your hours', 'Until $hours, customers can only order for a later time.');
    }
    return (
      'Closed',
      open == 0
          ? 'Customers can only order for a later time.'
          : 'Customers can only order for a later time. '
                '${open == 1 ? '1 order still has' : '$open orders still have'} to go out.',
    );
  }
}

/// Sales, orders and the average basket beside the same weekday last week, and when in the
/// day they came in.
class _Figures extends ConsumerWidget {
  const _Figures({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(salesProvider);
    final (:today, :before) = todayAgainstLastWeek(orders, now);
    final change = changes(before, today);
    final hours = hourlySales(orders, dayOf(now));
    final week = dailySales(orders, daysAfter(dayOf(now), -6), 7);
    final day = weekdayName(now);
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        StatTile(
          label: 'Sales',
          figure: RollingMoney(value: today.total, style: style),
          change: change.total,
          note: 'Last $day by this time ${before.total}',
          trend: [for (final d in week) d.minor],
        ),
        TileRow(
          tiles: [
            StatTile(
              label: 'Orders',
              figure: RollingNumber(value: today.orders, style: style),
              change: change.orders,
              note: 'Last $day ${before.orders}',
            ),
            StatTile(
              label: 'Average basket',
              figure: RollingMoney(value: today.basket, style: style),
              change: change.basket,
              note: 'Last $day ${before.basket}',
            ),
          ],
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sales by the hour', style: context.text.titleMedium),
              const SizedBox(height: Gap.m),
              BarChart(
                label: 'Sales by the hour today',
                height: 190,
                series: hours.any((h) => h.counter.isPositive) ? const ('App', 'Counter') : null,
                format: ChartFormat.money,
                highlight: hours.indexWhere((h) => h.hour == now.hour),
                empty: 'The first sale of the day shows here',
                points: [
                  for (final h in hours)
                    ChartPoint(
                      _hourLabel(h.hour),
                      h.app.minor,
                      second: h.counter.minor,
                      name: '${minuteLabel(h.hour * 60)} to ${minuteLabel(h.hour * 60 + 60)}',
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// "9 am" needs more room than there is under a bar.
  static String _hourLabel(int hour) =>
      use24HourClock ? '$hour' : '${hour % 12 == 0 ? 12 : hour % 12}${hour < 12 ? 'a' : 'p'}';
}

/// What is running low and what expires soon, in two lines.
class _Stock extends ConsumerWidget {
  const _Stock({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(productsProvider);
    final low = runningLow(products, now), soon = expiringSoon(products, now);
    String names(Iterable<String> all, String none) {
      final unique = {...all};
      return unique.isEmpty
          ? none
          : joinWords([...unique.take(2), if (unique.length > 2) '${unique.length - 2} more']);
    }

    void open(StockFilter filter) {
      ref.read(stockViewProvider.notifier).show(filter);
      context.go(Paths.shopStock);
    }

    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.trending_down_rounded,
          title: 'Running low',
          subtitle: names(low.map((p) => p.name), 'Every shelf is well filled'),
          value: low.isEmpty ? null : '${low.length}',
          onTap: () => open(low.isEmpty ? StockFilter.all : StockFilter.low),
        ),
        PanelRow(
          icon: Icons.event_busy_rounded,
          title: 'Expiring soon',
          subtitle: names(
            soon.map((s) => s.product.name),
            'Nothing in the next $expirySoonDays days',
          ),
          value: soon.isEmpty ? null : '${soon.length}',
          onTap: () => open(soon.isEmpty ? StockFilter.all : StockFilter.expiring),
        ),
      ],
    );
  }
}
