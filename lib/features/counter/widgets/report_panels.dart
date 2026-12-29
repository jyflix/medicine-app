import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/order_parts.dart' show PayMethodWords;
import '../../staff/day_bar.dart' show shortDay;
import '../../staff/large_text.dart';
import '../../staff/sales_figures.dart';
import '../../staff/sales_parts.dart';
import '../../staff/words.dart';
import '../report.dart';
import 'folding_group.dart';
import 'shares.dart';

// The panels of a report, one for each question that it answers.

/// How a report speaks about its days and about the time before them.
extension ReportWords on Report {
  /// "Wed, 10 Jun", "Jun 2026", "12 Jun to 18 Jun".
  String when(DateTime now) => isDay
      ? shortDay(from, now)
      : month != null
      ? monthLabel(from)
      : '${dateLabel(from, now)} to ${dateLabel(to, now)}';

  /// What it is compared with: "last Thursday", "Wed, 3 Jun", "previous 7 days", "May 2026", or
  /// "1 to 18 May" as long as the month runs.
  String then(DateTime now) {
    if (isDay) return runs ? 'last ${weekdayName(from)}' : shortDay(daysAfter(from, -7), now);
    if (month == null) return 'previous $days days';
    final earlier = DateTime(from.year, from.month - 1);
    return runs
        ? '1 to ${dateLabel(DateTime(earlier.year, earlier.month, to.day), now)}'
        : monthLabel(earlier);
  }
}

/// What was sold: the number the report is about, how it moved, and when it came in.
class SalesCard extends StatelessWidget {
  const SalesCard(this.report, {super.key, required this.now, required this.onExplain});

  final Report report;
  final DateTime now;

  /// Somebody wants to know what is in the sales.
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) {
    final Report(:sales, :before, :comparesFrom) = report;
    final then = report.then(now);
    // The bars above say which day or month it is.
    final days = report.month == null && !report.isDay
        ? Text(report.when(now), style: context.text.bodySmall)
        : null;
    // Large letters leave no room for them beside the button.
    final below = isLargeText(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sales', style: context.text.titleMedium),
                    if (!below) ?days,
                  ],
                ),
              ),
              const SizedBox(width: Gap.m),
              CapsuleButton(
                label: 'Breakdown',
                tone: ButtonTone.soft,
                small: true,
                expand: false,
                celebrate: false,
                onPressed: onExplain,
              ),
            ],
          ),
          if (below) ?days,
          const SizedBox(height: Gap.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: RollingMoney(
              value: sales.total,
              style: numberStyle(44, weight: FontWeight.w800, color: context.pal.ink),
            ),
          ),
          const SizedBox(height: Gap.xs),
          if (before == null && comparesFrom != null)
            Text(
              'Comparison from '
              '${report.month == null ? dateLabel(comparesFrom, now) : monthLabel(comparesFrom)}',
              style: context.text.bodySmall,
            )
          else
            SalesTrend(
              now: sales.total,
              before: before?.total,
              share: before == null ? null : changes(before, sales).total,
              then: then,
            ),
          const SizedBox(height: Gap.l),
          report.isDay ? _hours() : _days(then),
        ],
      ),
    );
  }

  Widget _hours() {
    final hours = report.byHour;
    var best = 0;
    for (final (i, h) in hours.indexed) {
      if (h.app + h.counter > hours[best].app + hours[best].counter) best = i;
    }
    final present = hours.indexWhere((h) => h.hour == now.hour);
    return BarChart(
      label: 'Sales by hour',
      format: ChartFormat.moneyWhole,
      series: ('App', 'Counter'),
      highlight: report.runs && present >= 0 ? present : best,
      points: [
        for (final (:hour, :app, :counter) in hours)
          ChartPoint(
            clockLabel(DateTime(0, 1, 1, hour)),
            app.minor,
            second: counter.minor,
            name: '${clockLabel(DateTime(0, 1, 1, hour))} to ${minuteLabel((hour + 1) * 60)}',
          ),
      ],
    );
  }

  Widget _days(String then) {
    final compares = report.before != null;
    return LineChart(
      label: 'Daily sales',
      format: ChartFormat.moneyWhole,
      height: 210,
      series: compares
          ? (report.month == null ? 'Last ${report.days} days' : report.when(now), asLine(then))
          : null,
      before: compares ? [for (final s in report.steps) ?s.before?.minor] : null,
      points: [
        for (final (:day, :sales, before: _) in report.steps)
          ChartPoint(
            report.days <= 7 ? weekdayShort(day.weekday) : dateLabel(day, now),
            sales.minor,
            name: shortDay(day, now),
          ),
      ],
    );
  }
}

/// What is left of the sales, in how many orders they came, and what one of them brings in.
class MainTiles extends StatelessWidget {
  const MainTiles(this.report, {super.key});

  final Report report;

  @override
  Widget build(BuildContext context) {
    final Report(:sales, :before, :earned) = report;
    final profit = earned.sales - earned.cost;
    final change = before == null ? null : changes(before, sales);
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    return Column(
      spacing: Gap.m,
      children: [
        // Only for those who write down what a pack cost.
        if (earned.known > 0)
          StatTile(
            label: 'Profit',
            icon: Icons.savings_rounded,
            figure: RollingMoney(
              value: whole(profit),
              style: profit.isNegative ? style.copyWith(color: context.pal.warn) : style,
            ),
            // Fewer than the orders below, as those on their way are not in it either.
            note: earned.known < earned.orders
                ? 'From ${earned.known} of ${count(earned.orders, 'order')}'
                : null,
          ),
        TileRow(
          tiles: [
            StatTile(
              label: 'Orders',
              icon: Icons.receipt_long_rounded,
              figure: RollingNumber(value: sales.orders, style: style),
              change: change?.orders,
              note: before == null ? null : 'vs ${before.orders}',
            ),
            StatTile(
              label: 'Average order',
              icon: Icons.shopping_basket_rounded,
              figure: RollingMoney(value: whole(sales.basket), style: style),
              change: change?.basket,
              note: before == null ? null : 'vs ${whole(before.basket)}',
            ),
          ],
        ),
      ],
    );
  }
}

/// The five best sellers, and more of them on request.
class TopProducts extends StatefulWidget {
  const TopProducts(this.sellers, {super.key});

  final List<Seller> sellers;

  @override
  State<TopProducts> createState() => _TopProductsState();
}

class _TopProductsState extends State<TopProducts> {
  static const _few = 5, _many = 20;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final most = math.min(widget.sellers.length, _many);
    return FoldingGroup(
      rows: [
        for (final seller in widget.sellers.take(_all ? _many : _few))
          SellerRow(seller, key: ValueKey(seller.line.productId)),
        if (most > _few)
          PanelRow(
            key: const ValueKey('more'),
            title: _all ? 'Show less' : 'Show ${most - _few} more',
            open: _all,
            onTap: () => setState(() => _all = !_all),
          ),
      ],
    );
  }
}

/// What came in through the app and what over the counter.
class ChannelsPanel extends StatelessWidget {
  const ChannelsPanel(this.report, {super.key});

  final Report report;

  static Half _half(String label, Sales sales) =>
      (label: label, amount: sales.total, note: count(sales.orders, 'order'));

  @override
  Widget build(BuildContext context) => ReportPanel(
    'Sales channels',
    child: SplitCapsule(left: _half('App', report.app), right: _half('Counter', report.counter)),
  );
}

/// How people paid, the most used way on top.
class PaymentsPanel extends StatelessWidget {
  const PaymentsPanel(this.payments, {super.key});

  final Map<PayMethod, Money> payments;

  @override
  Widget build(BuildContext context) {
    final byAmount = payments.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return ReportPanel(
      'Payment methods',
      child: ShareBars([
        for (final e in byAmount) (icon: e.key.icon, label: e.key.label, amount: e.value),
      ]),
    );
  }
}

/// Orders by weekday and hour. The hours from 9 to 20 are always there, earlier and later ones only
/// as far as somebody ordered in them.
class BusyHours extends StatelessWidget {
  const BusyHours(this.hours, {super.key});

  final List<List<int>> hours;

  @override
  Widget build(BuildContext context) {
    final used = [
      for (var h = 0; h < 24; h++)
        if (hours.any((day) => day[h] > 0)) h,
    ];
    final first = used.isEmpty ? 9 : math.min(used.first, 9);
    final last = used.isEmpty ? 20 : math.max(used.last, 20);
    return ReportPanel(
      'Busiest hours',
      child: HeatGrid.week(
        label: 'Orders by weekday and hour',
        firstHour: first,
        values: [for (final day in hours) day.sublist(first, last + 1)],
        format: (n) => count(n.round(), 'order'),
      ),
    );
  }
}

/// What customers paid for bringing their orders, and what it cost. The owner decides about
/// both, in the settings that this leads to.
class DeliveryPanel extends StatelessWidget {
  const DeliveryPanel(this.cost, {super.key});

  final DeliveryCost cost;

  @override
  Widget build(BuildContext context) {
    final DeliveryCost(:fromCustomers, :toRiders, :trips, :free) = cost;
    final each = Money(((toRiders - fromCustomers).minor / trips).round());
    return PanelGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text('Delivery', style: context.text.titleMedium)),
              const SizedBox(height: Gap.l),
              SplitCapsule(
                left: (
                  label: 'Fees',
                  amount: fromCustomers,
                  note: free == 0 ? 'None free' : '$free of $trips free',
                ),
                right: (
                  label: 'Rider pay',
                  amount: toRiders,
                  note: count(trips, 'delivery', 'deliveries'),
                ),
              ),
            ],
          ),
        ),
        PanelRow(
          title: each.isNegative ? 'Profit per delivery' : 'Cost per delivery',
          value: '${whole(each.isNegative ? -each : each)}',
        ),
        PanelRow(
          title: 'Delivery prices',
          onTap: () => context.push<void>('${Paths.adminSettings}?open=delivery').ignore(),
        ),
      ],
    );
  }
}

/// The GST inside the prices, rate by rate.
class GstRows extends StatelessWidget {
  const GstRows(this.rates, {super.key});

  final List<GstTotal> rates;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final (:percent, :taxable, :tax) in rates)
        PanelRow(title: '$percent%', subtitle: 'On $taxable', value: '$tax'),
      if (rates.length > 1)
        PanelRow(title: 'Total', value: '${Money.sum(rates.map((r) => r.tax))}'),
    ],
  );
}
