import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/open_hours.dart';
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
import 'widgets/work_tile.dart';

/// Today at the counter: the shutter, what needs a person now, how the day is going and
/// what is running out.
class ShopHomeScreen extends ConsumerWidget {
  const ShopHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Today',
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
        const SectionTitle('Sales today'),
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
        const SizedBox(height: 14),
        MinuteBuilder(
          builder: (context, now) {
            final toGo = ref.watch(openOrdersProvider.select((orders) => orders.length));
            final (title, text) = _meaning(shop, now, toGo);
            return Semantics(
              liveRegion: true,
              child: Stretch(
                child: Swap(
                  child: Column(
                    key: ValueKey(title),
                    spacing: 6,
                    children: [
                      _State(title, isOpen: shop.openOn(now)),
                      if (text != null)
                        Text(text, textAlign: TextAlign.center, style: context.text.bodySmall),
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

  /// What the shutter means at [now], and what customers can still do or wait for.
  static (String title, String? text) _meaning(ShopSettings shop, DateTime now, int toGo) {
    if (shop.openOn(now)) return (openWords(shop), null);
    // Nobody but the shopkeeper knows when a shutter goes up again that they pulled down.
    final opens = shop.open ? opensWhen(shop, now) : null;
    return (
      shop.opensOnDay(shop.shopDayOf(now)) ? 'Closed' : 'Closed today',
      opens != null
          ? 'Opens $opens'
          : toGo > 0
          ? '${count(toGo, 'order')} still to deliver'
          : 'Customers can order for later',
    );
  }
}

/// "Open until 9 pm", in the colour of what it says.
class _State extends StatelessWidget {
  const _State(this.words, {required this.isOpen});

  final String words;
  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (ink, back) = isOpen ? (pal.good, pal.goodSoft) : (pal.bad, pal.badSoft);
    return DecoratedBox(
      decoration: ShapeDecoration(color: back, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 16, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Gap.s,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 9),
            ),
            Flexible(
              child: Text(words, style: context.text.titleSmall!.copyWith(color: ink)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sales, orders and the average order beside the same weekday last week, and when in the day
/// they came in.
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
          label: change.total == null ? 'Total' : 'Total vs last $day',
          figure: RollingMoney(value: today.total, style: style),
          change: change.total,
          trend: [for (final d in week) d.minor],
        ),
        TileRow(
          tiles: [
            StatTile(
              label: 'Orders',
              figure: RollingNumber(value: today.orders, style: style),
              change: change.orders,
            ),
            StatTile(
              label: 'Average order',
              figure: RollingMoney(value: whole(today.basket), style: style),
              change: change.basket,
            ),
          ],
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sales by hour', style: context.text.titleMedium),
              const SizedBox(height: Gap.m),
              BarChart(
                label: 'Sales by hour today',
                height: 190,
                series: hours.any((h) => h.counter.isPositive) ? const ('App', 'Counter') : null,
                format: ChartFormat.money,
                highlight: hours.indexWhere((h) => h.hour == now.hour),
                empty: 'No sales yet',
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

/// What is running low and what expires soon.
class _Stock extends ConsumerWidget {
  const _Stock({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(productsProvider);
    final low = runningLow(products, now).length, soon = expiringSoon(products, now).length;

    void open(StockFilter filter) {
      ref.read(stockViewProvider.notifier).show(filter);
      context.go(Paths.shopStock);
    }

    return TileRow(
      tiles: [
        WorkTile(
          art: const Spot(SpotKind.stock, size: WorkTile.artSize),
          label: 'Running low',
          count: low,
          onTap: () => open(low == 0 ? StockFilter.all : StockFilter.low),
        ),
        WorkTile(
          art: const Spot(SpotKind.waiting, size: WorkTile.artSize),
          label: 'Expiring soon',
          count: soon,
          onTap: () => open(soon == 0 ? StockFilter.all : StockFilter.expiring),
        ),
      ],
    );
  }
}
