import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'rides.dart';
import 'widgets/figure_row.dart';
import 'widgets/purse_halves.dart';
import 'widgets/trip_row.dart';

/// What the work brings in, week by week, and the money between the rider and the pharmacy.
class EarningsScreen extends ConsumerWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(meProvider) == null) return const AppPage(title: 'Earnings');
    return AppPage(
      title: 'Earnings',
      children: [
        Arrive(
          child: PurseHalves(
            owed: Money(ref.watch(balanceProvider(LedgerKind.earning))),
            cash: Money(ref.watch(balanceProvider(LedgerKind.cash))),
          ),
        ),
        const Arrive(index: 1, child: _Weeks()),
        const Arrive(index: 2, child: _Settlements()),
      ],
    );
  }
}

/// One week as a chart and a line for each day of work in it.
class _Weeks extends ConsumerStatefulWidget {
  const _Weeks();

  @override
  ConsumerState<_Weeks> createState() => _WeeksState();
}

class _WeeksState extends ConsumerState<_Weeks> {
  /// How many weeks ago the one on the screen is.
  int _ago = 0;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), today = dayOf(now);
    final this_ = mondayOf(today);
    final most = weeksBack(ref.watch(daysProvider).keys, now);
    final ago = _ago.clamp(0, most);
    final monday = DateTime(this_.year, this_.month, this_.day - 7 * ago);
    final week = ref.watch(weekProvider(monday));
    final trips = [for (final d in week) ...d.trips];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: Gap.xs,
                children: [
                  Expanded(child: Text(_name(ago, monday, now), style: context.text.titleLarge)),
                  if (most > 0) ...[
                    _Turn(
                      Icons.chevron_left_rounded,
                      'The week before',
                      ago == most ? null : () => setState(() => _ago = ago + 1),
                    ),
                    _Turn(
                      Icons.chevron_right_rounded,
                      'The week after',
                      ago == 0 ? null : () => setState(() => _ago = ago - 1),
                    ),
                  ],
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RollingMoney(
                  value: Money.sum(week.map((d) => d.earned)),
                  style: numberStyle(48, color: context.pal.ink),
                ),
              ),
              Text(
                trips.isEmpty ? 'No trips' : workLabel(trips),
                style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
              ),
              const SizedBox(height: Gap.l),
              BarChart(
                label: 'What you earned, day by day',
                height: 190,
                format: ChartFormat.money,
                highlight: week.indexWhere((d) => d.day == today),
                series: week.any((d) => d.tips.isPositive) ? ('Trips', 'Tips') : null,
                empty: ago == 0 ? 'The trips of this week show up here' : 'You did not ride',
                points: [
                  for (final d in week)
                    ChartPoint(
                      weekdayShort(d.day.weekday),
                      (d.earned - d.tips).minor,
                      second: d.tips.minor,
                      name: '${weekdayShort(d.day.weekday)} ${dateLabel(d.day, now)}',
                    ),
                ],
              ),
            ],
          ),
        ),
        Unfold(
          child: trips.isEmpty
              ? null
              : Padding(
                  key: ValueKey(monday),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: PanelGroup(
                    children: [
                      for (final d in week.reversed)
                        if (d.trips.isNotEmpty)
                          FigureRow(
                            title: workdayLabel(d.day, now),
                            subtitle: workLabel(d.trips),
                            value: '${d.earned}',
                            onTap: () => _open(context, d.day, now),
                          ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  static String _name(int ago, DateTime monday, DateTime now) => switch (ago) {
    0 => 'This week',
    1 => 'Last week',
    _ =>
      '${dateLabel(monday, now)} to '
          '${dateLabel(DateTime(monday.year, monday.month, monday.day + 6), now)}',
  };

  static void _open(BuildContext context, DateTime day, DateTime now) => showAppSheet<void>(
    context,
    title: workdayLabel(day, now),
    padding: EdgeInsets.zero,
    builder: (_) => _DaySheet(day),
  ).ignore();
}

/// On to another week. It fades where there is none.
class _Turn extends StatelessWidget {
  const _Turn(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: Motion.quick,
    opacity: onTap == null ? 0.3 : 1,
    child: RoundButton(icon: icon, label: label, onTap: onTap),
  );
}

/// The trips of one day and what they came to.
class _DaySheet extends ConsumerWidget {
  const _DaySheet(this.day);

  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final work = ref.watch(dayProvider(day));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RollingMoney(
                  value: work.earned,
                  style: numberStyle(48, color: context.pal.ink),
                ),
              ),
              Text(
                workLabel(work.trips),
                style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.m),
        for (final trip in work.trips) TripRow(trip),
      ],
    );
  }
}

/// Money that changed hands: pay from the pharmacy, cash to the pharmacy.
class _Settlements extends ConsumerStatefulWidget {
  const _Settlements();

  @override
  ConsumerState<_Settlements> createState() => _SettlementsState();
}

class _SettlementsState extends ConsumerState<_Settlements> {
  bool _everything = false;

  /// Old ones stay out of the way until somebody asks for them.
  static const _few = 4;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(settlementsProvider), now = ref.watch(clockProvider)();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Paid out and handed in',
          action: all.length <= _few
              ? null
              : _everything
              ? 'Show fewer'
              : 'Show all ${all.length}',
          onAction: () => setState(() => _everything = !_everything),
        ),
        const SizedBox(height: Gap.s),
        if (all.isEmpty)
          Text(
            'When the pharmacy pays you, or you hand in cash, it is written down here.',
            style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
          )
        else
          AnimatedSize(
            duration: Motion.reduced(context) ? Duration.zero : Motion.base,
            curve: Motion.out,
            alignment: Alignment.topCenter,
            child: PanelGroup(
              children: [
                for (final e in all.take(_everything ? all.length : _few)) _row(context, e, now),
              ],
            ),
          ),
      ],
    );
  }

  static Widget _row(BuildContext context, LedgerEntry e, DateTime now) {
    final pal = context.pal, pay = e.kind == LedgerKind.earning;
    return FigureRow(
      key: ValueKey(e.id),
      icon: pay ? Icons.south_west_rounded : Icons.north_east_rounded,
      color: pay ? pal.goodSoft : pal.sunken,
      ink: pay ? pal.good : pal.muted,
      title: pay ? 'Paid to you' : e.title,
      subtitle: '${pay ? '' : 'Cash, '}${dayTimeLabel(e.at, now)}',
      value: '${e.amount < 0 ? Money(-e.amount) : Money(e.amount)}',
    );
  }
}
