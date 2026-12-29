import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/day_bar.dart';
import '../staff/month_bar.dart';
import '../staff/older_orders.dart' show openedProvider;
import '../staff/past_orders.dart' show firstDayProvider;
import '../staff/report_link.dart';
import '../staff/rx_register.dart';
import '../staff/sales_parts.dart';
import 'drawer.dart';
import 'drawer_screen.dart';
import 'report.dart';
import 'widgets/adding_up.dart';
import 'widgets/report_panels.dart';

/// What a report can be about.
enum _Span {
  day('Day'),
  week('7 days', 7),
  days30('30 days', 30),
  month('Month');

  const _Span(this.label, [this.days]);

  final String label;
  final int? days;
}

/// How the shop is doing on a day, over a week, thirty days or a month of the calendar, and the
/// same as tables for whoever does the books.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  /// What the page that led here asked for, see [reportPath].
  late final ReportTime? _asked = reportTimeIn(GoRouterState.of(context).uri);
  late _Span _span = _asked?.day != null
      ? _Span.day
      : _Span.values.where((s) => s.days != null && s.days == _asked?.days).firstOrNull ??
            _Span.week;

  /// The day on show in [_Span.day]. Null is today.
  late DateTime? _day = _asked?.day;

  /// The month on show in [_Span.month]. Null until somebody has chosen one, see [_latest].
  DateTime? _month;

  /// The month to begin with. In the first days of a month people want to see the one before it.
  DateTime _latest(DateTime now) {
    final current = DateTime(now.year, now.month), opened = ref.read(openedProvider);
    final hadOne = opened != null && opened.isBefore(current);
    return now.day <= 10 && hadOne ? DateTime(now.year, now.month - 1) : current;
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), first = ref.watch(firstDayProvider);
    final day = _day ?? dayOf(now), month = _month ?? _latest(now);
    final ReportTime time = switch (_span) {
      _Span.day => (day: day, days: null, month: null),
      _Span.month => (day: null, days: null, month: month),
      final span => (day: null, days: span.days, month: null),
    };
    final answer = ref.watch(reportProvider(time));
    // Half the figures must not pass for all of them, so a failure hides what was there.
    final report = answer.hasError ? null : answer.value;
    return AppPage(
      title: 'Reports',
      actions: [
        RoundButton(
          icon: Icons.ios_share_rounded,
          label: 'Export',
          onTap: report == null
              ? null
              : () => _export(context, report, [
                  for (final c in ref.read(dayClosesProvider))
                    if (!c.day.isBefore(report.from) && !c.day.isAfter(report.to)) c,
                ]).ignore(),
        ),
      ],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CapsuleTabs(
              options: [for (final span in _Span.values) Choice(span, span.label)],
              value: _span,
              onChanged: (span) => setState(() => _span = span),
            ),
            Unfold(
              child: switch (_span) {
                _Span.day => Padding(
                  key: const ValueKey('day'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: DayBar(
                    day: day,
                    onChanged: (to) => setState(() => _day = to == dayOf(now) ? null : to),
                  ),
                ),
                _Span.month => Padding(
                  key: const ValueKey('month'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: MonthBar(
                    month: month,
                    latest: DateTime(now.year, now.month),
                    earliest: first == null ? null : DateTime(first.year, first.month),
                    note: '',
                    onChanged: (to) => setState(() => _month = to),
                  ),
                ),
                _ => null,
              },
            ),
          ],
        ),
        ...switch (answer) {
          AsyncValue(hasError: true, isLoading: false, :final error?) => [
            ErrorState(error: error, onRetry: () => askAgain(ref, time)),
          ],
          _ when report == null => const [SkeletonList(5)],
          _ when report.sales.orders == 0 => const [
            EmptyState(title: 'No sales', body: 'Try another date'),
          ],
          _ => _parts(report, now),
        },
        const PanelGroup(children: [RegisterRow(), DrawerRow()]),
      ],
    );
  }

  List<Widget> _parts(Report report, DateTime now) => [
    Arrive(
      child: SalesCard(
        report,
        now: now,
        onExplain: () => showAddingUp(context, report, when: report.when(now)).ignore(),
      ),
    ),
    Arrive(index: 1, child: MainTiles(report)),
    if (report.categories.isNotEmpty) Arrive(index: 2, child: CategoryPanel(report.categories)),
    const SectionTitle('Top products'),
    TopProducts(report.sellers),
    ChannelsPanel(report),
    PaymentsPanel(report.payments),
    if (report.delivery case final cost? when ref.watch(roleProvider) == Role.admin)
      DeliveryPanel(cost),
    // For a single day the chart of the sales says it already.
    if (!report.isDay) BusyHours(report.hours),
    const SectionTitle('GST'),
    GstRows(report.gst),
  ];
}

/// Offers the tables behind the figures.
Future<void> _export(BuildContext context, Report report, List<DayClose> counts) =>
    showAppSheet<void>(
      context,
      title: 'Export',
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('For Excel or Google Sheets', style: context.text.bodySmall),
          const SizedBox(height: Gap.l),
          PanelGroup(
            children: [
              for (final (icon, name, rows) in [
                (Icons.calendar_month_rounded, 'Daily sales', () => report.dayTable),
                (Icons.medication_rounded, 'Products', () => report.medicineTable),
                (Icons.receipt_long_rounded, 'Bills', () => report.billTable),
                (Icons.account_balance_rounded, 'GST by rate', () => report.gstTable),
                if (counts.isNotEmpty)
                  (Icons.point_of_sale_rounded, 'Cash drawer', () => drawerTable(counts)),
              ])
                Builder(
                  builder: (context) => PanelRow(
                    icon: icon,
                    title: name,
                    onTap: () =>
                        Share.csv(context, name: '$name ${report.span}', rows: rows()).ignore(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
