import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'chart_base.dart';

export 'chart_base.dart' show ChartFormat, ChartPoint;

/// Compares amounts side by side: sales per day, orders per month.
///
/// Every bar is a capsule. The one that matters, or the one under a finger, opens into
/// both of the role's colours. When the chart changes to a longer time, such as from a week to a
/// month, each bar splits into several, and they join again on the way back.
///
/// ```dart
/// BarChart(
///   label: 'Sales for the last 7 days',
///   points: [for (final d in days) ChartPoint(d.short, d.app.minor, second: d.counter.minor)],
///   series: ('App', 'Counter'),
///   format: ChartFormat.money,
/// )
/// ```
class BarChart extends StatefulWidget {
  const BarChart({
    super.key,
    required this.label,
    required this.points,
    this.format = ChartFormat.count,
    this.axisFormat,
    this.highlight,
    this.series,
    this.height = 200,
    this.empty = 'Nothing to show yet',
  });

  /// What the chart shows, for screen readers: "Sales for the last 7 days".
  final String label;
  final List<ChartPoint> points;

  /// Writes values in the callout. See [ChartFormat] for ready-made ones.
  final String Function(num) format;

  /// Writes values on the axis. Leave out to use the short form of [format].
  final String Function(num)? axisFormat;

  /// The bar to point out while nobody is touching the chart, usually today. An index
  /// outside [points], such as the -1 of a failed search, points out nothing.
  final int? highlight;

  /// Names for the two halves, `('App', 'Counter')`. Needed when points have a second value.
  final (String, String)? series;

  /// Height with standard text. Larger text adds what its labels need.
  final double height;

  /// Shown when there are no points, or all of them are zero.
  final String empty;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> with TickerProviderStateMixin, Scrubs {
  /// Runs once as the bars rise, and again each time the numbers change.
  late final _shift = AnimationController(vsync: this, duration: Motion.slow);
  late ChartAxis _axis;
  _Bars? _from, _to, _now;
  double _nowAt = -1;
  bool _started = false;

  List<ChartPoint> get _points => widget.points;
  int? get _home => switch (widget.highlight) {
    final i? when i >= 0 && i < _points.length => i,
    _ => null,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(BarChart old) {
    super.didUpdateWidget(old);
    if (picked.value case final at? when at >= _points.length) pick(null);
    if (listEquals(old.points, _points) && old.highlight == widget.highlight) return;
    _from = _to == null ? null : _current();
    _play();
  }

  void _play() => Motion.reduced(context) ? _shift.value = 1 : _shift.forward(from: 0);

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  /// The bars as they stand this frame. The painter and both callouts ask for it.
  _Bars _current() {
    if (_now == null || _nowAt != _shift.value) {
      _nowAt = _shift.value;
      _now = _Bars.between(_from, _to!, _shift.value);
    }
    return _now!;
  }

  void _lay(ChartAxis axis) {
    _axis = axis;
    _to = _Bars.on(axis, _points, _home, paired: widget.series != null);
    _now = null;
  }

  /// The value over the highlighted bar, unless a taller neighbour is in the way.
  String? _tag(int home, TextStyle style, TextScaler scaler) {
    final words = (widget.axisFormat ?? ChartFormat.axis(widget.format))(_points[home].total);
    final box = measureText(words, style, scaler), to = _to!;
    double top(_Bar bar) => to.y(math.max(0, bar.value) + math.max(0, bar.second));
    final mine = to.bars[home];
    final blocked = to.bars.any(
      (bar) =>
          bar != mine &&
          (bar.x - mine.x).abs() < (box.width + bar.width) / 2 + 2 &&
          top(bar) < top(mine) - 2,
    );
    return blocked ? null : words;
  }

  Offset _top(double position) {
    final now = _current(), to = _to!;
    final bars = now.bars.length == to.bars.length ? now.bars : to.bars;
    if (bars.isEmpty) return Offset.zero;
    final p = position.clamp(0.0, bars.length - 1.0);
    final a = bars[p.floor()], b = bars[p.ceil()], t = p - p.floor();
    double y(_Bar bar) => now.y(math.max(0, bar.value) + math.max(0, bar.second));
    return Offset(lerpDouble(a.x, b.x, t)!, lerpDouble(y(a), y(b), t)!);
  }

  String _describe(int i) => [
    _points[i].fullName,
    spoken(widget.format(_points[i].total)),
    if (widget.series case (final first, final second)) ...[
      '$first ${spoken(widget.format(_points[i].value))}',
      '$second ${spoken(widget.format(_points[i].second))}',
    ],
  ].join(', ');

  String _summary() {
    var best = 0;
    for (final (i, p) in _points.indexed) {
      if (p.total > _points[best].total) best = i;
    }
    return _points.length == 1
        ? widget.label
        : '${widget.label}: highest ${_points[best].fullName}, '
              '${spoken(widget.format(_points[best].total))}';
  }

  @override
  Widget build(BuildContext context) {
    assert(
      widget.series != null || _points.every((p) => p.second == 0),
      'Name both halves of the bars with series.',
    );
    final pal = context.pal;
    final scaler = MediaQuery.textScalerOf(context);
    final style = context.text.labelSmall!.copyWith(fontWeight: FontWeight.w500);
    final tag = numberStyle(13.5, weight: FontWeight.w600, color: pal.ink);
    final nothing = _points.every((p) => p.value == 0 && p.second == 0);
    final names = widget.series;
    final double lane = nothing ? 0 : Callout.height(context, rows: names == null ? 0 : 2);
    final moves = Listenable.merge([_shift, shown, at]);
    final marks = names == null
        ? const <SeriesKey>[]
        : <SeriesKey>[
            (name: names.$1, color: pal.primary, mark: SeriesMark.bar),
            (name: names.$2, color: pal.accent, mark: SeriesMark.bar),
          ];

    final chart = SizedBox(
      height: chartHeight(context, widget.height, rows: names == null ? 0 : 2),
      child: LayoutBuilder(
        builder: (context, box) {
          final axis = ChartAxis.fit(
            size: box.biggest,
            names: [for (final p in _points) p.label],
            values: [
              for (final p in _points) ...[
                math.max(0, p.value) + math.max(0, p.second),
                math.min(0, p.value) + math.min(0, p.second),
              ],
            ],
            format: widget.axisFormat ?? ChartFormat.axis(widget.format),
            style: style,
            scaler: scaler,
            lane: lane,
            legend: ChartLegend.height(context, marks, box.maxWidth),
            slotted: true,
          );
          _lay(axis);
          return Stack(
            children: [
              AxisSheet(axis: axis, style: style, picked: picked),
              RepaintBoundary(
                child: CustomPaint(
                  size: box.biggest,
                  painter: _BarsPainter(
                    bars: _current,
                    spot: () => _top(at.value),
                    lane: lane,
                    ghost: _points.isEmpty,
                    shown: shown,
                    near: near,
                    pal: pal,
                    moves: moves,
                  ),
                ),
              ),
              if (marks.isNotEmpty) ChartLegend(items: marks, hide: shown),
              if (nothing) ChartMessage(widget.empty),
              if (_home case final home? when !nothing)
                if (_tag(home, tag, scaler) case final words?)
                  FloatAbove(
                    spot: () => _top(home.toDouble()).translate(0, 4),
                    shown: () => (_shift.value * 2 - 1) * (1 - shown.value * 1.6),
                    moves: moves,
                    // A little card behind it, so no gridline runs through the number.
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.small),
                      child: Text(words, style: tag),
                    ),
                  ),
              ValueListenableBuilder(
                valueListenable: picked,
                builder: (context, _, _) {
                  final i = last;
                  if (i == null || i >= _points.length) return const SizedBox.shrink();
                  final p = _points[i];
                  return FloatAbove(
                    lane: lane,
                    left: axis.plot.left,
                    spot: () => _top(at.value),
                    shown: () => shown.value,
                    moves: moves,
                    child: Callout(
                      title: p.fullName,
                      value: widget.format(p.total),
                      rows: [
                        for (final (j, key) in marks.indexed)
                          (key: key, value: widget.format(j == 0 ? p.value : p.second)),
                      ],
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
      start: _home,
      label: nothing ? '${widget.label}: ${widget.empty}' : _summary(),
      describe: _describe,
      indexAt: (spot) => nothing ? null : _axis.indexAt(spot),
      child: chart,
    );
  }
}

/// One bar, in pixels across and in values up. At rest `focus` is 1 for the highlighted bar, and
/// `quiet` is 1 for the others beside it. A `strand` is one of several that split from a bar or
/// join into it.
typedef _Bar = ({
  double x,
  double width,
  double value,
  double second,
  double focus,
  double quiet,
  bool strand,
});

/// A set of bars and the scale they stand on.
@immutable
final class _Bars {
  const _Bars(this.plot, this.low, this.high, this.bars, {required this.paired});

  factory _Bars.on(
    ChartAxis axis,
    List<ChartPoint> points,
    int? highlight, {
    required bool paired,
  }) {
    final width = math.max(1.5, math.min(26, axis.slot * 0.6)).toDouble();
    return _Bars(axis.plot, axis.scale.low, axis.scale.high, [
      for (final (i, p) in points.indexed)
        (
          x: axis.xAt(i),
          width: width,
          value: p.value.toDouble(),
          second: p.second.toDouble(),
          focus: i == highlight ? 1.0 : 0.0,
          quiet: highlight == null || i == highlight ? 0.0 : 1.0,
          strand: false,
        ),
    ], paired: paired);
  }

  /// Part of the way from one set to the next, each bar a little after its neighbour.
  /// Several bars can come out of one, or join into one: the middle of them is the bar
  /// itself and the others hide behind it.
  factory _Bars.between(_Bars? from, _Bars to, double t) {
    if (t >= 1) return to;
    final old = from == null || from.bars.isEmpty ? _flat(to.bars) : from.bars;
    final next = to.bars.isEmpty ? _flat(old) : to.bars;
    final many = math.max(old.length, next.length), groups = math.min(old.length, next.length);
    final ease = Motion.out.transform(t.clamp(0, 1));
    // Strands on their way into a bar hurry, so none sticks out once it has formed.
    final hurry = next.length < old.length ? 1.9 : 1.4;
    return _Bars(
      Rect.lerp(from?.plot, to.plot, from == null ? 1 : ease)!,
      lerpDouble(from?.low ?? to.low, to.low, ease)!,
      lerpDouble(from?.high ?? to.high, to.high, ease)!,
      [
        for (var i = 0; i < many; i++)
          () {
            final a = _share(old, i, many);
            final b = _share(next, i, many);
            final pace = a.strand || b.strand ? hurry : 1.4;
            final late = 0.4 * (i * groups ~/ many) / groups;
            return _mix(a, b, Motion.out.transform((t * pace - late).clamp(0, 1)));
          }(),
      ],
      paired: to.paired || (from?.paired ?? false),
    );
  }

  final Rect plot;
  final double low, high;
  final List<_Bar> bars;

  /// Two series, rather than one with a highlighted bar.
  final bool paired;

  double y(double value) => plot.bottom - (value - low) / (high - low) * plot.height;

  static List<_Bar> _flat(List<_Bar> bars) => [
    for (final b in bars)
      (x: b.x, width: b.width, value: 0, second: 0, focus: b.focus, quiet: b.quiet, strand: false),
  ];

  static _Bar _share(List<_Bar> bars, int i, int many) {
    if (bars.length == many) return bars[i];
    final owner = i * bars.length ~/ many;
    final b = bars[owner];
    final middle = ((owner + 0.5) * many / bars.length).floor();
    return i == middle
        ? b
        : (
            x: b.x,
            // Nothing at all, or it would show through the gap between two halves.
            width: 0,
            // A little shorter, to stay behind the rounded end.
            value: b.value * 0.95,
            second: b.second * 0.95,
            focus: 0,
            quiet: b.quiet,
            strand: true,
          );
  }

  static _Bar _mix(_Bar a, _Bar b, double t) => (
    x: lerpDouble(a.x, b.x, t)!,
    width: lerpDouble(a.width, b.width, t)!,
    value: lerpDouble(a.value, b.value, t)!,
    second: lerpDouble(a.second, b.second, t)!,
    focus: lerpDouble(a.focus, b.focus, t)!,
    quiet: lerpDouble(a.quiet, b.quiet, t)!,
    strand: a.strand || b.strand,
  );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.bars,
    required this.spot,
    required this.lane,
    required this.ghost,
    required this.shown,
    required this.near,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final _Bars Function() bars;

  /// The top of the bar being read.
  final Offset Function() spot;
  final double lane;

  /// No points at all: faint bars hint at what will be here.
  final bool ghost;
  final Animation<double> shown;
  final double Function(int index) near;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final set = bars();
    if (ghost) _ghosts(canvas, set.plot);
    final touched = shown.value.clamp(0.0, 1.0);
    if (touched > 0.01) drawStem(canvas, spot(), lane: lane, shown: touched, pal: pal);
    // Strands go behind the bar they belong to.
    for (final strands in const [true, false]) {
      for (final (i, bar) in set.bars.indexed) {
        if (bar.strand == strands) _bar(canvas, set, bar, touched, near(i));
      }
    }
  }

  void _ghosts(Canvas canvas, Rect plot) {
    const heights = [0.42, 0.58, 0.36, 0.7, 0.52, 0.84, 0.62];
    final slot = plot.width / heights.length, wide = math.min(26.0, slot * 0.6);
    for (final (i, height) in heights.indexed) {
      final x = plot.left + slot * (i + 0.5);
      canvas.drawRRect(
        RRect.fromLTRBR(
          x - wide / 2,
          plot.bottom - plot.height * height,
          x + wide / 2,
          plot.bottom,
          Radius.circular(wide / 2),
        ),
        Paint()..color = pal.sunken,
      );
    }
  }

  void _bar(Canvas canvas, _Bars set, _Bar bar, double touched, double here) {
    final base = set.y(0);
    final focus = lerpDouble(bar.focus, here, touched)!;
    final quiet = lerpDouble(bar.quiet, 1 - here, touched)!;
    final a = Color.lerp(pal.primary, pal.quiet, quiet)!;
    final b = Color.lerp(pal.accent, set.paired ? pal.quietAccent : pal.accent, quiet)!;
    final up = math.max(0.0, bar.value) + math.max(0.0, bar.second);
    final down = math.min(0.0, bar.value) + math.min(0.0, bar.second);
    if (up == 0 && down == 0) {
      // A day with nothing still leaves a mark, so it does not look like missing data.
      final flat = Rect.fromLTRB(bar.x - bar.width / 2, base - 4, bar.x + bar.width / 2, base);
      canvas.drawRRect(
        RRect.fromRectAndRadius(flat, const Radius.circular(2)),
        Paint()..color = pal.line,
      );
      return;
    }
    for (final (reach, first) in [
      (up, math.max(0.0, bar.value)),
      (down, math.min(0.0, bar.value)),
    ]) {
      if (reach == 0) continue;
      _capsule(
        canvas,
        bar,
        from: base,
        to: set.y(reach),
        share: set.paired ? first / reach : 1 - focus * 0.5,
        gap: set.paired ? 2 + 2 * focus : 2.5 * focus,
        a: a,
        b: b,
      );
    }
  }

  /// A capsule standing on [from]. The far end past [share] takes the second colour.
  void _capsule(
    Canvas canvas,
    _Bar bar, {
    required double from,
    required double to,
    required double share,
    required double gap,
    required Color a,
    required Color b,
  }) {
    final box = Rect.fromLTRB(
      bar.x - bar.width / 2,
      math.min(from, to),
      bar.x + bar.width / 2,
      math.max(from, to),
    );
    if (box.height < 0.2) return;
    final shape = RRect.fromRectAndRadius(box, Radius.circular(box.shortestSide / 2));
    if (share > 0.999 || share < 0.001 || box.height < gap * 2 + 2) {
      canvas.drawRRect(shape, Paint()..color = share < 0.5 ? b : a);
      return;
    }
    final joint = lerpDouble(from, to, share)!;
    final half = (to - from).sign * gap / 2;
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(
        Rect.fromPoints(Offset(box.left, from), Offset(box.right, joint - half)),
        Paint()..color = a,
      )
      ..drawRect(
        Rect.fromPoints(Offset(box.left, joint + half), Offset(box.right, to)),
        Paint()..color = b,
      )
      ..restore();
  }

  // Asks for the bars as they are now, so a rebuilt chart always needs a fresh look.
  @override
  bool shouldRepaint(_BarsPainter old) => true;
}
