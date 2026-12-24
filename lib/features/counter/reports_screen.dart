import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'figures.dart';
import 'report.dart';
import 'rx_register.dart';
import 'widgets/folding_group.dart';
import 'widgets/shares.dart';

/// How the shop is doing over a week, a month or a quarter, and the same as tables for
/// whoever does the books.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(_days));
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Reports',
      actions: [
        RoundButton(
          icon: Icons.ios_share_rounded,
          label: 'Share as a table',
          onTap: () => _share(context, report, now).ignore(),
        ),
      ],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceChips(
              options: const [Choice(7, '7 days'), Choice(30, '30 days'), Choice(90, '90 days')],
              value: _days,
              onChanged: (days) => setState(() => _days = days),
            ),
            const SizedBox(height: Gap.s),
            Text(_spanWords(report, now), style: context.text.bodySmall),
          ],
        ),
        if (report.sales.orders == 0)
          const EmptyState(
            title: 'No sales in these days',
            body: 'Orders from the app and sales over the counter are counted here.',
          )
        else ...[
          Arrive(child: _Tiles(report, days: _days)),
          Arrive(index: 1, child: _SalesLine(report, days: _days)),
          Arrive(
            index: 2,
            child: _Sheet(
              'What sells',
              child: RingChart(
                label: 'Sales by category',
                format: ChartFormat.money,
                slices: [for (final c in report.categories) RingSlice(c.name, c.total.minor)],
              ),
            ),
          ),
          const SectionTitle('Best sellers'),
          _BestSellers(report.sellers),
          _Sheet(
            'App and counter',
            child: SplitCapsule(
              left: (label: 'App', sales: report.app),
              right: (label: 'Counter', sales: report.counter),
            ),
          ),
          _Sheet(
            'How people paid',
            child: ShareBars([
              for (final e in _byAmount(report.payments))
                (icon: e.key.icon, label: e.key.label, amount: e.value),
            ]),
          ),
          _Sheet('Busiest hours', child: _BusyWeek(report.hours)),
          const SectionTitle('GST in these prices'),
          _Gst(report.gst),
        ],
        const PanelGroup(children: [RegisterRow()]),
      ],
    );
  }

  static List<MapEntry<PayMethod, Money>> _byAmount(Map<PayMethod, Money> payments) =>
      payments.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// "20 May to 18 Jun".
String _spanWords(Report report, DateTime now) =>
    '${dateLabel(report.from, now)} to ${dateLabel(report.to, now)}';

/// Offers the tables behind the figures.
Future<void> _share(BuildContext context, Report report, DateTime now) => showAppSheet<void>(
  context,
  title: 'Share as a table',
  builder: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${_spanWords(report, now)}, for Excel or Google Sheets.'),
      const SizedBox(height: Gap.l),
      PanelGroup(
        children: [
          for (final (icon, title, text, file, rows) in [
            (
              Icons.calendar_month_rounded,
              'Day by day',
              'Orders and sales of each day',
              'Sales by day',
              () => report.dayTable,
            ),
            (
              Icons.medication_rounded,
              'By medicine',
              'How many were sold, and for how much',
              'Sales by medicine',
              () => report.medicineTable,
            ),
            (
              Icons.receipt_long_rounded,
              'Every bill',
              'For the books, without names',
              'Bills',
              () => report.billTable,
            ),
            (
              Icons.account_balance_rounded,
              'GST by rate',
              'For the tax return',
              'GST',
              () => report.gstTable,
            ),
          ])
            Builder(
              builder: (context) => PanelRow(
                icon: icon,
                title: title,
                subtitle: text,
                onTap: () =>
                    Share.csv(context, name: '$file ${report.span}', rows: rows()).ignore(),
              ),
            ),
        ],
      ),
    ],
  ),
);

/// A titled panel for one chart.
class _Sheet extends StatelessWidget {
  const _Sheet(this.title, {required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: context.text.titleMedium)),
        const SizedBox(height: Gap.l),
        child,
      ],
    ),
  );
}

class _Tiles extends StatelessWidget {
  const _Tiles(this.report, {required this.days});

  final Report report;
  final int days;

  @override
  Widget build(BuildContext context) {
    final Report(:sales, :before) = report;
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    return Column(
      spacing: Gap.m,
      children: [
        StatTile(
          label: 'Sales',
          figure: RollingMoney(value: sales.total, style: style),
          change: before == null ? null : changeFrom(before.total.minor, sales.total.minor),
          note: before == null
              ? '${Money(sales.total.minor ~/ days)} on an average day'
              : 'The $days days before ${before.total}',
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.m,
            children: [
              Expanded(
                child: StatTile(
                  label: 'Orders',
                  figure: RollingNumber(value: sales.orders, style: style),
                  change: before == null ? null : changeFrom(before.orders, sales.orders),
                  note: before == null ? null : 'Before ${before.orders}',
                ),
              ),
              Expanded(
                child: StatTile(
                  label: 'Average basket',
                  figure: RollingMoney(value: sales.basket, style: style),
                  change: before == null
                      ? null
                      : changeFrom(before.basket.minor, sales.basket.minor),
                  note: before == null ? null : 'Before ${before.basket}',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SalesLine extends ConsumerWidget {
  const _SalesLine(this.report, {required this.days});

  final Report report;
  final int days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final compares = report.before != null;
    return _Sheet(
      days > 31 ? 'An average day, week by week' : 'Day by day',
      child: LineChart(
        label: 'Sales of the last $days days',
        format: ChartFormat.money,
        height: 210,
        series: compares ? ('These $days days', 'The $days before') : null,
        before: compares ? [for (final s in report.steps) s.before!.minor] : null,
        points: [
          for (final (:first, :last, :sales, before: _) in report.steps)
            ChartPoint(
              days <= 7 ? weekdayShort(first.weekday) : dateLabel(first, now),
              sales.minor,
              name: first == last
                  ? '${weekdayShort(first.weekday)}, ${dateLabel(first, now)}'
                  : '${dateLabel(first, now)} to ${dateLabel(last, now)}',
            ),
        ],
      ),
    );
  }
}

/// The five best, and more of them on request.
class _BestSellers extends StatefulWidget {
  const _BestSellers(this.sellers);

  final List<Seller> sellers;

  @override
  State<_BestSellers> createState() => _BestSellersState();
}

class _BestSellersState extends State<_BestSellers> {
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
            trailing: AnimatedRotation(
              turns: _all ? 0.5 : 0,
              duration: Motion.reduced(context) ? Duration.zero : Motion.base,
              child: Icon(Icons.expand_more_rounded, color: context.pal.muted),
            ),
            onTap: () => setState(() => _all = !_all),
          ),
      ],
    );
  }
}

/// Orders by weekday and hour, without the hours in which nothing ever happens.
class _BusyWeek extends StatelessWidget {
  const _BusyWeek(this.hours);

  final List<List<int>> hours;

  @override
  Widget build(BuildContext context) {
    final used = [
      for (var h = 0; h < 24; h++)
        if (hours.any((day) => day[h] > 0)) h,
    ];
    final first = used.isEmpty ? 9 : math.min(used.first, 9);
    final last = used.isEmpty ? 20 : math.max(used.last, 20);
    return HeatGrid.week(
      label: 'Orders by weekday and hour',
      firstHour: first,
      values: [for (final day in hours) day.sublist(first, last + 1)],
      format: (n) => count(n.round(), 'order'),
    );
  }
}

class _Gst extends StatelessWidget {
  const _Gst(this.rates);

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
