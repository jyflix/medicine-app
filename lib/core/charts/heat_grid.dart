import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import '../widgets/pressable.dart';
import 'chart_base.dart';

export 'chart_base.dart' show ChartFormat, DayDoses;

/// Shows when things happen, stronger colour for more.
///
/// [HeatGrid.week] lays seven days over the hours, to find the busy times of a shop.
/// [HeatGrid.month] is a calendar of medicine days, where days with every dose taken in
/// a row join into one long capsule.
abstract class HeatGrid extends StatefulWidget {
  const HeatGrid._({super.key, required this.label});

  /// Seven days by hours. Touch or drag to read an hour.
  ///
  /// [values] has one list per day with one number per hour. The first number belongs to
  /// [firstHour], 0 to 23, and the first list to [firstDay], Monday unless you say
  /// otherwise. [empty] is what it says when every number is zero.
  ///
  /// ```dart
  /// HeatGrid.week(label: 'Orders by hour', values: ordersByDayAndHour, firstHour: 8)
  /// ```
  const factory HeatGrid.week({
    Key? key,
    required String label,
    required List<List<num>> values,
    int firstHour,
    int firstDay,
    String Function(num) format,
    String empty,
  }) = _WeekGrid;

  /// A calendar of one month. Picking a day calls [onPick]; without it the calendar is
  /// only for looking at.
  ///
  /// [month] is any day of the month to show. [days] come in any order, and a day left out
  /// had nothing due. Days after [today], the real date unless you give one, stay quiet.
  ///
  /// ```dart
  /// HeatGrid.month(
  ///   label: 'Medicines in June',
  ///   month: DateTime(2026, 6),
  ///   days: history,
  ///   selected: day,
  ///   onPick: (day) => setState(() => this.day = day),
  /// )
  /// ```
  const factory HeatGrid.month({
    Key? key,
    required String label,
    required DateTime month,
    required List<DayDoses> days,
    DateTime? today,
    DateTime? selected,
    ValueChanged<DateTime>? onPick,
  }) = _MonthGrid;

  /// What the grid shows, for screen readers.
  final String label;
}

// ── Week ────────────────────────────────────────────────────────────────────

class _WeekGrid extends HeatGrid {
  const _WeekGrid({
    super.key,
    required super.label,
    required this.values,
    this.firstHour = 0,
    this.firstDay = DateTime.monday,
    this.format = ChartFormat.count,
    this.empty = 'Nothing to show yet',
  }) : super._();

  /// One list per day, one value per hour.
  final List<List<num>> values;

  /// The hour of the first value in each list, 0 to 23.
  final int firstHour;

  /// The weekday of the first list, such as [DateTime.monday].
  final int firstDay;
  final String Function(num) format;
  final String empty;

  @override
  State<_WeekGrid> createState() => _WeekGridState();
}

/// Where the cells of a week sit.
@immutable
final class _WeekLayout {
  const _WeekLayout(this.origin, this.step, this.cell, this.columns, this.rows);

  /// Top left of the first cell's share of the grid.
  final Offset origin;
  final Size step;
  final Size cell;
  final int columns, rows;

  Offset spot(int index) =>
      place(Offset((index % columns).toDouble(), (index ~/ columns).toDouble()));

  /// From columns and rows to pixels, at the middle of the cell.
  Offset place(Offset at) =>
      origin + Offset((at.dx + 0.5) * step.width, (at.dy + 0.5) * step.height);

  int indexAt(Offset spot) {
    final column = ((spot.dx - origin.dx) / step.width).floor().clamp(0, columns - 1);
    final row = ((spot.dy - origin.dy) / step.height).floor().clamp(0, rows - 1);
    return row * columns + column;
  }
}

class _WeekGridState extends State<_WeekGrid> with TickerProviderStateMixin, Scrubs {
  /// Runs once as the cells open, and again each time the numbers change.
  late final _shift = AnimationController(vsync: this, duration: Motion.slow);
  late final _ring = Glider(this);

  /// How strong each cell is, 0 for nothing to 5 for the busiest, row after row.
  List<double> _from = const [];
  late List<double> _to = _levels();
  late _WeekLayout _layout;
  bool _started = false;

  static const _names = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  int get _columns => widget.values.fold(1, (most, row) => math.max(most, row.length));

  num _value(int row, int column) {
    final of = widget.values[row];
    return column < of.length ? ChartPoint.real(of[column]) : 0;
  }

  List<double> _levels() {
    final most = widget.values
        .expand((row) => row)
        .map(ChartPoint.real)
        .fold(0.0, (most, v) => math.max(most, v.toDouble()));
    return [
      for (var row = 0; row < widget.values.length; row++)
        for (var column = 0; column < _columns; column++)
          most == 0 ? 0 : (math.max(0, _value(row, column)) / most * 5).ceilToDouble(),
    ];
  }

  @override
  void initState() {
    super.initState();
    picked.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(_WeekGrid old) {
    super.didUpdateWidget(old);
    final next = _levels();
    if (listEquals(next, _to)) return;
    _from = _current();
    _to = next;
    if (picked.value case final at? when at >= _to.length) pick(null);
    _play();
  }

  void _play() => Motion.reduced(context) ? _shift.value = 1 : _shift.forward(from: 0);

  void _follow() {
    if (picked.value case final at?) {
      _ring.go(
        Offset((at % _columns).toDouble(), (at ~/ _columns).toDouble()),
        jump: shown.value < 0.05 || Motion.reduced(context),
      );
    }
  }

  @override
  void dispose() {
    _shift.dispose();
    _ring.dispose();
    super.dispose();
  }

  /// Opens from the first hour of the first day towards the last of the last.
  List<double> _current() {
    final t = _shift.value;
    if (t >= 1) return _to;
    final columns = _columns, rows = math.max(1, widget.values.length);
    return [
      for (final (i, to) in _to.indexed)
        () {
          final late = (i % columns) / columns * 0.7 + (i ~/ columns) / rows * 0.3;
          final from = i < _from.length ? _from[i] : 0.0;
          return lerpDouble(from, to, Motion.out.transform((t * 1.6 - 0.6 * late).clamp(0, 1)))!;
        }(),
    ];
  }

  String _day(int row) => _names[(widget.firstDay - 1 + row) % 7];

  static String _clock(int hour) => '${(hour + 11) % 12 + 1} ${hour % 24 < 12 ? 'am' : 'pm'}';

  /// "6 to 7 pm", "11 am to 12 pm".
  String _hours(int column) {
    final from = _clock(widget.firstHour + column), to = _clock(widget.firstHour + column + 1);
    return from.substring(from.length - 2) == to.substring(to.length - 2)
        ? '${from.substring(0, from.length - 3)} to $to'
        : '$from to $to';
  }

  /// The busiest hour of a day, or of the whole week.
  int _peak(Iterable<int> cells) => cells.reduce((a, b) => _cellValue(b) > _cellValue(a) ? b : a);

  num _cellValue(int index) => _value(index ~/ _columns, index % _columns);

  String _describeDay(int row) {
    final cells = [for (var c = 0; c < _columns; c++) row * _columns + c];
    final sum = cells.fold<num>(0, (sum, i) => sum + _cellValue(i));
    if (sum <= 0) return '${_day(row)}, nothing';
    final peak = _peak(cells);
    return '${_day(row)}, ${spoken(widget.format(sum))} in all, '
        'most ${_hours(peak % _columns)} with ${spoken(widget.format(_cellValue(peak)))}';
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final scaler = MediaQuery.textScalerOf(context);
    final style = context.text.labelSmall!.copyWith(fontWeight: FontWeight.w500);
    final columns = _columns, rows = widget.values.length;
    final nothing = _to.every((level) => level == 0);
    final line = measureText('0', style, scaler).height;
    final lane = nothing ? 0.0 : Callout.height(context);
    final high = math.max(24.0, line + 4);

    return SizedBox(
      height: lane + rows * high + 8 + line,
      child: LayoutBuilder(
        builder: (context, box) {
          final gutter =
              widestOf([for (var r = 0; r < rows; r++) _day(r).substring(0, 3)], style, scaler) +
              10;
          final step = Size((box.maxWidth - gutter) / columns, high);
          final layout = _layout = _WeekLayout(
            Offset(gutter, lane),
            step,
            Size(math.max(2, math.min(step.width - 3, 40)), 20),
            columns,
            rows,
          );
          final peak = _to.isEmpty ? 0 : _peak([for (var i = 0; i < _to.length; i++) i]);
          final words = nothing
              ? '${widget.label}: ${widget.empty}'
              : '${widget.label}: busiest ${_day(peak ~/ columns)}, ${_hours(peak % columns)}, '
                    '${spoken(widget.format(_cellValue(peak)))}';
          final moves = Listenable.merge([shown, _ring]);

          return Semantics(
            container: true,
            explicitChildNodes: true,
            label: words,
            child: Stack(
              children: [
                ExcludeSemantics(
                  child: Scrubber(
                    chart: this,
                    count: math.max(1, _to.length),
                    start: peak,
                    indexAt: (spot) => nothing ? null : _layout.indexAt(spot),
                    child: Stack(
                      children: [
                        RepaintBoundary(
                          child: CustomPaint(
                            size: box.biggest,
                            painter: _CellsPainter(
                              layout: layout,
                              levels: _current,
                              moves: _shift,
                              pal: pal,
                            ),
                          ),
                        ),
                        RepaintBoundary(
                          child: CustomPaint(
                            size: box.biggest,
                            painter: _RingPainter(
                              at: () => layout.place(_ring.at),
                              shown: shown,
                              moves: moves,
                              cell: layout.cell,
                              lane: lane,
                              pal: pal,
                            ),
                          ),
                        ),
                        _WeekLabels(
                          columns: columns,
                          style: style,
                          picked: picked,
                          days: [
                            for (var r = 0; r < rows; r++)
                              (
                                index: r,
                                text: _day(r).substring(0, 3),
                                at: Offset(0, lane + (r + 0.5) * high - line / 2),
                              ),
                          ],
                          hours: spreadLabels(
                            [for (var c = 0; c < columns; c++) _clock(widget.firstHour + c)],
                            middle: (c) => layout.spot(c).dx,
                            top: lane + rows * high + 8,
                            width: box.maxWidth,
                            style: style,
                            scaler: scaler,
                            air: 12,
                          ),
                        ),
                        if (nothing)
                          Positioned.fill(
                            left: gutter,
                            bottom: box.maxHeight - rows * high,
                            child: ChartMessage(widget.empty),
                          )
                        else
                          PositionedDirectional(
                            end: 0,
                            bottom: box.maxHeight - lane + 10,
                            child: _HeatKey(hide: shown),
                          ),
                        ValueListenableBuilder(
                          valueListenable: picked,
                          builder: (context, _, _) {
                            final i = last;
                            if (i == null || i >= _to.length) return const SizedBox.shrink();
                            return FloatAbove(
                              lane: lane,
                              spot: () =>
                                  layout.place(_ring.at).translate(0, -layout.cell.height / 2),
                              shown: () => shown.value,
                              moves: moves,
                              child: Callout(
                                title: '${_day(i ~/ columns)}, ${_hours(i % columns)}',
                                value: widget.format(_cellValue(i)),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                // Heard day by day. Nobody wants to swipe through every hour.
                if (!nothing)
                  for (var row = 0; row < rows; row++)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: lane + row * high,
                      height: high,
                      child: Semantics(container: true, label: _describeDay(row)),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _WeekLabels extends StatelessWidget {
  const _WeekLabels({
    required this.columns,
    required this.style,
    required this.picked,
    required this.days,
    required this.hours,
  });

  final int columns;
  final TextStyle style;
  final ValueListenable<int?> picked;
  final List<AxisLabel> days, hours;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ValueListenableBuilder(
      valueListenable: picked,
      builder: (context, at, _) {
        final (row, column) = at == null ? (null, null) : (at ~/ columns, at % columns);
        return Stack(
          children: [
            for (final (labels, on) in [(days, row), (hours, column)])
              for (final label in labels)
                AxisWord(
                  label,
                  style: style.copyWith(color: label.index == on ? pal.ink : pal.muted),
                ),
          ],
        );
      },
    );
  }
}

/// "Less" to "More" in the steps the cells use.
class _HeatKey extends StatelessWidget {
  const _HeatKey({required this.hide});

  final Animation<double> hide;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final words = context.text.bodySmall!.copyWith(fontSize: 13);
    return FadeTransition(
      opacity: hide.drive(Animatable.fromCallback((t) => (1 - t * 1.5).clamp(0.0, 1.0))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text('Less', style: words),
          const SizedBox(width: 2),
          for (var i = 0; i < 5; i++)
            DecoratedBox(
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.heat(i / 4)),
              child: const SizedBox(width: 9, height: 16),
            ),
          const SizedBox(width: 2),
          Text('More', style: words),
        ],
      ),
    );
  }
}

/// The cells of the week. An hour with nothing is a dot, and a cell opens out of such a dot.
class _CellsPainter extends CustomPainter {
  _CellsPainter({
    required this.layout,
    required this.levels,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final _WeekLayout layout;
  final List<double> Function() levels;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = layout.cell;
    for (final (i, level) in levels().indexed) {
      // Below one step a cell is still opening from the dot that stands for nothing.
      final open = level.clamp(0.0, 1.0);
      final box = Rect.fromCenter(
        center: layout.spot(i),
        width: lerpDouble(math.min(4, cell.width), cell.width, open)!,
        height: lerpDouble(4, cell.height, open)!,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(box.shortestSide / 2)),
        Paint()..color = Color.lerp(pal.line, pal.heat((level - 1) / 4), open)!,
      );
    }
  }

  // Reads the cells as they are now, so a rebuilt grid always needs a fresh look.
  @override
  bool shouldRepaint(_CellsPainter old) => true;
}

/// The marker round the cell being read, and the line up to its callout.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.at,
    required this.shown,
    required this.cell,
    required this.lane,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final Offset Function() at;
  final Animation<double> shown;
  final Size cell;
  final double lane;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    if (shown.value <= 0.01) return;
    final spot = at(), way = shown.value;
    drawStem(canvas, spot.translate(0, -cell.height / 2 - 2), lane: lane, shown: way, pal: pal);
    final box = Rect.fromCenter(
      center: spot,
      width: cell.width + 6 * way,
      height: cell.height + 6 * way,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(box.shortestSide / 2)),
      Paint()
        ..color = pal.ink.withValues(alpha: way.clamp(0, 1))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => cell != old.cell || pal != old.pal || lane != old.lane;
}

// ── Month ───────────────────────────────────────────────────────────────────

class _MonthGrid extends HeatGrid {
  const _MonthGrid({
    super.key,
    required super.label,
    required this.month,
    required this.days,
    this.today,
    this.selected,
    this.onPick,
  }) : super._();

  /// Any day of the month to show.
  final DateTime month;

  /// In any order. Days left out have nothing due.
  final List<DayDoses> days;

  /// Later days stay quiet. Defaults to today's date.
  final DateTime? today;
  final DateTime? selected;
  final ValueChanged<DateTime>? onPick;

  @override
  State<_MonthGrid> createState() => _MonthGridState();
}

/// How one day is drawn, with both numbers from 0 to 1: `size` is how far its circle has opened,
/// and `done` is 1 when every dose was taken.
typedef _Day = ({double size, double done, Color fill, Color ink});

class _MonthGridState extends State<_MonthGrid> with TickerProviderStateMixin {
  /// Runs once as the days open, and again each time a day changes.
  late final _shift = AnimationController(vsync: this, duration: Motion.slow);
  late final _ring = Glider(this);

  /// How much of the ring round the selected day shows.
  late final _held = AnimationController.unbounded(vsync: this, value: 0);
  List<_Day> _from = const [], _to = const [];

  /// What a number wears before its day has opened.
  late Color _quiet;
  List<_Day>? _now;
  double _nowAt = -1;
  bool _started = false;

  static const _names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// Empty places before the first of the month. Weeks start on Monday.
  int get _lead => DateTime(widget.month.year, widget.month.month).weekday - 1;
  int get _count => DateTime(widget.month.year, widget.month.month + 1, 0).day;
  DateTime _date(int i) => DateTime(widget.month.year, widget.month.month, i + 1);
  Offset _place(int i) => Offset(((_lead + i) % 7).toDouble(), ((_lead + i) ~/ 7).toDouble());

  /// The selected day counted from 0, when it is in this month.
  int? get _selected => switch (widget.selected) {
    final day? when day.year == widget.month.year && day.month == widget.month.month => day.day - 1,
    _ => null,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_selected case final i?) {
      _ring.go(_place(i), jump: true);
      _held.value = 1;
    }
    _play();
  }

  @override
  void didUpdateWidget(_MonthGrid old) {
    super.didUpdateWidget(old);
    final turned = old.month.year != widget.month.year || old.month.month != widget.month.month;
    if (turned || !listEquals(old.days, widget.days)) {
      _from = turned ? const [] : _current();
      _play();
    }
    if (!turned && old.selected == widget.selected) return;
    final still = Motion.reduced(context), at = _selected;
    if (at != null) _ring.go(_place(at), jump: turned || still || _held.value < 0.05);
    final target = at == null ? 0.0 : 1.0;
    still ? _held.value = target : springTo(_held, target, Motion.bouncy);
  }

  void _play() => Motion.reduced(context) ? _shift.value = 1 : _shift.forward(from: 0);

  @override
  void dispose() {
    _shift.dispose();
    _ring.dispose();
    _held.dispose();
    super.dispose();
  }

  List<_Day> _looks(Pal pal, Map<int, DayDoses> doses, DateTime today) => [
    for (var i = 0; i < _count; i++)
      switch (doses[i]) {
        final day? when day.isDone => (size: 1, done: 1, fill: pal.primary, ink: pal.onPrimary),
        final day? when day.taken > 0 && day.total > 0 => (
          size: 1,
          done: 0,
          // Stops at a third of the ramp, so the date on top stays easy to read.
          fill: pal.heat(day.share * 0.35),
          ink: pal.ink,
        ),
        final day? when day.total > 0 && _date(i).isBefore(today) => (
          size: 1,
          done: 0,
          fill: pal.line,
          ink: pal.muted,
        ),
        _ => (size: 0, done: 0, fill: pal.surface, ink: pal.muted),
      },
  ];

  /// The days as they stand this frame, opening one after another.
  List<_Day> _current() {
    final t = _shift.value;
    if (t >= 1) return _to;
    if (_now case final now? when _nowAt == t) return now;
    _nowAt = t;
    return _now = [
      for (final (i, to) in _to.indexed)
        () {
          final first = _from.isEmpty;
          final from = first ? (size: 0.0, done: 0.0, fill: to.fill, ink: _quiet) : _from[i];
          // Only the first time do the days wait for each other.
          final pace = first ? t * 1.6 - 0.6 * i / _to.length : t;
          final local = Motion.out.transform(pace.clamp(0, 1));
          return (
            size: lerpDouble(from.size, to.size, local)!,
            done: lerpDouble(from.done, to.done, local)!,
            fill: Color.lerp(from.fill, to.fill, local)!,
            // Switches as the circle passes under it. A fade would lose the number halfway.
            ink: local < 0.5 ? from.ink : to.ink,
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final scaler = MediaQuery.textScalerOf(context);
    final clock = widget.today ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final doses = {
      for (final day in widget.days)
        if (day.day.year == widget.month.year && day.day.month == widget.month.month)
          day.day.day - 1: day,
    };
    _quiet = pal.muted;
    _to = _looks(pal, doses, today);
    _now = null;
    final perfect = _to.where((day) => day.done == 1).length;
    final number = numberStyle(14.5, weight: FontWeight.w500);
    final widest = widestOf(const ['28'], number.copyWith(fontWeight: FontWeight.w700), scaler);
    final head = context.text.labelSmall!.copyWith(color: pal.muted, fontWeight: FontWeight.w500);
    final column = widestOf(_names, head, scaler);
    final high = math.max(48.0, measureText('0', number, scaler).height + 18);
    final rows = ((_lead + _count) / 7).ceil();

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '${widget.label}: everything taken on $perfect ${perfect == 1 ? 'day' : 'days'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                for (final name in _names)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                      child: EvenLabel(name, width: column, style: head),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: rows * high,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _MonthPainter(
                        days: _current,
                        lead: _lead,
                        rows: rows,
                        today: today.year == widget.month.year && today.month == widget.month.month
                            ? today.day - 1
                            : null,
                        ring: _ring,
                        held: _held,
                        pal: pal,
                        moves: Listenable.merge([_shift, _ring, _held]),
                      ),
                    ),
                  ),
                ),
                Column(
                  children: [
                    for (var row = 0; row < rows; row++)
                      SizedBox(
                        height: high,
                        child: Row(
                          children: [
                            for (var column = 0; column < 7; column++)
                              Expanded(
                                child: switch (row * 7 + column - _lead) {
                                  final i when i >= 0 && i < _count => _DayButton(
                                    words: (doses[i] ?? DayDoses(_date(i), taken: 0, total: 0))
                                        .spokenOn(today),
                                    selected: i == _selected,
                                    onTap: widget.onPick == null
                                        ? null
                                        : () {
                                            Haptics.tick();
                                            widget.onPick!(_date(i));
                                          },
                                    child: _Number(
                                      moves: _shift,
                                      ink: () => _ink(i, pal),
                                      builder: (ink) => EvenLabel(
                                        '${i + 1}',
                                        width: widest,
                                        style: number.copyWith(
                                          color: ink,
                                          fontWeight: _date(i) == today ? FontWeight.w700 : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                  _ => const SizedBox.shrink(),
                                },
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.s),
          ExcludeSemantics(
            child: Wrap(
              spacing: Gap.l,
              runSpacing: Gap.xs,
              children: [
                for (final (color, words) in [
                  (pal.primary, 'All taken'),
                  (pal.heat(0.18), 'Some taken'),
                  (pal.line, 'Missed'),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SeriesSwatch(mark: SeriesMark.bar, color: color),
                      const SizedBox(width: 7),
                      Flexible(child: Text(words, style: context.text.bodySmall)),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _ink(int i, Pal pal) => _MonthPainter.ink(_current(), _lead, i, pal);
}

/// A day's number in the colour of its day. Rebuilds only when that colour changes.
class _Number extends StatefulWidget {
  const _Number({required this.moves, required this.ink, required this.builder});

  final Listenable moves;
  final Color Function() ink;
  final Widget Function(Color ink) builder;

  @override
  State<_Number> createState() => _NumberState();
}

class _NumberState extends State<_Number> {
  late Color _ink = widget.ink();

  @override
  void initState() {
    super.initState();
    widget.moves.addListener(_look);
  }

  @override
  void didUpdateWidget(_Number old) {
    super.didUpdateWidget(old);
    _ink = widget.ink();
    if (old.moves == widget.moves) return;
    old.moves.removeListener(_look);
    widget.moves.addListener(_look);
  }

  @override
  void dispose() {
    widget.moves.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final ink = widget.ink();
    if (ink != _ink) setState(() => _ink = ink);
  }

  @override
  Widget build(BuildContext context) => widget.builder(_ink);
}

class _DayButton extends StatelessWidget {
  const _DayButton({
    required this.words,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String words;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // However large the text, the number stays inside its circle.
    final number = Center(
      child: FractionallySizedBox(
        widthFactor: 0.6,
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 27), child: child),
        ),
      ),
    );
    return onTap == null
        ? Semantics(container: true, label: words, excludeSemantics: true, child: number)
        : Pressable(
            onTap: onTap,
            label: words,
            selected: selected,
            haptic: false,
            depth: 0.86,
            shape: const CircleBorder(),
            child: SizedBox.expand(child: number),
          );
  }
}

/// The circles behind the dates. Days in a row with every dose taken grow together into one long
/// capsule. When that is a whole week, its last three days take on the second colour.
class _MonthPainter extends CustomPainter {
  _MonthPainter({
    required this.days,
    required this.lead,
    required this.rows,
    required this.today,
    required this.ring,
    required this.held,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final List<_Day> Function() days;
  final int lead, rows;

  /// Counted from 0, when today is in this month.
  final int? today;
  final Glider ring;
  final Animation<double> held;
  final Pal pal;

  /// The first column on the accent half of a perfect week.
  static const split = 4;

  /// The colour for words on day [i]. The last days of a perfect week change as the accent
  /// half reaches them.
  static Color ink(List<_Day> days, int lead, int i, Pal pal) {
    final column = (lead + i) % 7 + 0.5;
    return column > lerpDouble(7, split, whole(days, lead, (lead + i) ~/ 7))!
        ? pal.onAccent
        : days[i].ink;
  }

  /// How far week [row] has come in closing into one two-colour capsule, 0 to 1.
  static double whole(List<_Day> days, int lead, int row) {
    final first = row * 7 - lead;
    if (first < 0 || first + 7 > days.length) return 0;
    var least = 1.0;
    for (var i = first; i < first + 7; i++) {
      least = math.min(least, days[i].done);
    }
    return ((least - 0.5) * 2).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final now = days();
    final step = Size(size.width / 7, size.height / rows);
    final full = math.min(math.min(step.width - 3, step.height - 7), 42.0) / 2;
    Offset at(int i) =>
        Offset(((lead + i) % 7 + 0.5) * step.width, ((lead + i) ~/ 7 + 0.5) * step.height);

    /// How far day [i] has grown together with the next one, 0 to 1.
    double neck(int i) => i + 1 >= now.length || (lead + i) % 7 == 6
        ? 0
        : ((math.min(now[i].done, now[i + 1].done) - 0.4) / 0.6).clamp(0.0, 1.0);

    void week(int row, {Color? all}) {
      final end = math.min((row + 1) * 7 - lead, now.length);
      for (var i = math.max(0, row * 7 - lead); i < end; i++) {
        final first = at(i), radius = full * now[i].size;
        final paint = Paint()..color = all ?? now[i].fill;
        // Days that have become one are drawn as one, so no seam shows.
        while (neck(i) >= 1) {
          i++;
        }
        if (radius <= 0.1) continue;
        canvas.drawRRect(
          RRect.fromLTRBR(
            first.dx - radius,
            first.dy - radius,
            at(i).dx + radius,
            first.dy + radius,
            Radius.circular(radius),
          ),
          paint,
        );
        // On the way there a neck grows between them.
        final reach = full * neck(i);
        if (reach == 0) continue;
        canvas.drawRect(
          Rect.fromLTRB(at(i).dx, first.dy - reach, at(i + 1).dx, first.dy + reach),
          Paint()..color = all ?? pal.primary,
        );
      }
    }

    for (var row = 0; row < rows; row++) {
      final closed = whole(now, lead, row);
      if (closed == 0) {
        week(row);
        continue;
      }
      // The accent half comes in from the end. Hard clips, so the two never mix.
      final edge = lerpDouble(size.width, step.width * split, closed)!;
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(0, 0, edge, size.height), doAntiAlias: false);
      week(row);
      canvas
        ..restore()
        ..save()
        ..clipRect(Rect.fromLTRB(edge, 0, size.width, size.height), doAntiAlias: false);
      week(row, all: pal.accent);
      canvas.restore();
    }
    if (today case final i? when i < now.length) {
      canvas.drawCircle(at(i).translate(0, full - 6), 2, Paint()..color = ink(now, lead, i, pal));
    }
    if (held.value > 0.01) {
      final spot = Offset((ring.at.dx + 0.5) * step.width, (ring.at.dy + 0.5) * step.height);
      canvas.drawCircle(
        spot,
        (full + 2) * lerpDouble(0.6, 1, held.value)!,
        Paint()
          ..color = pal.ink.withValues(alpha: held.value.clamp(0, 1))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  // Reads the days as they are now, so a rebuilt month always needs a fresh look.
  @override
  bool shouldRepaint(_MonthPainter old) => true;
}
