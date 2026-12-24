import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'figures.dart';
import 'sale_drop.dart';
import 'words.dart';

/// How the overview speaks about the time it looks at and the one before.
extension FiguresWords on Figures {
  /// "last Thursday", "the 7 days before".
  String get then =>
      period == Period.today ? 'last ${weekdayName(now)}' : 'the ${period.days} days before';

  /// How much more or less was sold than before: "₹1,340 more than by this time last
  /// Thursday". Without anything to compare with it is what a day brings on average.
  String get compared {
    final before = this.before;
    if (before == null) {
      return period == Period.today
          ? 'Compared with last week after the first 7 days'
          : '${whole(Money(total.sales.minor ~/ period.days))} a day on average';
    }
    final by = whole(total.sales) - whole(before.sales);
    final that = period == Period.today ? 'by this time $then' : 'in $then';
    if (before.sales.isZero) return 'Nothing was sold $that';
    if (by.isZero) return 'As much as $that';
    return '${by.isNegative ? -by : by} ${by.isNegative ? 'less' : 'more'} than $that';
  }

  double? get salesChange => changeOf(total.sales.minor, basis?.sales.minor);

  /// One label for each of [slices].
  List<({String short, String long})> get sliceNames => [
    for (final s in slices)
      if (period == Period.today)
        (
          short: clockLabel(s.start),
          long: '${clockLabel(s.start)} to ${minuteLabel((s.start.hour + 1) * 60)}',
        )
      else
        (
          short: period == Period.week ? weekdayShort(s.start.weekday) : dateLabel(s.start, now),
          long: dayOf(s.start) == dayOf(now)
              ? 'Today'
              : '${weekdayShort(s.start.weekday)} ${dateLabel(s.start, now)}',
        ),
  ];
}

/// Up or down by how much, with an arrow. Nothing without a [change].
class ChangeTag extends StatelessWidget {
  const ChangeTag(this.change, {super.key});

  /// As a share: 0.12 is up 12%.
  final double? change;

  @override
  Widget build(BuildContext context) {
    final by = change;
    if (by == null) return const SizedBox();
    final size = by.abs(), level = size < 0.005;
    final text = level
        ? 'Same'
        : size >= 9.995
        ? '999%+'
        : ChartFormat.percent(size);
    final tag = Tag(
      text,
      key: ValueKey((text, by > 0)),
      tone: level
          ? Tone.plain
          : by > 0
          ? Tone.good
          : Tone.bad,
      icon: level
          ? Icons.east_rounded
          : by > 0
          ? Icons.arrow_upward_rounded
          : Icons.arrow_downward_rounded,
    );
    return Semantics(
      label: level ? 'About the same' : '${by > 0 ? 'Up' : 'Down'} ${spoken(text)}',
      excludeSemantics: true,
      child: Swap(child: tag),
    );
  }
}

/// The number the overview is about: what was sold today. New sales drop into it from the
/// map above.
class TodayTotal extends StatelessWidget {
  const TodayTotal({super.key, required this.today, required this.number, required this.hits});

  final Figures today;

  /// Marks the number, so that the falling amounts know where to go.
  final GlobalKey number;

  /// Goes up each time one lands.
  final int hits;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: Gap.s,
          children: [
            Flexible(child: Text('Sales today', style: context.text.titleMedium)),
            ChangeTag(today.salesChange),
          ],
        ),
        Bump(
          hits: hits,
          child: RollingMoney(
            key: number,
            value: whole(today.total.sales),
            style: numberStyle(
              68,
              weight: FontWeight.w800,
              color: context.pal.ink,
            ).copyWith(letterSpacing: -2.4),
          ),
        ),
        Swap(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            today.compared,
            key: ValueKey(today.compared),
            style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
          ),
        ),
      ],
    ),
  );
}

/// When today's sales came in, hour by hour. The bar of this hour grows with every one.
class HoursPanel extends StatelessWidget {
  const HoursPanel({super.key, required this.today});

  final Figures today;

  @override
  Widget build(BuildContext context) => Panel(
    child: _Bars(today, label: 'Sales by the hour', empty: 'Nothing sold yet today'),
  );
}

class _Bars extends StatelessWidget {
  const _Bars(this.figures, {required this.label, required this.empty});

  final Figures figures;
  final String label, empty;

  @override
  Widget build(BuildContext context) {
    final names = figures.sliceNames;
    return BarChart(
      label: label,
      points: [
        for (final (i, s) in figures.slices.indexed)
          ChartPoint(names[i].short, s.app.minor, second: s.counter.minor, name: names[i].long),
      ],
      series: ('App', 'Counter'),
      format: ChartFormat.money,
      highlight: figures.current,
      height: 180,
      empty: empty,
    );
  }
}

/// What was sold in the chosen time, added up as it went by, over the same line for the time
/// before. Whichever is on top is doing better. For more than a day also what each day brought.
class SalesPanel extends StatelessWidget {
  const SalesPanel({super.key, required this.figures});

  final Figures figures;

  @override
  Widget build(BuildContext context) {
    final f = figures, names = f.sliceNames, today = f.period == Period.today;
    final quiet = context.text.bodySmall!.copyWith(color: context.pal.muted);
    const empty = 'Nothing sold in this time';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sales', style: context.text.titleMedium),
                Wrap(
                  spacing: Gap.s,
                  runSpacing: Gap.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    RollingMoney(
                      value: whole(f.total.sales),
                      style: numberStyle(32, color: context.pal.ink),
                    ),
                    ChangeTag(f.salesChange),
                  ],
                ),
                Swap(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(f.compared, key: ValueKey(f.compared), style: quiet),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.l),
          LineChart(
            label: 'Sales so far',
            points: [
              for (final (i, sum) in f.running.indexed)
                ChartPoint(names[i].short, sum.minor, name: names[i].long),
            ],
            before: f.runningBefore?.map((sum) => sum.minor).toList(),
            series: today
                ? ('Today', 'Last ${weekdayName(f.now)}')
                : ('These ${f.period.days} days', 'The ${f.period.days} before'),
            format: ChartFormat.money,
            height: 190,
            empty: empty,
          ),
          // The hours of today have their own chart at the top of the page.
          Unfold(
            child: today
                ? null
                : Padding(
                    key: const ValueKey('days'),
                    padding: const EdgeInsets.only(top: Gap.l),
                    child: _Bars(f, label: 'Sales by the day', empty: empty),
                  ),
          ),
        ],
      ),
    );
  }
}
