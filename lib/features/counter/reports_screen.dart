import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/month_bar.dart';
import '../staff/older_orders.dart' show openedProvider;
import '../staff/rx_register.dart';
import 'drawer.dart';
import 'drawer_screen.dart';
import 'report.dart';
import 'widgets/adding_up.dart';
import 'widgets/report_panels.dart';

/// How the shop is doing over a week, thirty days or a month of the calendar, and the same as
/// tables for whoever does the books.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  /// How many days the report covers. Null shows a month of the calendar.
  int? _days = 7;

  /// The month on show when [_days] is null. Null until somebody has chosen one, see [_latest].
  DateTime? _month;

  /// The month to begin with. In the first days of a month people want to see the one before it.
  DateTime _latest(DateTime now) {
    final current = DateTime(now.year, now.month), opened = ref.read(openedProvider);
    final hadOne = opened != null && opened.isBefore(current);
    return now.day <= 10 && hadOne ? DateTime(now.year, now.month - 1) : current;
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final month = _days == null ? _month ?? _latest(now) : null;
    final answer = ref.watch(reportProvider((days: _days, month: month)));
    // Half the figures must not pass for all of them, so a failure hides what was there.
    final report = answer.hasError ? null : answer.value;
    return AppPage(
      title: 'Reports',
      actions: [
        RoundButton(
          icon: Icons.ios_share_rounded,
          label: 'Share as a table',
          onTap: report == null
              ? null
              : () => _share(context, report, now, [
                  for (final c in ref.read(dayClosesProvider))
                    if (!c.day.isBefore(report.from) && !c.day.isAfter(report.to)) c,
                ]).ignore(),
        ),
      ],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceChips(
              options: const [Choice(7, '7 days'), Choice(30, '30 days'), Choice(null, 'Month')],
              value: _days,
              onChanged: (days) => setState(() => _days = days),
            ),
            Unfold(
              child: month == null
                  ? null
                  : Padding(
                      key: const ValueKey('months'),
                      padding: const EdgeInsets.only(top: Gap.m),
                      child: MonthBar(
                        month: month,
                        latest: DateTime(now.year, now.month),
                        note: report == null
                            ? null
                            : '${count(report.sales.orders, 'order')}${report.runs ? ' so far' : ''}',
                        onChanged: (to) => setState(() => _month = to),
                      ),
                    ),
            ),
            Unfold(
              alignment: Alignment.topLeft,
              child: switch (report == null ? '' : _aside(report, now)) {
                '' => null,
                final words => Padding(
                  key: ValueKey(words),
                  padding: const EdgeInsets.only(top: Gap.s),
                  child: Text(words, style: context.text.bodySmall),
                ),
              },
            ),
          ],
        ),
        ...switch (answer) {
          AsyncValue(hasError: true, isLoading: false, :final error?) => [
            ErrorState(error: error, onRetry: () => askAgain(ref, month!)),
          ],
          _ when report == null => const [SkeletonList(5)],
          _ when report.sales.orders == 0 => [
            EmptyState(
              title: month == null ? 'No sales in these days' : 'No sales in ${monthLabel(month)}',
              body: 'Orders from the app and sales over the counter are counted here.',
            ),
          ],
          _ => _parts(report, now),
        },
        const PanelGroup(children: [RegisterRow(), DrawerRow()]),
      ],
    );
  }

  List<Widget> _parts(Report report, DateTime now) => [
    Arrive(
      child: SalesTiles(
        report,
        now: now,
        onExplain: () => showAddingUp(context, report, when: _spanWords(report, now)).ignore(),
      ),
    ),
    Arrive(index: 1, child: SalesLine(report, now: now)),
    Arrive(
      index: 2,
      child: ReportPanel(
        'What sells',
        note: 'Goods only, before offers and delivery',
        child: RingChart(
          label: 'Sales by category',
          format: ChartFormat.money,
          slices: [for (final c in report.categories) RingSlice(c.name, c.total.minor)],
        ),
      ),
    ),
    const SectionTitle('Best sellers'),
    BestSellers(report.sellers),
    ChannelsPanel(report),
    PaymentsPanel(report.payments),
    if (report.delivery case final cost? when ref.watch(roleProvider) == Role.admin)
      DeliveryPanel(cost),
    BusyHours(report.hours),
    const SectionTitle('GST in these prices'),
    GstRows(report.gst),
  ];

  /// Which days these are, and from when on they can be compared with others.
  static String _aside(Report report, DateTime now) => [
    if (report.month == null) _spanWords(report, now),
    if (report.comparesFrom case final from?)
      report.month == null
          ? 'Comparisons start on ${dateLabel(from, now)}'
          : 'Comparisons start with ${monthLabel(from)}',
  ].join('. ');
}

/// "20 May to 18 Jun".
String _spanWords(Report report, DateTime now) =>
    '${dateLabel(report.from, now)} to ${dateLabel(report.to, now)}';

/// Offers the tables behind the figures.
Future<void> _share(BuildContext context, Report report, DateTime now, List<DayClose> counts) =>
    showAppSheet<void>(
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
                  'With every number, and without names',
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
                if (counts.isNotEmpty)
                  (
                    Icons.point_of_sale_rounded,
                    'The drawer',
                    'What was counted in the evenings',
                    'Cash counted',
                    () => drawerTable(counts),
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
