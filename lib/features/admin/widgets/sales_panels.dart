import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/day_bar.dart' show shortDay;
import '../../staff/figures.dart';
import '../../staff/sales_figures.dart' show daysAfter;
import '../../staff/sales_parts.dart';
import '../../staff/words.dart';
import 'sale_drop.dart';

// What was sold, the way the overview shows it: the total of a day, its hours, and the days of a
// week or a month, with the time before beside them.

/// How the overview speaks about the time it looks at and the one before.
extension FiguresWords on Figures {
  /// What these figures stand beside: "last Thursday", "Wed, 3 Jun", "previous 7 days".
  String get then => switch (period) {
    Period.today when day != null => shortDay(daysAfter(day!, -7), now),
    Period.today => 'last ${weekdayName(now)}',
    _ => 'previous ${period.days} days',
  };

  /// How much more was sold than before, as a share. Null when there is too little to compare
  /// with, see [changeOf].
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
          long: shortDay(dayOf(s.start), now),
        ),
  ];
}

/// The number the overview is about: what was sold on the day it shows. New sales drop into it
/// from the map above.
class DayTotal extends StatelessWidget {
  const DayTotal({super.key, required this.figures, required this.number, required this.hits});

  /// Null while they are on their way from the pharmacy's records.
  final Figures? figures;

  /// Marks the number, so that the falling amounts know where to go.
  final GlobalKey number;

  /// Goes up each time one lands.
  final int hits;

  static final _style = numberStyle(68, weight: FontWeight.w800).copyWith(letterSpacing: -2.4);

  @override
  Widget build(BuildContext context) {
    final f = figures;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sales', style: context.text.titleMedium!.copyWith(color: context.pal.muted)),
          if (f == null)
            SizedBox(
              height: measureText('0', _style, MediaQuery.textScalerOf(context)).height,
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: SkeletonGroup(child: Skeleton(width: 200, height: 52, radius: Corner.s)),
              ),
            )
          else ...[
            Bump(
              hits: hits,
              child: RollingMoney(
                key: number,
                value: whole(f.total.sales),
                style: _style.copyWith(color: context.pal.ink),
              ),
            ),
            SalesTrend(
              now: f.total.sales,
              before: f.before?.sales,
              share: f.salesChange,
              then: f.then,
            ),
          ],
        ],
      ),
    );
  }
}

/// When the sales came in: hour by hour for a single day, otherwise day by day. One chart for all
/// of them, so its bars split up and join again when the time changes. The bar of this hour, or of
/// today, grows with every sale.
class SalesBars extends StatelessWidget {
  const SalesBars({super.key, required this.figures});

  final Figures figures;

  /// A day that is over points out its best hour.
  int? get _best {
    final slices = figures.slices;
    var best = 0;
    for (final (i, s) in slices.indexed) {
      if (s.app + s.counter > slices[best].app + slices[best].counter) best = i;
    }
    return slices.isEmpty ? null : best;
  }

  @override
  Widget build(BuildContext context) {
    final names = figures.sliceNames;
    final title = figures.period == Period.today ? 'Sales by hour' : 'Daily sales';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Text(title, style: context.text.titleMedium)),
          const SizedBox(height: Gap.m),
          BarChart(
            label: title,
            points: [
              for (final (i, s) in figures.slices.indexed)
                ChartPoint(
                  names[i].short,
                  s.app.minor,
                  second: s.counter.minor,
                  name: names[i].long,
                ),
            ],
            series: ('App', 'Counter'),
            format: ChartFormat.moneyWhole,
            highlight: figures.current ?? _best,
            height: 180,
            empty: 'No sales',
          ),
        ],
      ),
    );
  }
}

/// What was sold in the chosen days, added up as they went by, over the same line for the days
/// before. Whichever is on top is doing better. A single day has its own place at the top of the
/// page.
class SalesPanel extends StatelessWidget {
  const SalesPanel({super.key, required this.figures});

  final Figures figures;

  @override
  Widget build(BuildContext context) {
    final f = figures, names = f.sliceNames;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total sales', style: context.text.titleMedium),
                const SizedBox(height: Gap.xs),
                RollingMoney(
                  value: whole(f.total.sales),
                  style: numberStyle(36, color: context.pal.ink),
                ),
                SalesTrend(
                  now: f.total.sales,
                  before: f.before?.sales,
                  share: f.salesChange,
                  then: f.then,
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
            series: (f.period.label, asLine(f.then)),
            format: ChartFormat.moneyWhole,
            height: 180,
            empty: 'No sales',
          ),
        ],
      ),
    );
  }
}
