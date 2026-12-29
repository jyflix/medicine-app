// What the charts share: the data they take, how numbers are written and read aloud, colours,
// scales and axes, reading a chart point by point, and the callout that names the point. All
// charts of the app are painted here and in the files beside this one, without a chart package.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../services/haptics.dart';
import '../theme/app_theme.dart';

// ── Data ────────────────────────────────────────────────────────────────────

/// One step along a bar or line chart: a day, an hour, a month.
@immutable
final class ChartPoint {
  const ChartPoint(this.label, this._value, {this._second = 0, this.name});

  /// Short, for under the axis: "Sat".
  final String label;
  final num _value, _second;

  /// An average over nothing comes in as NaN and counts as zero.
  num get value => real(_value);

  /// Stacked on [value] when a bar chart shows two series.
  num get second => real(_second);

  /// [value] as something a chart can draw: whatever is not a finite number counts as zero.
  static num real(num value) => value.isFinite ? value : 0;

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

  /// "3 of 4 taken, 1 skipped", "Nothing due".
  String get words => total <= 0
      ? 'Nothing due'
      : '$taken of $total taken${skipped > 0 ? ', $skipped skipped' : ''}';

  /// The day and how it went, for screen readers: "Friday 26 June, 4 due".
  String spokenOn(DateTime today) {
    final ahead = DateTime(day.year, day.month, day.day).isAfter(today);
    final what = ahead && total > 0 ? '$total due' : words;
    return '${_date.format(day)}, ${what.toLowerCase()}';
  }

  static final _date = DateFormat('EEEE d MMMM');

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
  /// 12,400 or 4.5 or 0.25.
  static String count(num value) {
    final size = ChartPoint.real(value).abs();
    // One decimal is plenty above one. Below it 0.25 must not turn into 0.3.
    final digits = size >= 1 || size < 0.001
        ? size.toStringAsFixed(1)
        : size.toStringAsPrecision(2);
    final whole = Money.of(double.parse(digits).truncate())
        .format(decimals: false)
        .replaceFirst(Money.symbol, '');
    final part = digits.contains('.')
        ? digits.split('.').last.replaceFirst(RegExp(r'0+$'), '')
        : '';
    final text = part.isEmpty ? whole : '$whole.$part';
    return value < 0 && text != '0' ? '-$text' : text;
  }

  /// 12.4K
  static String short(num value) => ChartPoint.real(value).abs() < 1000
      ? count(value)
      : Money.of(value).compact.replaceFirst(Money.symbol, '');

  /// ₹12,400, from minor units such as `order.total.minor`.
  static String money(num minor) => Money(ChartPoint.real(minor).round()).format();

  /// ₹154, from minor units and without small change, for amounts that stand in a list.
  static String moneyWhole(num minor) =>
      Money((ChartPoint.real(minor) / 100).round() * 100).format();

  /// ₹12.4K, from minor units.
  static String moneyShort(num minor) => Money(ChartPoint.real(minor).round()).compact;

  /// 62%, from a share between 0 and 1.
  static String percent(num share) {
    final whole = (ChartPoint.real(share) * 100).round();
    return whole == 0 && share > 0 ? '<1%' : '$whole%';
  }

  /// What an axis uses when a chart is given [format].
  static String Function(num) axis(String Function(num) format) => switch (format) {
    _ when format == count => short,
    _ when format == money || format == moneyWhole => moneyShort,
    _ => format,
  };
}

/// Rewrites a figure the way a screen reader should say it: "₹12.4K" becomes
/// "12.4 thousand rupees" and "<1%" becomes "less than 1 percent".
String spoken(String figure) {
  final parts = _figure.firstMatch(figure);
  final unit = _units[parts?[3]];
  if (parts == null || unit == null) return figure;
  return [
    if (parts[1] == '<') 'less than',
    if (parts[2] == '-') 'minus',
    parts[4]!,
    ?_sizes[parts[5]],
    if (unit != '') unit,
    if (parts[6] == '+') 'or more',
  ].join(' ');
}

final _figure = RegExp(r'^(<?)(-?)([^\d<-]?)([\d,.]+)(K|L|Cr|M|%)?(\+?)$');
const _units = {'': '', '₹': 'rupees', r'$': 'dollars', '€': 'euros', '£': 'pounds'};
const _sizes = {'K': 'thousand', 'L': 'lakh', 'Cr': 'crore', 'M': 'million', '%': 'percent'};

// ── Colour ──────────────────────────────────────────────────────────────────

/// Chart colours, all mixed from the role's own two, so a chart belongs to its screen. A test
/// checks that words on them can be read, for every role in light and in dark.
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
    Color.lerp(primary, isDark ? surface : ink, 0.6)!,
    Color.lerp(accent, onAccent, 0.6)!,
    Color.lerp(muted, surface, isDark ? 0.15 : 0.3)!,
  ];

  /// One hue from faint to full as [share] goes from 0 to 1.
  Color heat(double share) => Color.lerp(
    track,
    isDark ? primary : Color.lerp(primary, onSoft, 0.22),
    share.clamp(0, 1).toDouble(),
  )!;

  /// Words on [back]: in [ink] or in the colour of cards, whichever can be read better there.
  Color inkOn(Color back) {
    double apart(Color words) {
      final a = words.computeLuminance() + 0.05, b = back.computeLuminance() + 0.05;
      return a > b ? a / b : b / a;
    }

    return apart(ink) >= apart(surface) ? ink : surface;
  }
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
    // Zero needs a line of its own when there is something on both sides of it.
    if (low < 0 && high > 0) lines = math.max(2, lines);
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
      if (span < cost * (1 - 1e-9)) {
        cost = span;
        best = AxisScale(from * step, to * step, step);
      }
    }
    return best ?? AxisScale(low, high, high - low);
  }

  /// For data that is all zero: only the baseline means anything.
  static const flat = AxisScale(0, 1, 0);

  /// The values at the bottom and at the top, and what lies between two lines. With a [step] of 0
  /// there is only the baseline.
  final double low, high, step;

  /// Where [value] sits, 0 at the bottom to 1 at the top.
  double at(num value) => (value - low) / (high - low);

  /// The values that get a line, from the bottom up.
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

/// A word on an axis: which point or gridline it names, and where its top left corner goes.
typedef AxisLabel = ({int index, String text, Offset at});

/// How big text will be when drawn, on one line unless [width] makes it wrap.
Size measureText(
  String text,
  TextStyle style,
  TextScaler scaler, {
  double width = double.infinity,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout(maxWidth: width);
  final size = painter.size;
  painter.dispose();
  return size;
}

/// What the widest of [words] needs on one line.
double widestOf(Iterable<String> words, TextStyle style, TextScaler scaler) =>
    words.fold(0, (most, word) => math.max(most, measureText(word, style, scaler).width));

/// Puts labels along a line, each centred on its own spot but never past the ends. When
/// two would come closer than [air] it leaves some out in even steps, so large text never
/// collides.
List<AxisLabel> spreadLabels(
  List<String> names, {
  required double Function(int index) middle,
  required double top,
  required double width,
  required TextStyle style,
  required TextScaler scaler,
  double air = 8,
}) {
  final spots = [
    for (final (i, name) in names.indexed)
      if (name.isNotEmpty)
        () {
          final wide = measureText(name, style, scaler).width;
          final left = (middle(i) - wide / 2).clamp(0.0, math.max(0.0, width - wide)).toDouble();
          return (index: i, text: name, left: left, right: left + wide);
        }(),
  ];
  bool clear(int every) {
    for (var i = every; i < spots.length; i += every) {
      if (spots[i].left < spots[i - every].right + air) return false;
    }
    return true;
  }

  var every = 1;
  while (every < spots.length && !clear(every)) {
    every++;
  }
  return [
    for (var i = 0; i < spots.length; i += every)
      (index: spots[i].index, text: spots[i].text, at: Offset(spots[i].left, top)),
  ];
}

/// An [AxisLabel] in its place. Goes into a [Stack].
class AxisWord extends StatelessWidget {
  const AxisWord(this.label, {super.key, required this.style});

  final AxisLabel label;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Positioned(
    left: label.at.dx,
    top: label.at.dy,
    child: Text(
      label.text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: style,
    ),
  );
}

/// One of several short labels in equal columns, such as the days of a week. When space
/// runs out they all shrink by the same amount, because all of them ask for [width], which
/// is what the widest needs.
class EvenLabel extends StatelessWidget {
  const EvenLabel(this.text, {super.key, required this.width, required this.style});

  final String text;
  final double width;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: SizedBox(
      width: width,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        textAlign: TextAlign.center,
        style: style,
      ),
    ),
  );
}

/// The height a chart needs so that larger text takes nothing from its plot. [parts] as in
/// [Callout.height].
double chartHeight(BuildContext context, double height, {required bool parts}) {
  final scaler = MediaQuery.textScalerOf(context);
  return height +
      (scaler.scale(14) - 14) * 2.4 +
      Callout._tall(scaler, parts) -
      Callout._tall(TextScaler.noScaling, parts);
}

/// Where everything on a chart with axes sits. It measures the labels first, so large text
/// gets the room it needs.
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

  /// [lane] is the height the callout needs above the highest value, [legend] what has to
  /// stay free above the plot. Bars are [slotted] into equal columns; lines run from one
  /// side to the other.
  factory ChartAxis.fit({
    required Size size,
    required List<String> names,
    required Iterable<num> values,
    required String Function(num) format,
    required TextStyle style,
    required TextScaler scaler,
    required double lane,
    required double legend,
    required bool slotted,
  }) {
    final line = measureText('0', style, scaler).height;
    final foot = math.max(line, size.height - line - 8);
    final room = math.max(36.0, line * 2.3);
    final scale = AxisScale.fit(values, lines: (foot / room).floor().clamp(1, 4));
    final top = values.where((v) => v.isFinite).fold<num>(0, math.max);
    // A scale that ends well above the data already leaves the callout some room.
    final free = 1 - scale.at(top);
    final least = legend + line / 2;
    final head = free > 0.9
        ? least
        : math.min(foot * 0.6, math.max(least, (lane - foot * free) / (1 - free)));

    final ticks = [for (final t in scale.ticks) format(t)];
    final gutter = widestOf(ticks, style, scaler) + Gap.m;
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
      names: spreadLabels(
        names,
        middle: bare.xAt,
        top: foot + 8,
        width: size.width,
        style: style,
        scaler: scaler,
      ),
    );
  }

  final Size size;

  /// The part for the bars or the line, without the labels around it.
  final Rect plot;
  final AxisScale scale;

  /// How many points there are.
  final int count;

  /// Whether each point has a column of its own, as bars do.
  final bool slotted;

  /// The labels at the side.
  final List<AxisLabel> values;

  /// The labels below, as many as there is room for.
  final List<AxisLabel> names;

  /// Keeps the ends of a line, and the dots on them, inside the plot.
  static const _inset = 9.0;

  /// How wide the column of one point is.
  double get slot => plot.width / math.max(1, count);

  /// Where a point is across the chart. [position] counts in points and may lie between two.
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
    return AnimatedSwitcher(
      duration: Motion.base,
      // One set leaves before the next comes, so two sets of labels never overlap.
      switchOutCurve: const Interval(0.6, 1),
      switchInCurve: const Interval(0.4, 1),
      child: RepaintBoundary(
        // Only new words fade. A chart that only changes size keeps its labels.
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
              for (final label in axis.values)
                AxisWord(label, style: style.copyWith(color: pal.muted)),
              ValueListenableBuilder(
                valueListenable: picked,
                builder: (context, at, _) => Stack(
                  children: [
                    for (final label in axis.names)
                      AxisWord(
                        label,
                        style: style.copyWith(color: label.index == at ? pal.ink : pal.muted),
                      ),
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

/// Something that glides over a grid on a spring, such as the ring round a picked cell.
/// Counts in columns and rows, so it stays right when the grid changes size.
final class Glider extends ChangeNotifier {
  Glider(TickerProvider vsync)
    : _x = AnimationController.unbounded(vsync: vsync, value: 0),
      _y = AnimationController.unbounded(vsync: vsync, value: 0) {
    _x.addListener(notifyListeners);
    _y.addListener(notifyListeners);
  }

  final AnimationController _x, _y;

  Offset get at => Offset(_x.value, _y.value);

  /// Moves to [to]: at once with [jump], otherwise on a spring.
  void go(Offset to, {bool jump = false}) {
    if (jump) {
      _x.value = to.dx;
      _y.value = to.dy;
    } else {
      springTo(_x, to.dx, Motion.snappy);
      springTo(_y, to.dy, Motion.snappy);
    }
  }

  @override
  void dispose() {
    _x.dispose();
    _y.dispose();
    super.dispose();
  }
}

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

  /// Reads the point at [index]. Null lets go of it.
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
    required this.indexAt,
    required this.child,
    this.label,
    this.describe,
    int? start,
  }) : assert((label == null) == (describe == null), 'Words need both label and describe.'),
       start = start ?? count - 1;

  /// Also the [TapRegion.groupId], so a legend can count as part of the chart.
  final Scrubs chart;
  final int count;

  /// The whole chart in a sentence. Leave out when the chart puts itself into words.
  final String? label;

  /// One point in words: "Saturday, 12,400 rupees".
  final String Function(int index)? describe;

  /// The point under a finger. Null where there is none, which lets go.
  final int? Function(Offset spot) indexAt;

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
    final index = widget.indexAt(d.localPosition), before = _chart.picked.value;
    final next = index == before ? null : index;
    if (next == before) return;
    Haptics.tick();
    _chart.pick(next);
  }

  void _follow(Offset finger) {
    final index = widget.indexAt(finger);
    if (index == null || index == _chart.picked.value) return;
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
    groupId: _chart,
    onTapOutside: (_) => _chart.pick(null),
    child: ValueListenableBuilder(
      valueListenable: _chart.picked,
      builder: (context, picked, child) {
        final describe = widget.describe;
        if (describe == null) return child!;
        final at = math.min(picked ?? widget.start, widget.count - 1);
        final more = at < widget.count - 1, less = at > 0;
        return Semantics(
          container: true,
          excludeSemantics: true,
          label: widget.label,
          value: describe(at),
          increasedValue: more ? describe(at + 1) : null,
          decreasedValue: less ? describe(at - 1) : null,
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

// ── Shapes ──────────────────────────────────────────────────────────────────

/// A capsule bent round a circle, for the pieces of a ring. [radius] runs through its
/// middle. A piece too short for full round ends gets smaller corners, never more length.
Path bentCapsule(
  Offset center, {
  required double radius,
  required double thick,
  required double start,
  required double sweep,
}) {
  final outer = radius + thick / 2, inner = radius - thick / 2;
  final outside = Rect.fromCircle(center: center, radius: outer);
  final inside = Rect.fromCircle(center: center, radius: inner);
  if (sweep >= math.pi * 2 - 1e-3) {
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(outside)
      ..addOval(inside);
  }
  final half = math.sin(math.min(sweep, math.pi) / 2);
  final corner = half > 0.999 ? thick / 2 : math.min(thick / 2, inner * half / (1 - half));
  final round = Radius.circular(corner);
  // How far round the circle each corner reaches.
  final a = math.asin(corner / (outer - corner)), b = math.asin(corner / (inner + corner));
  final top = (outer - corner) * math.cos(a), low = (inner + corner) * math.cos(b);
  final end = start + sweep;
  Offset at(double r, double angle) => center + Offset.fromDirection(angle, r);
  final first = at(top, start), last = at(low, end);
  return Path()
    ..moveTo(first.dx, first.dy)
    ..arcToPoint(at(outer, start + a), radius: round)
    ..arcTo(outside, start + a, sweep - a * 2, false)
    ..arcToPoint(at(top, end), radius: round)
    ..lineTo(last.dx, last.dy)
    ..arcToPoint(at(inner, end - b), radius: round)
    ..arcTo(inside, end - b, b * 2 - sweep, false)
    ..arcToPoint(at(low, start), radius: round)
    ..close();
}

// ── Callout ─────────────────────────────────────────────────────────────────

/// One line of a callout or a legend: a mark in the series' own shape and colour.
typedef SeriesKey = ({String name, Color color, SeriesMark mark});

/// The shape a series has in its chart. The mark beside its name has the same one, so a line and
/// the dots underneath can be told apart without their colours.
enum SeriesMark {
  /// A small capsule, for bars, parts of a ring and days.
  bar,

  /// The line of a line chart.
  line,

  /// The period before, which lies under the line.
  dots,
}

/// The dark capsule that names a point and says its value. Shrinks rather than wraps, so
/// it always fits the lane a chart keeps free for it.
class Callout extends StatelessWidget {
  const Callout({super.key, required this.title, required this.value, this.parts = const []});

  final String title;
  final String value;

  /// What the value is made of, when there are two series. They stand side by side.
  final List<({SeriesKey key, String value})> parts;

  /// How much height a chart should keep free for it, [parts] or not.
  static double height(BuildContext context, {bool parts = false}) =>
      _tall(MediaQuery.textScalerOf(context), parts);

  static double _tall(TextScaler scaler, bool parts) =>
      14 + scaler.scale(16) * 1.2 + (parts ? scaler.scale(13.5) * 1.2 + 3 : 0) + _gap;

  /// Air between the callout and the point it names.
  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final soft = Color.lerp(pal.bg, pal.ink, 0.24)!;
    final small = context.text.bodySmall!.copyWith(fontSize: 13.5, height: 1.2, color: soft);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.ink, borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 8,
                children: [
                  Text(title, style: small),
                  Text(
                    value,
                    style: numberStyle(16, weight: FontWeight.w600, color: pal.bg),
                  ),
                ],
              ),
              if (parts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, (:key, :value)) in parts.indexed) ...[
                        if (i > 0) const SizedBox(width: 14),
                        SeriesSwatch(mark: key.mark, color: key.color),
                        const SizedBox(width: 6),
                        Text(key.name, style: small),
                        const SizedBox(width: 6),
                        Text(
                          value,
                          style: numberStyle(13, weight: FontWeight.w600, color: pal.bg),
                        ),
                      ],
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

/// Holds something above a moving spot, always inside the chart. It only repaints as it
/// moves; nothing is built or laid out again.
class FloatAbove extends StatelessWidget {
  const FloatAbove({
    super.key,
    required this.spot,
    required this.shown,
    required this.moves,
    required this.child,
    this.lane,
    this.left = 0,
  });

  /// The spot it floats above. Asked for again on every repaint.
  final Offset Function() spot;

  /// 0 hidden, 1 there. May spring a little past 1.
  final double Function() shown;

  /// Everything [spot] and [shown] depend on.
  final Listenable moves;
  final Widget child;

  /// Floats up from the spot into the lane this high at the top of the chart and stays
  /// there, where it hides neither the data nor itself under a finger.
  final double? lane;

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
          lane: lane,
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
    required this.lane,
    required this.left,
    required this.still,
    required Listenable moves,
  }) : super(repaint: moves);

  final Offset Function() spot;
  final double Function() shown;
  final double? lane;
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
    final rest = switch (lane) {
      final lane? => inside(lane - Callout._gap - box.height, above),
      null => above,
    };
    // Grows out of the spot it names, wherever its own edges had to go.
    final scale = lerpDouble(0.5, 1, way)!;
    final from = Offset(inside(to.dx - x, box.width), box.height);
    context.paintChild(
      0,
      opacity: (t * 1.6 - 0.2).clamp(0.0, 1.0),
      transform: Matrix4.translationValues(
        x + from.dx * (1 - scale),
        lerpDouble(above, rest, way)! + from.dy * (1 - scale),
        0,
      )..scaleByDouble(scale, scale, 1, 1),
    );
  }

  // The callbacks read live state, so a rebuilt chart always needs a fresh look.
  @override
  bool shouldRepaint(_FloatDelegate old) => true;
}

/// The thin line that ties a callout in its [lane] to the [spot] it names.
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

  static const _mark = 23.0;

  /// The height it takes at [width], so nothing underneath runs into it.
  static double height(BuildContext context, List<SeriesKey> items, double width) {
    final style = context.text.bodySmall!, scaler = MediaQuery.textScalerOf(context);
    var done = 0.0, line = 0.0, end = 0.0;
    for (final item in items) {
      final text = measureText(item.name, style, scaler, width: width - _mark);
      final wide = _mark + text.width;
      if (end > 0 && end + Gap.l + wide > width) {
        done += line;
        line = end = 0;
      }
      end += (end > 0 ? Gap.l : 0) + wide;
      line = math.max(line, text.height);
    }
    return done + line;
  }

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
              const SizedBox(width: _mark - SeriesSwatch.width),
              Flexible(child: Text(item.name, style: context.text.bodySmall)),
            ],
          ),
      ],
    ),
  );
}

/// The little mark beside the name of a series, in legends and callouts.
class SeriesSwatch extends StatelessWidget {
  const SeriesSwatch({super.key, required this.mark, required this.color});

  final SeriesMark mark;
  final Color color;

  static const width = 16.0;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(width, 9), painter: _SwatchPainter(mark, color));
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

/// What a chart says when there is nothing to draw yet.
class ChartMessage extends StatelessWidget {
  const ChartMessage(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Center(
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.soft),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          words,
          textAlign: TextAlign.center,
          style: context.text.bodySmall!.copyWith(color: context.pal.onSoft),
        ),
      ),
    ),
  );
}
