import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'figures.dart';
import 'widgets/every_minute.dart';
import 'widgets/needs_you.dart';
import 'widgets/notice_bell.dart';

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
        const Arrive(child: _Door()),
        Arrive(
          index: 1,
          child: EveryMinute(builder: (context, now) => NeedsYou(now: now)),
        ),
        const SectionTitle('Today so far'),
        Arrive(
          index: 2,
          child: EveryMinute(builder: (context, now) => _Figures(now: now)),
        ),
        const SectionTitle('Stock'),
        _Stock(now: now),
      ],
    );
  }
}

/// The shutter, and what it means for customers when it is up or down.
class _Door extends ConsumerWidget {
  const _Door();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    return Column(
      children: [
        ShopShutter(
          open: shop.open,
          name: shop.name,
          height: 214,
          onChanged: (open) async {
            await ref.read(apiProvider).setShopOpen(open);
            // Orders can come in from now on, so this is the moment to ask.
            if (open && context.mounted) unawaited(askForAlerts(context, AlertTopic.work));
          },
        ),
        const SizedBox(height: Gap.m),
        EveryMinute(
          builder: (context, now) {
            final (title, text) = _meaning(shop, now, ref.watch(openOrdersProvider).length);
            return Semantics(
              liveRegion: true,
              child: Swap(
                child: Column(
                  key: ValueKey(title),
                  children: [
                    Text(title, textAlign: TextAlign.center, style: context.text.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  static (String title, String text) _meaning(ShopSettings shop, DateTime now, int open) {
    final hours = '${minuteLabel(shop.opensAt)} to ${minuteLabel(shop.closesAt)}';
    if (shop.openOn(now)) return ('Open', 'Customers can order for right now.');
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
    final orders = ref.watch(ordersProvider);
    final (:today, :before) = todayAgainstLastWeek(orders, now);
    final hours = hourlySales(orders, dayOf(now));
    final week = dailySales(orders, daysAfter(dayOf(now), -6), 7);
    final day = weekdayOf(now);
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        StatTile(
          label: 'Sales',
          figure: RollingMoney(value: today.total, style: style),
          change: changeFrom(before.total.minor, today.total.minor),
          note: 'Last $day by this time ${before.total}',
          trend: [for (final d in week) d.minor],
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.m,
            children: [
              Expanded(
                child: StatTile(
                  label: 'Orders',
                  figure: RollingNumber(value: today.orders, style: style),
                  change: changeFrom(before.orders, today.orders),
                  note: 'Last $day ${before.orders}',
                ),
              ),
              Expanded(
                child: StatTile(
                  label: 'Average basket',
                  figure: RollingMoney(value: today.basket, style: style),
                  change: changeFrom(before.basket.minor, today.basket.minor),
                  note: 'Last $day ${before.basket}',
                ),
              ),
            ],
          ),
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
                series: const ('App', 'Counter'),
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

    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.trending_down_rounded,
          title: 'Running low',
          subtitle: names(low.map((p) => p.name), 'Every shelf is well filled'),
          value: low.isEmpty ? null : '${low.length}',
          onTap: () => context.go(Paths.shopStock),
        ),
        PanelRow(
          icon: Icons.event_busy_rounded,
          title: 'Expiring soon',
          subtitle: names(
            soon.map((s) => s.product.name),
            'Nothing in the next $expirySoonDays days',
          ),
          value: soon.isEmpty ? null : '${soon.length}',
          onTap: () => context.go(Paths.shopStock),
        ),
      ],
    );
  }
}
