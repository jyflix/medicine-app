import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart' show Money;

import '../services/haptics.dart';
import '../theme/app_theme.dart';

// ── Data ────────────────────────────────────────────────────────────────────

/// One step along a bar or line chart: a day, an hour, a month.
@immutable
final class ChartPoint {
  const ChartPoint(this.label, this.value, {this.second = 0, this.name});

  /// Short, for under the axis: "Sat".
  final String label;
  final num value;

  /// Stacked on [value] when a bar chart shows two series.
  final num second;

  /// In full, for the callout and screen readers: "Saturday 14 June".
  final String? name;

  num get total => value + second;
  String get fullName => name ?? label;

  @override
  bool operator ==(Object other) =>
      other is ChartPoint &&
      other.label == label &&
      other.value == value &&
      other.second == second &&
      other.name == name;

  @override
  int get hashCode => Object.hash(label, value, second, name);
}

/// How one day of medicines went. Feeds the week strip and the month calendar.
@immutable
final class DayDoses {
  const DayDoses(this.day, {required this.taken, required this.total, this.skipped = 0});

  final DateTime day;
  final int taken;
  final int skipped;

  /// Doses due that day. Zero means nothing to take.
  final int total;

  double get share => total <= 0 ? 0 : (taken / total).clamp(0, 1).toDouble();
  bool get isDone => total > 0 && taken >= total;

  /// "3 of 4 taken", "Nothing due".
  String get words => total <= 0 ? 'Nothing due' : '$taken of $total taken';

  @override
  bool operator ==(Object other) =>
      other is DayDoses &&
      other.day == day &&
      other.taken == taken &&
      other.skipped == skipped &&
      other.total == total;

  @override
  int get hashCode => Object.hash(day, taken, skipped, total);
}

// ── Words and numbers ───────────────────────────────────────────────────────

/// Ready-made ways to write a chart's numbers: `BarChart(format: ChartFormat.money)`.
/// Axes switch to the short form by themselves.
abstract final class ChartFormat {
  /// 12,400
  static String count(num value) => value == value.roundToDouble()
      ? Money.of(value).format(decimals: false).replaceFirst(Money.symbol, '')
      : value.toStringAsFixed(1);

  /// 12.4K
  static String short(num value) =>
      value.abs() < 1000 ? count(value) : Money.of(value).compact.replaceFirst(Money.symbol, '');

  /// ₹12,400, from minor units such as `order.total.minor`.
  static String money(num minor) => Money(minor.round()).format();

  /// ₹12.4K, from minor units.
  static String moneyShort(num minor) => Money(minor.round()).compact;

  /// 62%, from a share between 0 and 1.
  static String percent(num share) {
    final whole = (share * 100).round();
    return whole == 0 && share > 0 ? '<1%' : '$whole%';
  }

  /// What an axis uses when a chart is given [format].
  static String Function(num) axis(String Function(num) format) => switch (format) {
    _ when format == count => short,
    _ when format == money => moneyShort,
    _ => format,
  };
}

/// Rewrites a figure the way a screen reader should say it: "₹12.4K" becomes
/// "12.4 thousand rupees".
String spoken(String figure) {
  final parts = RegExp(r'^(-?)([^\d-]?)([\d,.]+)(K|L|Cr|M)?$').firstMatch(figure);
  if (parts == null) return figure;
  final unit = switch (parts[2]) {
    '₹' => 'rupees',
    r'$' => 'dollars',
    '€' => 'euros',
    '£' => 'pounds',
    '' => '',
    _ => null,
  };
  if (unit == null) return figure;
  final size = switch (parts[4]) {
    'K' => 'thousand',
    'L' => 'lakh',
    'Cr' => 'crore',
    'M' => 'million',
    _ => '',
  };
  return [parts[1] == '-' ? 'minus' : '', parts[3]!, size, unit].where((p) => p != '').join(' ');
}

// ── Colour ──────────────────────────────────────────────────────────────────

/// Chart colours, all mixed from the role's own two, so a chart belongs to its screen.
/// The steps were checked for contrast and colour blindness in every role and theme.
extension ChartColors on Pal {
  /// The empty part of something that fills up.
  Color get track => Color.lerp(surface, primary, isDark ? 0.24 : 0.2)!;

  /// Marks stepping back while another one speaks.
  Color get quiet => Color.lerp(primary, surface, isDark ? 0.58 : 0.5)!;
  Color get quietAccent => Color.lerp(accent, surface, isDark ? 0.62 : 0.55)!;

  /// Marks for the period before, always drawn in another shape too.
  Color get past => Color.lerp(muted, surface, 0.3)!;

  /// Colours for parts of a whole, in this order. The last is for "Other".
  List<Color> get parts => [
    primary,
    accent,
    Color.lerp(primary, surface, isDark ? 0.34 : 0.55)!,
    Color.lerp(primary, isDark ? surface : ink, isDark ? 0.7 : 0.6)!,
    Color.lerp(accent, onAccent, 0.6)!,
    Color.lerp(muted, surface, isDark ? 0.15 : 0.3)!,
  ];

  /// One hue from faint to full as [share] goes from 0 to 1.
  Color heat(double share) => Color.lerp(
    track,
    isDark ? primary : Color.lerp(primary, onSoft, 0.22),
    share.clamp(0, 1).toDouble(),
  )!;
}

// ── Scales ──────────────────────────────────────────────────────────────────

/// A value axis that starts at zero and steps in round numbers: 0, 5,000, 10,000.
@immutable
final class AxisScale {
  const AxisScale(this.low, this.high, this.step);

  /// The tightest round scale that covers [values] and zero in at most [lines] steps.
  /// Whole values never get half steps between them.
  factory AxisScale.fit(Iterable<num> values, {int lines = 4}) {
    var low = 0.0, high = 0.0, whole = true;
    for (final v in values.where((v) => v.isFinite)) {
      low = math.min(low, v.toDouble());
      high = math.max(high, v.toDouble());
      whole = whole && v == v.truncateToDouble();
    }
    if (low == high) return flat;
    final rough = math.pow(10, (math.log((high - low) / lines) / math.ln10).floor()).toDouble();
    AxisScale? best;
    var cost = double.infinity;
    for (final step in [
      for (final ten in [rough, rough * 10, rough * 100])
        for (final m in const [1, 2, 2.5, 3, 4, 5]) ten * m,
    ]) {
      if (whole && step != step.roundToDouble()) continue;
      // The nudge keeps 0.3 / 0.1 from counting as four steps.
      final from = (low / step + 1e-9).floor(), to = (high / step - 1e-9).ceil();
      final count = to - from;
      if (count > lines) continue;
      // A single step leaves nothing to read between, so it has to earn its place.
      final span = count * step * (count == 1 && high - low > 1 ? 1.3 : 1);
      if (span < cost - 1e-9) {
        cost = span;
        best = AxisScale(from * step, to * step, step);
      }
    }
    return best ?? AxisScale(low, high, high - low);
  }

  /// For data that is all zero: only the baseline means anything.
  static const flat = AxisScale(0, 1, 0);

  final double low, high, step;

  /// Where [value] sits, 0 at the bottom to 1 at the top.
  double at(num value) => (value - low) / (high - low);

  List<double> get ticks => step == 0
      ? const [0]
      : [for (var i = 0; i <= ((high - low) / step).round(); i++) low + step * i];

  @override
  bool operator ==(Object other) =>
      other is AxisScale && other.low == low && other.high == high && other.step == step;

  @override
  int get hashCode => Object.hash(low, high, step);
}

/// A smooth curve through evenly spaced values that never swings above or below them, so
/// it cannot suggest a peak that did not happen. Positions count in steps.
@immutable
final class SmoothCurve {
  SmoothCurve(this.values) : _slopes = _fit(values);

  final List<double> values;
  final List<double> _slopes;

  // Fritsch and Carlson's limits, in Steffen's form: flat at every turning point.
  static List<double> _fit(List<double> v) {
    if (v.length < 2) return const [0];
    if (v.length == 2) return [v[1] - v[0], v[1] - v[0]];
    final last = v.length - 1;
    final inner = [
      for (var i = 1; i < last; i++)
        () {
          final before = v[i] - v[i - 1], after = v[i + 1] - v[i];
          return (before.sign + after.sign) *
              math.min(math.min(before.abs(), after.abs()), (before + after).abs() / 4);
        }(),
    ];
    return [
      (3 * (v[1] - v[0]) - inner.first) / 2,
      ...inner,
      (3 * (v[last] - v[last - 1]) - inner.last) / 2,
    ];
  }

  double at(double position) {
    if (values.isEmpty) return 0;
    final p = position.clamp(0.0, values.length - 1.0);
    final i = math.min(p.floor(), math.max(0, values.length - 2));
    if (values.length == 1) return values.first;
    final t = p - i, u = 1 - t;
    return values[i] * (1 + 2 * t) * u * u +
        _slopes[i] * t * u * u +
        values[i + 1] * t * t * (3 - 2 * t) -
        _slopes[i + 1] * t * t * u;
  }

  /// The curve on screen. [place] turns a position and a value into a spot.
  Path path(Offset Function(double position, double value) place) {
    final path = Path();
    if (values.isEmpty) return path;
    final start = place(0, values.first);
    path.moveTo(start.dx, start.dy);
    for (var i = 0; i < values.length - 1; i++) {
      final a = place(i + 1 / 3, values[i] + _slopes[i] / 3);
      final b = place(i + 2 / 3, values[i + 1] - _slopes[i + 1] / 3);
      final end = place(i + 1, values[i + 1]);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy);
    }
    return path;
  }
}

// ── Axes ────────────────────────────────────────────────────────────────────

typedef AxisLabel = ({int index, String text, Offset at});

/// How big a line of text will be when drawn.
Size measureText(String text, TextStyle style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final size = painter.size;
  painter.dispose();
  return size;
}

/// Where everything on a chart with axes sits. It measures the labels first and leaves
/// some out when they would touch, so large text never collides.
@immutable
final class ChartAxis {
  const ChartAxis._({
    required this.size,
    required this.plot,
    required this.scale,
    required this.count,
    required this.slotted,
    required this.values,
    required this.names,
  });

  /// [lane] is the height the callout needs above the highest value. Bars are [slotted]
  /// into equal columns; lines run from one side to the other.
  factory ChartAxis.fit({
    required Size size,
    required List<String> names,
    required Iterable<num> values,
    required String Function(num) format,
    required TextStyle style,
    required TextScaler scaler,
    required double lane,
    required bool slotted,
  }) {
    final line = measureText('0', style, scaler).height;
    final foot = math.max(line, size.height - line - 8);
    final room = math.max(36.0, line * 2.3);
    final scale = AxisScale.fit(values, lines: (foot / room).floor().clamp(1, 4));
    final top = values.where((v) => v.isFinite).fold<num>(0, math.max);
    // A scale that ends well above the data already leaves the callout some room.
    final free = 1 - scale.at(top);
    final head = free > 0.9
        ? line / 2
        : math.min(foot * 0.6, math.max(line / 2, (lane - foot * free) / (1 - free)));

    final ticks = [for (final t in scale.ticks) format(t)];
    final gutter =
        ticks.map((t) => measureText(t, style, scaler).width).fold(0.0, math.max) + Gap.m;
    final plot = Rect.fromLTRB(math.min(gutter, size.width * 0.4), head, size.width, foot);
    final bare = ChartAxis._(
      size: size,
      plot: plot,
      scale: scale,
      count: names.length,
      slotted: slotted,
      values: const [],
      names: const [],
    );

    final spots = [
      for (final (i, name) in names.indexed)
        if (name.isNotEmpty)
          () {
            final wide = measureText(name, style, scaler).width;
            final x = (bare.xAt(i) - wide / 2).clamp(0.0, math.max(0.0, size.width - wide));
            return (index: i, text: name, from: x.toDouble(), to: x + wide);
          }(),
    ];
    bool clear(int every) {
      var end = double.negativeInfinity;
      for (var i = 0; i < spots.length; i += every) {
        if (spots[i].from < end + 8) return false;
        end = spots[i].to;
      }
      return true;
    }

    var every = 1;
    while (every < spots.length && !clear(every)) {
      every++;
    }
    return ChartAxis._(
      size: size,
      plot: plot,
      scale: scale,
      count: names.length,
      slotted: slotted,
      values: [
        for (final (i, t) in scale.ticks.indexed)
          (index: i, text: ticks[i], at: Offset(0, bare.yAt(t) - line / 2)),
      ],
      names: [
        for (var i = 0; i < spots.length; i += every)
          (index: spots[i].index, text: spots[i].text, at: Offset(spots[i].from, foot + 8)),
      ],
    );
  }

  final Size size;
  final Rect plot;
  final AxisScale scale;
  final int count;
  final bool slotted;
  final List<AxisLabel> values;
  final List<AxisLabel> names;

  /// Keeps the ends of a line, and the dots on them, inside the plot.
  static const _inset = 9.0;

  double get slot => plot.width / math.max(1, count);

  double xAt(num position) => slotted || count < 2
      ? plot.left + slot * (position + 0.5)
      : plot.left + _inset + (plot.width - _inset * 2) * position / (count - 1);

  double yAt(num value) => plot.bottom - scale.at(value) * plot.height;

  /// The point nearest to a finger.
  int indexAt(Offset spot) {
    final step = count < 2 ? 1.0 : xAt(1) - xAt(0);
    return ((spot.dx - xAt(0)) / step).round().clamp(0, math.max(0, count - 1));
  }

  @override
  bool operator ==(Object other) =>
      other is ChartAxis &&
      other.size == size &&
      other.plot == plot &&
      other.scale == scale &&
      other.count == count &&
      listEquals(other.values, values) &&
      listEquals(other.names, names);

  @override
  int get hashCode =>
      Object.hash(size, plot, scale, count, Object.hashAll(values), Object.hashAll(names));
}

/// The gridlines and labels behind a chart. Fades to the new ones when the scale changes.
class AxisSheet extends StatelessWidget {
  const AxisSheet({super.key, required this.axis, required this.style, required this.picked});

  final ChartAxis axis;
  final TextStyle style;

  /// Its label turns dark while the point is being read.
  final ValueListenable<int?> picked;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    Widget word(AxisLabel label, Color color) => Positioned(
      left: label.at.dx,
      top: label.at.dy,
      child: Text(
        label.text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: style.copyWith(color: color),
      ),
    );
    return AnimatedSwitcher(
      duration: Motion.base,
      // One set leaves before the next comes, so two sets of labels never overlap.
      switchOutCurve: const Interval(0.6, 1),
      switchInCurve: const Interval(0.4, 1),
      child: RepaintBoundary(
        // Only new words fade. A chart that merely changes size keeps its labels.
        key: ValueKey([...axis.values, ...axis.names].map((l) => l.text).join(' ')),
        child: CustomPaint(
          size: axis.size,
          painter: _GridPainter(
            axis: axis,
            line: pal.line,
            base: Color.lerp(pal.line, pal.muted, 0.35)!,
          ),
          child: Stack(
            children: [
              for (final label in axis.values) word(label, pal.muted),
              ValueListenableBuilder(
                valueListenable: picked,
                builder: (context, at, _) => Stack(
                  children: [
                    for (final label in axis.names)
                      word(label, label.index == at ? pal.ink : pal.muted),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({required this.axis, required this.line, required this.base});

  final ChartAxis axis;
  final Color line, base;

  @override
  void paint(Canvas canvas, Size size) {
    for (final tick in axis.scale.ticks) {
      final y = axis.yAt(tick);
      canvas.drawLine(
        Offset(axis.plot.left, y),
        Offset(axis.plot.right, y),
        Paint()
          ..color = tick.abs() < 1e-9 ? base : line
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => axis != old.axis || line != old.line || base != old.base;
}

// ── Touch ───────────────────────────────────────────────────────────────────

/// Sends [value] to [target] on a spring, keeping the speed it already has.
void springTo(AnimationController value, double target, SpringDescription spring) => value
    .animateWith(SpringSimulation(spring, value.value, target, value.velocity, snapToEnd: true))
    .ignore();

/// Which point of a chart is being read, and how that look comes, travels and goes.
/// Mix into the state of a chart and hand the state to a [Scrubber].
mixin Scrubs<T extends StatefulWidget> on State<T>, TickerProviderStateMixin<T> {
  /// Null while nobody is reading.
  final picked = ValueNotifier<int?>(null);

  /// How much of the picked look shows, 0 to 1.
  late final AnimationController shown;

  /// Where the callout is, counted in points. It travels, so rarely a whole number.
  late final AnimationController at;

  /// The point last read. The callout still names it while it fades.
  int? last;

  @override
  void initState() {
    super.initState();
    shown = AnimationController.unbounded(vsync: this, value: 0);
    at = AnimationController.unbounded(vsync: this, value: 0);
  }

  @override
  void dispose() {
    picked.dispose();
    shown.dispose();
    at.dispose();
    super.dispose();
  }

  void pick(int? index) {
    final before = picked.value;
    if (index == before) return;
    if (index != null) last = index;
    picked.value = index;
    final still = Motion.reduced(context);
    if (index != null) {
      before == null || still
          ? at.value = index.toDouble()
          : springTo(at, index.toDouble(), Motion.snappy);
    }
    if ((index == null) == (before == null)) return;
    final target = index == null ? 0.0 : 1.0;
    still
        ? shown.animateTo(target, duration: Motion.quick).ignore()
        : springTo(shown, target, index == null ? Motion.snappy : Motion.bouncy);
  }

  /// How strongly the picked look applies to point [index] right now.
  double near(int index) => (1 - (at.value - index).abs()).clamp(0.0, 1.0);
}

/// Lets a person read a chart point by point. A tap picks one, a second tap lets go,
/// a sideways drag or a short hold runs along them with a tick for each. Arrow keys and
/// the screen reader's adjust gesture do the same.
class Scrubber extends StatefulWidget {
  const Scrubber({
    super.key,
    required this.chart,
    required this.count,
    required this.label,
    required this.describe,
    required this.indexAt,
    required this.child,
    int? start,
  }) : start = start ?? count - 1;

  final Scrubs chart;
  final int count;

  /// The whole chart in a sentence.
  final String label;

  /// One point in words: "Saturday, 12,400 rupees".
  final String Function(int index) describe;
  final int Function(Offset spot) indexAt;

  /// Where a screen reader or keyboard begins.
  final int start;
  final Widget child;

  @override
  State<Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<Scrubber> {
  bool _focused = false;

  Scrubs get _chart => widget.chart;

  void _tap(TapUpDetails d) {
    final index = widget.indexAt(d.localPosition);
    Haptics.tick();
    _chart.pick(index == _chart.picked.value ? null : index);
  }

  void _follow(Offset finger) {
    final index = widget.indexAt(finger);
    if (index == _chart.picked.value) return;
    Haptics.tick();
    _chart.pick(index);
  }

  void _step(int by) {
    final from = _chart.picked.value;
    final next = from == null ? widget.start : (from + by).clamp(0, widget.count - 1);
    if (next == from) return;
    Haptics.tick();
    _chart.pick(next);
  }

  void _adjust(int by) =>
      _chart.pick(((_chart.picked.value ?? widget.start) + by).clamp(0, widget.count - 1));

  @override
  Widget build(BuildContext context) => TapRegion(
    onTapOutside: (_) => _chart.pick(null),
    child: ValueListenableBuilder(
      valueListenable: _chart.picked,
      builder: (context, picked, child) {
        final at = math.min(picked ?? widget.start, widget.count - 1);
        final more = at < widget.count - 1, less = at > 0;
        return Semantics(
          container: true,
          excludeSemantics: true,
          label: widget.label,
          value: widget.describe(at),
          increasedValue: more ? widget.describe(at + 1) : null,
          decreasedValue: less ? widget.describe(at - 1) : null,
          onIncrease: more ? () => _adjust(1) : null,
          onDecrease: less ? () => _adjust(-1) : null,
          child: child,
        );
      },
      child: FocusableActionDetector(
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
          SingleActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
          SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        },
        actions: {
          _StepIntent: CallbackAction<_StepIntent>(
            onInvoke: (step) {
              _step(step.by);
              return null;
            },
          ),
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              _chart.pick(null);
              return null;
            },
          ),
        },
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: {
            TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (tap) => tap.onTapUp = _tap,
            ),
            HorizontalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
                  HorizontalDragGestureRecognizer.new,
                  (drag) => drag
                    ..onStart = ((d) => _follow(d.localPosition))
                    ..onUpdate = ((d) => _follow(d.localPosition)),
                ),
            // Once held, the finger may wander in any direction without scrolling the page.
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                  () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 220)),
                  (press) => press
                    ..onLongPressStart = ((d) => _follow(d.localPosition))
                    ..onLongPressMoveUpdate = ((d) => _follow(d.localPosition)),
                ),
          },
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: Corner.small,
              border: _focused ? Border.all(color: context.pal.primaryText, width: 2.5) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}

class _StepIntent extends Intent {
  const _StepIntent(this.by);

  final int by;
}

// ── Callout ─────────────────────────────────────────────────────────────────

/// One line of a callout or a legend: a mark in the series' own shape and colour.
typedef SeriesKey = ({String name, Color color, SeriesMark mark});

enum SeriesMark { bar, line, dots }

/// The dark capsule that names a point and says its value.
class Callout extends StatelessWidget {
  const Callout({super.key, required this.title, required this.value, this.rows = const []});

  final String title;
  final String value;

  /// What the value is made of, when there are two series.
  final List<({SeriesKey key, String value})> rows;

  /// How much height a chart should keep free for it.
  static double height(BuildContext context, {int rows = 0}) {
    final scaler = MediaQuery.textScalerOf(context);
    return 14 + scaler.scale(16) * 1.2 + rows * (scaler.scale(13.5) * 1.2 + 3) + _gap;
  }

  /// Air between the callout and the point it names.
  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final soft = Color.lerp(pal.bg, pal.ink, 0.24)!;
    final small = context.text.bodySmall!.copyWith(fontSize: 13.5, height: 1.2, color: soft);
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.ink, borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(title, style: small),
                Text(
                  value,
                  style: numberStyle(16, weight: FontWeight.w600, color: pal.bg),
                ),
              ],
            ),
            for (final (:key, :value) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SeriesSwatch(mark: key.mark, color: key.color),
                    const SizedBox(width: 6),
                    Flexible(child: Text(key.name, style: small)),
                    const SizedBox(width: 8),
                    Text(
                      value,
                      style: numberStyle(13, weight: FontWeight.w600, color: pal.bg),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Holds something above a moving spot, always inside the chart. It only repaints as it
/// moves; nothing is built or laid out again.
class FloatAbove extends StatelessWidget {
  const FloatAbove({
    super.key,
    required this.spot,
    required this.shown,
    required this.moves,
    required this.child,
    this.rises = false,
    this.left = 0,
  });

  final Offset Function() spot;

  /// 0 hidden, 1 there. May spring a little past 1.
  final double Function() shown;

  /// Everything [spot] and [shown] depend on.
  final Listenable moves;
  final Widget child;

  /// Floats up from the spot to the top of the chart and stays there, where it hides
  /// neither the data nor itself under a finger.
  final bool rises;

  /// Stays right of this when there is room, clear of the labels on the value axis.
  final double left;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _FloatDelegate(
          spot: spot,
          shown: shown,
          rises: rises,
          left: left,
          still: Motion.reduced(context),
          moves: moves,
        ),
        children: [child],
      ),
    ),
  );
}

class _FloatDelegate extends FlowDelegate {
  _FloatDelegate({
    required this.spot,
    required this.shown,
    required this.rises,
    required this.left,
    required this.still,
    required Listenable moves,
  }) : super(repaint: moves);

  final Offset Function() spot;
  final double Function() shown;
  final bool rises;
  final double left;
  final bool still;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    final t = shown();
    if (t <= 0.01) return;
    final box = context.getChildSize(0)!, room = context.size, to = spot();
    double inside(double at, double most) => at.clamp(0.0, math.max(0.0, most)).toDouble();
    final most = room.width - box.width;
    final x = math.max(inside(to.dx - box.width / 2, most), inside(left, most));
    final above = inside(to.dy - Callout._gap - box.height, room.height - box.height);
    final way = still ? 1.0 : math.min(t, 1.0);
    // Grows out of the spot it names, wherever its own edges had to go.
    final scale = lerpDouble(0.5, 1, way)!;
    final from = Offset(inside(to.dx - x, box.width), box.height);
    context.paintChild(
      0,
      opacity: (t * 1.6 - 0.2).clamp(0.0, 1.0),
      transform: Matrix4.translationValues(
        x + from.dx * (1 - scale),
        (rises ? above * (1 - way) : above) + from.dy * (1 - scale),
        0,
      )..scaleByDouble(scale, scale, 1, 1),
    );
  }

  // The callbacks read live state, so a rebuilt chart always needs a fresh look.
  @override
  bool shouldRepaint(_FloatDelegate old) => true;
}

/// The thin line that ties a callout at the top of the chart to the [spot] it names.
/// [lane] is the callout's height, so the line ends where the callout begins.
void drawStem(
  Canvas canvas,
  Offset spot, {
  required double lane,
  required double shown,
  required Pal pal,
}) {
  final way = shown.clamp(0.0, 1.0);
  // Reaches a little behind the callout, so its rounded ends never leave a gap.
  final edge = lerpDouble(spot.dy - Callout._gap, lane - Callout._gap - 6, way)!;
  final tip = lerpDouble(spot.dy, math.min(edge, spot.dy), math.min(1, way * 4))!;
  canvas.drawLine(
    spot,
    Offset(spot.dx, tip),
    Paint()
      ..color = pal.ink
      ..strokeWidth = 1.5,
  );
}

/// Names the series of a chart, each with a mark in its own shape. Sits in the room kept
/// for the callout and makes way for it, since the callout names them too.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.items, required this.hide});

  final List<SeriesKey> items;

  /// 1 hides it.
  final Animation<double> hide;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: hide.drive(Animatable.fromCallback((t) => (1 - t * 1.5).clamp(0.0, 1.0))),
    child: Wrap(
      spacing: Gap.l,
      children: [
        for (final item in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SeriesSwatch(mark: item.mark, color: item.color),
              const SizedBox(width: 7),
              Flexible(child: Text(item.name, style: context.text.bodySmall)),
            ],
          ),
      ],
    ),
  );
}

class SeriesSwatch extends StatelessWidget {
  const SeriesSwatch({super.key, required this.mark, required this.color});

  final SeriesMark mark;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(16, 9), painter: _SwatchPainter(mark, color));
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.mark, this.color);

  final SeriesMark mark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final mid = size.height / 2;
    switch (mark) {
      case SeriesMark.bar:
        canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(mid)), paint);
      case SeriesMark.line:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(0, mid - 1.75, size.width, mid + 1.75),
            const Radius.circular(1.75),
          ),
          paint,
        );
      case SeriesMark.dots:
        for (final x in [2.0, size.width / 2, size.width - 2]) {
          canvas.drawCircle(Offset(x, mid), 1.75, paint);
        }
    }
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => mark != old.mark || color != old.color;
}

/// What a chart says when there is nothing to draw yet, over a faint outline of itself.
class ChartMessage extends StatelessWidget {
  const ChartMessage(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Center(
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.surface),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(words, textAlign: TextAlign.center, style: context.text.bodySmall),
      ),
    ),
  );
}
