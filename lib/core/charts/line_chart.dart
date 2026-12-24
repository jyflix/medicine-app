import 'dart:math' as math;
import 'dart:ui' show PointMode, lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'chart_base.dart';

export 'chart_base.dart' show ChartFormat, ChartPoint;

/// Shows how something moves over time: orders per day, minutes per delivery.
///
/// The curve is smooth but never swings past a real value. Give it [before] to lay the
/// previous period underneath as a dotted line, for "better or worse than last week?".
///
/// ```dart
/// LineChart(
///   label: 'Orders this week',
///   points: [for (final d in week) ChartPoint(d.short, d.orders, name: d.full)],
///   before: [for (final d in lastWeek) d.orders],
///   series: ('This week', 'Last week'),
/// )
/// ```
class LineChart extends StatefulWidget {
  const LineChart({
    super.key,
    required this.label,
    required this.points,
    this.before,
    this.series,
    this.format = ChartFormat.count,
    this.axisFormat,
    this.height = 200,
    this.empty = 'Nothing to show yet',
  }) : assert(before == null || series != null, 'Name both lines with series.');

  /// What the chart shows, for screen readers: "Orders this week".
  final String label;
  final List<ChartPoint> points;

  /// The same steps one period earlier. May be shorter than [points], and null while it
  /// is still loading.
  final List<num>? before;

  /// Names for the two lines: `('This week', 'Last week')`. Needed with [before].
  final (String, String)? series;

  /// Writes values in the callout. See [ChartFormat] for ready-made ones.
  final String Function(num) format;

  /// Writes values on the axis. Leave out to use the short form of [format].
  final String Function(num)? axisFormat;

  /// Height with standard text. Larger text adds what its labels need.
  final double height;

  /// Shown when there are no points, or all of them are zero.
  final String empty;

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> with TickerProviderStateMixin, Scrubs {
  /// Runs once as the line rises, and again each time the numbers change.
  late final _shift = AnimationController(vsync: this, duration: Motion.slow);
  late ChartAxis _axis;
  _Line? _from, _to, _now;
  double _nowAt = -1;
  bool _started = false;

  List<ChartPoint> get _points => widget.points;
  List<num> get _before => _earlierOf(widget);

  static List<num> _earlierOf(LineChart chart) => [
    ...?chart.before?.take(chart.points.length).map(ChartPoint.real),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(LineChart old) {
    super.didUpdateWidget(old);
    if (picked.value case final at? when at >= _points.length) pick(null);
    if (listEquals(old.points, _points) && listEquals(_earlierOf(old), _before)) return;
    _from = _to == null ? null : _current();
    _play();
  }

  void _play() => Motion.reduced(context) ? _shift.value = 1 : _shift.forward(from: 0);

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  _Line _current() {
    if (_now == null || _nowAt != _shift.value) {
      _nowAt = _shift.value;
      _now = _Line.between(_from, _to!, _shift.value);
    }
    return _now!;
  }

  void _lay(ChartAxis axis) {
    final last = math.max(0, _points.length - 1);
    _axis = axis;
    _now = null;
    _to = _Line(
      plot: axis.plot,
      left: axis.xAt(0),
      right: axis.xAt(last),
      low: axis.scale.low,
      high: axis.scale.high,
      now: SmoothCurve([for (final p in _points) p.value.toDouble()]),
      before: SmoothCurve([for (final v in _before) v.toDouble()]),
      steps: last,
    );
  }

  String? _earlier(int i) => i < _before.length ? widget.format(_before[i]) : null;

  String _describe(int i) => [
    _points[i].fullName,
    spoken(widget.format(_points[i].value)),
    if (_earlier(i) case final value?) '${widget.series!.$2} ${spoken(value)}',
  ].join(', ');

  String _summary() {
    var best = 0;
    for (final (i, p) in _points.indexed) {
      if (p.value > _points[best].value) best = i;
    }
    return _points.length == 1
        ? widget.label
        : '${widget.label}: highest ${_points[best].fullName}, '
              '${spoken(widget.format(_points[best].value))}';
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final scaler = MediaQuery.textScalerOf(context);
    final style = context.text.labelSmall!.copyWith(fontWeight: FontWeight.w500);
    final nothing = _points.every((p) => p.value == 0) && _before.every((v) => v == 0);
    final names = widget.before == null ? null : widget.series;
    final double lane = nothing ? 0 : Callout.height(context, rows: names == null ? 0 : 1) + 6;
    final moves = Listenable.merge([_shift, shown, at]);
    final marks = names == null
        ? const <SeriesKey>[]
        : <SeriesKey>[
            (name: names.$1, color: pal.primary, mark: SeriesMark.line),
            (name: names.$2, color: pal.past, mark: SeriesMark.dots),
          ];

    final chart = SizedBox(
      height: chartHeight(context, widget.height, rows: names == null ? 0 : 1),
      child: LayoutBuilder(
        builder: (context, box) {
          final axis = ChartAxis.fit(
            size: box.biggest,
            names: [for (final p in _points) p.label],
            values: [for (final p in _points) p.value, ..._before],
            format: widget.axisFormat ?? ChartFormat.axis(widget.format),
            style: style,
            scaler: scaler,
            lane: lane,
            legend: ChartLegend.height(context, marks, box.maxWidth),
            slotted: false,
          );
          _lay(axis);
          return Stack(
            children: [
              AxisSheet(axis: axis, style: style, picked: picked),
              RepaintBoundary(
                child: CustomPaint(
                  size: box.biggest,
                  painter: _LinePainter(
                    line: _current,
                    lane: lane,
                    ghost: _points.isEmpty,
                    shown: shown,
                    at: at,
                    pal: pal,
                    moves: moves,
                  ),
                ),
              ),
              if (marks.isNotEmpty) ChartLegend(items: marks, hide: shown),
              if (nothing) ChartMessage(widget.empty),
              ValueListenableBuilder(
                valueListenable: picked,
                builder: (context, _, _) {
                  final i = last;
                  if (i == null || i >= _points.length) return const SizedBox.shrink();
                  return FloatAbove(
                    lane: lane,
                    left: axis.plot.left,
                    spot: () => _current().spot(at.value),
                    shown: () => shown.value,
                    moves: moves,
                    child: Callout(
                      title: _points[i].fullName,
                      value: widget.format(_points[i].value),
                      rows: [if (_earlier(i) case final value?) (key: marks.last, value: value)],
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    if (_points.isEmpty) {
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: '${widget.label}: ${widget.empty}',
        child: chart,
      );
    }
    return Scrubber(
      chart: this,
      count: _points.length,
      label: nothing ? '${widget.label}: ${widget.empty}' : _summary(),
      describe: _describe,
      indexAt: (spot) => nothing ? null : _axis.indexAt(spot),
      child: chart,
    );
  }
}

/// Both lines at one moment, with their paths kept until the numbers change.
final class _Line {
  _Line({
    required this.plot,
    required this.left,
    required this.right,
    required this.low,
    required this.high,
    required this.now,
    required this.before,
    required this.steps,
    int? cuts,
  }) : cuts = cuts ?? steps;

  /// Part of the way from one line to the next, rippling from left to right. When the
  /// number of points changes both are read at the same places, so week melts into month.
  factory _Line.between(_Line? from, _Line to, double t) {
    if (t >= 1) return to;
    final ease = Motion.out.transform(t.clamp(0, 1));
    final same = from == null || from.cuts == to.steps;
    final cuts = same || to.steps == 0 ? to.steps : to.steps * (48 / to.steps).ceil();
    SmoothCurve blend(SmoothCurve? a, SmoothCurve b) {
      if (b.values.isEmpty) return b;
      // How much of the way across the second line reaches, when it is the shorter one.
      final reach = to.steps == 0 ? 1.0 : (b.values.length - 1) / to.steps;
      final count = (cuts * reach).round();
      return SmoothCurve([
        for (var i = 0; i <= count; i++)
          () {
            final along = cuts == 0 ? 0.0 : i / cuts;
            final old = a == null ? 0.0 : a.at(along * from!.cuts);
            final local = Motion.out.transform((t * 1.45 - 0.45 * along).clamp(0, 1));
            return lerpDouble(old, b.at(along * to.steps), local)!;
          }(),
      ]);
    }

    return _Line(
      plot: Rect.lerp(from?.plot, to.plot, from == null ? 1 : ease)!,
      left: lerpDouble(from?.left ?? to.left, to.left, ease)!,
      right: lerpDouble(from?.right ?? to.right, to.right, ease)!,
      low: lerpDouble(from?.low ?? to.low, to.low, ease)!,
      high: lerpDouble(from?.high ?? to.high, to.high, ease)!,
      now: blend(from?.now, to.now),
      before: blend(from?.before, to.before),
      steps: to.steps,
      cuts: cuts,
    );
  }

  final Rect plot;
  final double left, right, low, high;
  final SmoothCurve now;

  /// Empty when there is nothing to compare with.
  final SmoothCurve before;

  /// Steps from the first point to the last.
  final int steps;

  /// Steps the curves are cut into. More than [steps] while one line melts into another.
  final int cuts;

  double y(double value) => plot.bottom - (value - low) / (high - low) * plot.height;

  Offset _place(double cut, double value) =>
      Offset(cuts == 0 ? left : lerpDouble(left, right, cut / cuts)!, y(value));

  /// Where the line is above point [position], which may lie between two points.
  Offset spot(double position) => _on(now, position)!;
  Offset? spotBefore(double position) => _on(before, position);

  Offset? _on(SmoothCurve curve, double position) {
    final cut = steps == 0 ? 0.0 : position.clamp(0.0, steps) * cuts / steps;
    return cut > curve.values.length - 0.5 ? null : _place(cut, curve.at(cut));
  }

  late final Path path = now.path(_place);

  late final Path area = Path.from(path)
    ..lineTo(right, y(0))
    ..lineTo(left, y(0))
    ..close();

  /// Evenly spaced along the line, however steep it is.
  late final List<Offset> dots = [
    for (final metric in before.path(_place).computeMetrics())
      for (var d = 0.0; d <= metric.length; d += 7) metric.getTangentForOffset(d)!.position,
  ];
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.line,
    required this.lane,
    required this.ghost,
    required this.shown,
    required this.at,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final _Line Function() line;
  final double lane;

  /// No points at all: a faint curve hints at what will be here.
  final bool ghost;
  final Animation<double> shown;
  final Animation<double> at;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final it = line();
    if (ghost) _ghost(canvas, it.plot);
    if (it.now.values.isEmpty) return;
    final touched = shown.value.clamp(0.0, 1.0);
    canvas
      ..drawPath(it.area, Paint()..color = pal.primary.withValues(alpha: pal.isDark ? 0.16 : 0.1))
      ..drawPoints(
        PointMode.points,
        it.dots,
        Paint()
          ..color = pal.past
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      )
      ..drawPath(
        it.path,
        Paint()
          ..color = pal.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = it.steps > 20 ? 2.5 : 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    // At rest a dot marks the latest value. While reading it is the one being read.
    _dot(canvas, it.spot(it.steps.toDouble()), 1 - touched);
    if (shown.value <= 0.01) return;
    final spot = it.spot(at.value);
    drawStem(canvas, spot, lane: lane, shown: touched, pal: pal);
    canvas.drawLine(
      spot,
      Offset(spot.dx, it.plot.bottom),
      Paint()
        ..color = pal.ink.withValues(alpha: 0.3 * touched)
        ..strokeWidth = 1.5,
    );
    if (it.spotBefore(at.value) case final old?) {
      canvas
        ..drawCircle(old, 6.5 * touched, Paint()..color = pal.surface)
        ..drawCircle(old, 4 * touched, Paint()..color = pal.past);
    }
    _dot(canvas, spot, shown.value * 1.3);
  }

  void _ghost(Canvas canvas, Rect plot) {
    final curve = SmoothCurve(const [0.3, 0.5, 0.42, 0.7, 0.58, 0.84]);
    canvas.drawPath(
      curve.path((i, v) => Offset(plot.left + plot.width * i / 5, plot.bottom - plot.height * v)),
      Paint()
        ..color = pal.sunken
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Both role colours, with a ring of card around them so the line does not run through.
  void _dot(Canvas canvas, Offset spot, double scale) {
    if (scale <= 0.01) return;
    canvas
      ..drawCircle(spot, 8 * scale, Paint()..color = pal.surface)
      ..drawCircle(spot, 5.5 * scale, Paint()..color = pal.primary)
      ..drawCircle(spot, 2.75 * scale, Paint()..color = pal.accent);
  }

  // Asks for the line as it is now, so a rebuilt chart always needs a fresh look.
  @override
  bool shouldRepaint(_LinePainter old) => true;
}
