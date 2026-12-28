import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/order_parts.dart' show PayMethodWords;
import '../../staff/large_text.dart';
import '../../staff/sales_figures.dart';
import '../report.dart';
import 'folding_group.dart';
import 'shares.dart';

// The panels of a report, one for each question that it answers.

/// How a report speaks about its days and about the time before them.
extension ReportWords on Report {
  /// "These 30 days", "Jun 2026".
  String get name => month == null ? 'These $days days' : monthLabel(from);

  /// "The 30 days before", "May 2026", or "By 18 May" as long as the month runs.
  String nameBefore(DateTime now) => switch (month) {
    null => 'The $days days before',
    _ when runs => 'By ${dateLabel(DateTime(from.year, from.month - 1, to.day), now)}',
    _ => monthLabel(DateTime(from.year, from.month - 1)),
  };
}

/// A titled panel for one part of the report.
class ReportPanel extends StatelessWidget {
  const ReportPanel(this.title, {super.key, this.note, required this.child});

  final String title;

  /// What the figures leave out, so that nobody has to wonder.
  final String? note;
  final Widget child;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: context.text.titleMedium)),
        if (note case final note?) Text(note, style: context.text.bodySmall),
        const SizedBox(height: Gap.l),
        child,
      ],
    ),
  );
}

/// What was sold, what is left of it, in how many orders, and what one of them brings in.
class SalesTiles extends StatelessWidget {
  const SalesTiles(this.report, {super.key, required this.now, required this.onExplain});

  final Report report;
  final DateTime now;

  /// Somebody wants to know what is in the sales.
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) {
    final Report(:sales, :before, :earned) = report;
    final left = earned.sales - earned.cost;
    final change = before == null ? null : changes(before, sales);
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    return Column(
      spacing: Gap.m,
      children: [
        StatTile(
          label: 'Sales',
          figure: RollingMoney(value: sales.total, style: style),
          change: change?.total,
          note: before == null
              ? '${Money(sales.total.minor ~/ report.days)} on an average day'
              : '${report.nameBefore(now)} ${before.total}',
          arrow: true,
          onTap: onExplain,
        ),
        // Only for those who write down what a pack cost.
        if (earned.known > 0)
          StatTile(
            label: 'What is left',
            figure: RollingMoney(
              value: left,
              style: left.isNegative ? style.copyWith(color: context.pal.warn) : style,
            ),
            note: [
              'After GST and buying the goods',
              // Fewer than the orders beside it, as those on their way are not in it either.
              if (earned.known < earned.orders)
                'Counts the ${earned.known} of ${count(earned.orders, 'finished order')} with a '
                    'buying price.',
            ].join('. '),
          ),
        TileRow(
          tiles: [
            StatTile(
              label: 'Orders',
              figure: RollingNumber(value: sales.orders, style: style),
              change: change?.orders,
              note: before == null ? null : 'Before ${before.orders}',
            ),
            StatTile(
              label: 'Average basket',
              figure: RollingMoney(value: sales.basket, style: style),
              change: change?.basket,
              note: before == null ? null : 'Before ${before.basket}',
            ),
          ],
        ),
      ],
    );
  }
}

/// Every day of the report, over the days before in a dotted line.
class SalesLine extends StatelessWidget {
  const SalesLine(this.report, {super.key, required this.now});

  final Report report;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final compares = report.before != null, days = report.days;
    return ReportPanel(
      'Day by day',
      child: LineChart(
        label: report.month == null
            ? 'Sales of the last $days days'
            : 'Sales in ${monthLabel(report.from)}',
        format: ChartFormat.money,
        height: 210,
        series: compares
            ? (
                report.name,
                report.month == null
                    ? 'The $days before'
                    : monthLabel(DateTime(report.from.year, report.from.month - 1)),
              )
            : null,
        before: compares ? [for (final s in report.steps) ?s.before?.minor] : null,
        points: [
          for (final (:day, :sales, before: _) in report.steps)
            ChartPoint(
              days <= 7 ? weekdayShort(day.weekday) : dateLabel(day, now),
              sales.minor,
              name: '${weekdayShort(day.weekday)}, ${dateLabel(day, now)}',
            ),
        ],
      ),
    );
  }
}

/// The five best, and more of them on request.
class BestSellers extends StatefulWidget {
  const BestSellers(this.sellers, {super.key});

  final List<Seller> sellers;

  @override
  State<BestSellers> createState() => _BestSellersState();
}

class _BestSellersState extends State<BestSellers> {
  static const _few = 5, _many = 20;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final most = math.min(widget.sellers.length, _many);
    return FoldingGroup(
      rows: [
        for (final (:line, :units, :total) in widget.sellers.take(_all ? _many : _few))
          PanelRow(
            key: ValueKey(line.productId),
            leading: MedicineArt.line(line, size: 48),
            title: line.name,
            subtitle: '$units sold',
            value: '$total',
          ),
        if (most > _few)
          PanelRow(
            key: const ValueKey('more'),
            title: _all ? 'Show fewer' : 'Show ${most - _few} more',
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

  @override
  Widget build(BuildContext context) {
    final Report(:app, :counter) = report;
    final all = math.max(1, (app.total + counter.total).minor);
    Half half(String label, Sales sales) => (
      label: label,
      amount: sales.total,
      note: '${ChartFormat.percent(sales.total.minor / all)}, ${count(sales.orders, 'order')}',
    );
    return ReportPanel(
      'App and counter',
      child: SplitCapsule(left: half('App', app), right: half('Counter', counter)),
    );
  }
}

/// How people paid, the most used way on top.
class PaymentsPanel extends StatelessWidget {
  const PaymentsPanel(this.payments, {super.key});

  final Map<PayMethod, Money> payments;

  @override
  Widget build(BuildContext context) {
    final byAmount = payments.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return ReportPanel(
      'How people paid',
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
              Text(
                [
                  if (each.isPositive)
                    'You add ${each.format(decimals: false)} a trip'
                  else if (each.isNegative)
                    '${(-each).format(decimals: false)} a trip stays with you'
                  else
                    'It pays for itself',
                  if (free > 0) '$free of $trips were free',
                ].join(', '),
                style: context.text.bodySmall,
              ),
              const SizedBox(height: Gap.l),
              SplitCapsule(
                left: (
                  label: 'From customers',
                  amount: fromCustomers,
                  note: 'For delivery and packing',
                ),
                right: (
                  label: 'To riders',
                  amount: toRiders,
                  note: 'For ${count(trips, 'trip')}, without tips',
                ),
              ),
            ],
          ),
        ),
        PanelRow(
          icon: Icons.tune_rounded,
          title: 'Delivery prices',
          subtitle: 'In the shop settings',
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
        PanelRow(title: 'At $percent%', subtitle: 'On goods worth $taxable', value: '$tax'),
      if (rates.length > 1)
        PanelRow(title: 'Together', value: '${Money.sum(rates.map((r) => r.tax))}'),
    ],
  );
}
