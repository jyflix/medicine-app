import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'month_bar.dart';
import 'past_orders.dart';
import 'sales_figures.dart';
import 'words.dart';

/// Opens a calendar in which every day is tinted by what was sold on it. Completes with the one
/// that was tapped, or null.
Future<DateTime?> showDayCalendar(BuildContext context, {required DateTime day}) =>
    showAppSheet<DateTime>(
      context,
      title: 'Select date',
      builder: (context) => _DayCalendar(day: day),
    );

class _DayCalendar extends ConsumerStatefulWidget {
  const _DayCalendar({required this.day});

  /// The day on show.
  final DateTime day;

  @override
  ConsumerState<_DayCalendar> createState() => _DayCalendarState();
}

class _DayCalendarState extends ConsumerState<_DayCalendar> {
  late DateTime _month = DateTime(widget.day.year, widget.day.month);

  void _show(DateTime month) => setState(() => _month = month);

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), today = dayOf(now);
    final first = ref.watch(firstDayProvider) ?? today,
        next = DateTime(_month.year, _month.month + 1);
    final earliest = DateTime(first.year, first.month), latest = DateTime(now.year, now.month);
    // The days can be chosen before their tints are here, and also when those cannot be had.
    final past = ref.watch(pastOrdersProvider((from: _month, to: next))).value;
    final sales = past == null
        ? null
        : dailySales(withPast(ref.watch(salesProvider), past), _month, daysAfter(next, -1).day);
    void swipe(DragEndDetails drag) {
      final by = (drag.primaryVelocity ?? 0) < 0 ? 1 : -1;
      final to = DateTime(_month.year, _month.month + by);
      if (!to.isBefore(earliest) && !to.isAfter(latest)) _show(to);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonthBar(month: _month, latest: latest, earliest: earliest, note: '', onChanged: _show),
        const SizedBox(height: Gap.l),
        GestureDetector(
          onHorizontalDragEnd: swipe,
          behavior: HitTestBehavior.translucent,
          // Some months need a row more than others.
          child: Stretch(
            child: SalesMonth(
              key: ValueKey(_month),
              month: _month,
              sales: sales,
              first: first,
              today: today,
              selected: widget.day,
              onPick: (day) => Navigator.pop(context, day),
            ),
          ),
        ),
        const SizedBox(height: Gap.l),
        // With large letters the button moves below the scale.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Gap.m,
          runSpacing: Gap.m,
          children: [
            const _Scale(),
            CapsuleButton(
              label: 'Today',
              tone: ButtonTone.soft,
              small: true,
              expand: false,
              onPressed: () => Navigator.pop(context, today),
            ),
          ],
        ),
        const SizedBox(height: Gap.s),
      ],
    );
  }
}

/// How strong the tints of the days are, from a weak day to the best one. In steps, because those
/// are easier to tell apart, and without the shades on which no number can be read well.
const _tints = [0.0, 0.14, 0.3, 0.8, 1.0];

/// A month of days, each in a tint that says how much was sold on it: the more, the stronger.
class SalesMonth extends StatefulWidget {
  const SalesMonth({
    super.key,
    required this.month,
    required this.sales,
    required this.first,
    required this.today,
    required this.selected,
    required this.onPick,
  });

  /// The first day of the month.
  final DateTime month;

  /// What was sold on each of its days. Null as long as that is not known.
  final List<Money>? sales;

  /// The days from [first] to [today] can be chosen.
  final DateTime first, today;
  final DateTime selected;
  final ValueChanged<DateTime> onPick;

  @override
  State<SalesMonth> createState() => _SalesMonthState();
}

class _SalesMonthState extends State<SalesMonth> with SingleTickerProviderStateMixin {
  /// The tints open one after another, once they are known.
  late final _open = AnimationController(vsync: this, duration: Motion.slow);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _play();
  }

  @override
  void didUpdateWidget(SalesMonth old) {
    super.didUpdateWidget(old);
    _play();
  }

  void _play() {
    if (widget.sales == null || _open.value > 0 || _open.isAnimating) return;
    Motion.reduced(context) ? _open.value = 1 : _open.forward().ignore();
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  /// The tint for every day on which something was sold.
  List<double?> get _shades {
    final sales = widget.sales ?? const <Money>[];
    final sold = [
      for (final s in sales)
        if (s.isPositive) s.minor,
    ]..sort();
    if (sold.isEmpty) return const [];
    final low = sold.first, span = sold.last - low;
    return [
      for (final s in sales)
        if (!s.isPositive)
          null
        else if (span == 0)
          _tints[2]
        else
          _tints[((s.minor - low) / span * (_tints.length - 1)).round()],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final SalesMonth(:month, :sales, :first, :today, :selected) = widget;
    final count = DateTime(month.year, month.month + 1, 0).day, shades = _shades;
    // Weeks start on Monday.
    final lead = month.weekday - 1, rows = ((lead + count) / 7).ceil();
    return Column(
      children: [
        ExcludeSemantics(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Row(
              children: [
                for (var weekday = 1; weekday <= 7; weekday++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(weekdayShort(weekday), style: context.text.bodySmall),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Gap.xs),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var i = row * 7 - lead; i < row * 7 - lead + 7; i++)
                Expanded(
                  child: i < 0 || i >= count
                      ? const SizedBox(height: _Day.high)
                      : _Day(
                          day: daysAfter(month, i),
                          sales: sales?[i],
                          tint: shades.elementAtOrNull(i),
                          open: _open.drive(
                            CurveTween(
                              curve: Interval(
                                0.5 * i / count,
                                0.5 + 0.5 * i / count,
                                curve: Motion.out,
                              ),
                            ),
                          ),
                          isToday: daysAfter(month, i) == today,
                          selected: daysAfter(month, i) == selected,
                          onPick:
                              daysAfter(month, i).isBefore(first) ||
                                  daysAfter(month, i).isAfter(today)
                              ? null
                              : widget.onPick,
                        ),
                ),
            ],
          ),
      ],
    );
  }
}

/// One day of a [SalesMonth]. Without [onPick] there is nothing to see on it.
class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.sales,
    required this.tint,
    required this.open,
    required this.isToday,
    required this.selected,
    required this.onPick,
  });

  static const high = 46.0;

  final DateTime day;
  final Money? sales;

  /// From 0 to 1, for [ChartColors.heat]. Null leaves the day plain.
  final double? tint;

  /// How far the tint has opened.
  final Animation<double> open;
  final bool isToday, selected;
  final ValueChanged<DateTime>? onPick;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, onPick = this.onPick;
    final back = tint == null ? null : pal.heat(tint!);
    final plain = onPick == null ? pal.muted.withValues(alpha: 0.45) : pal.ink;
    final face = SizedBox(
      height: high,
      child: Center(
        child: Container(
          width: 42,
          height: 42,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: selected
                ? Border.all(color: pal.ink, width: 2)
                : isToday
                ? Border.all(color: pal.primary, width: 1.5)
                : null,
          ),
          child: AnimatedBuilder(
            animation: open,
            builder: (context, _) => Stack(
              alignment: Alignment.center,
              children: [
                if (back != null)
                  Positioned.fill(
                    child: Transform.scale(
                      scale: open.value,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(shape: const CircleBorder(), color: back),
                      ),
                    ),
                  ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    style: numberStyle(
                      15,
                      weight: isToday || selected ? FontWeight.w800 : FontWeight.w500,
                      // Changes as the tint passes below it.
                      color: back == null || open.value < 0.5 ? plain : pal.inkOn(back),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (onPick == null) return ExcludeSemantics(child: face);
    return Pressable(
      onTap: () => onPick(day),
      depth: 0.9,
      shape: const CircleBorder(),
      selected: selected,
      label: [
        '${weekdayLabel(day.weekday)} ${fullDateLabel(day)}',
        if (sales case final sold?) sold.isZero ? 'no sales' : spoken('${whole(sold)}'),
      ].join(', '),
      child: face,
    );
  }
}

/// What the tints mean.
class _Scale extends StatelessWidget {
  const _Scale();

  @override
  Widget build(BuildContext context) {
    final words = context.text.bodySmall;
    return MergeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          spacing: 5,
          children: [
            Text('Low', style: words),
            for (final tint in _tints)
              DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const CircleBorder(),
                  color: context.pal.heat(tint),
                ),
                child: const SizedBox.square(dimension: 14),
              ),
            Text('High sales', style: words),
          ],
        ),
      ),
    );
  }
}
