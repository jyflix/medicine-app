import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/motion.dart';
import '../widgets/panel.dart';
import '../widgets/whole_words.dart';
import 'chart_base.dart';

/// One number that matters: what it is, how it is doing, and where it is heading.
///
/// Made for two in a row at the top of a dashboard, and just as happy across the full
/// width. Wrap the row in an [IntrinsicHeight] to give neighbours the same height.
///
/// ```dart
/// StatTile(
///   label: 'Sales today',
///   value: sales.format(),
///   change: 0.12,
///   note: 'Yesterday ${before.format()}',
///   icon: Icons.payments_rounded,
///   trend: [for (final d in week) d.sales.minor],
/// )
/// ```
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    this.value,
    this.figure,
    this.note,
    this.change,
    this.upIsGood = true,
    this.trend,
    this.icon,
    this.onTap,
    this.arrow = false,
  }) : assert((value == null) != (figure == null), 'Give a value or a figure, not both.');

  /// What the number counts: "Sales today".
  final String label;

  /// The number, already written out.
  final String? value;

  /// Replaces [value] with a widget, such as a number that rolls when it changes:
  /// `RollingMoney(value: sales, style: StatTile.figureStyle)`. It shrinks to fit.
  final Widget? figure;

  /// A quiet line underneath: "Yesterday ₹11,070".
  final String? note;

  /// Change since the period before, as a share: 0.12 is up 12%. Null hides the tag.
  final double? change;

  /// False when more is worse, such as returns or late deliveries.
  final bool upIsGood;

  /// Recent values, oldest first, drawn as a small line.
  final List<num>? trend;
  final IconData? icon;
  final VoidCallback? onTap;

  /// Shows that a tap leads further. For wide tiles, where there is room for it.
  final bool arrow;

  /// How the big number is set. A [figure] of plain text has it already.
  static final figureStyle = numberStyle(26);

  ({String text, String words, Tone tone, IconData icon})? get _change {
    final by = change;
    if (by == null || !by.isFinite) return null;
    final size = by.abs();
    if (size < 0.0005) {
      return (text: '0%', words: 'no change', tone: Tone.plain, icon: Icons.east_rounded);
    }
    final text = size >= 9.995 ? '999%+' : ChartFormat.percent(size);
    final up = by > 0;
    return (
      text: text,
      words: '${up ? 'up' : 'down'} ${spoken(text)}',
      tone: up == upIsGood ? Tone.good : Tone.bad,
      icon: up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final style = figureStyle.copyWith(color: pal.ink);
    final change = _change;
    final tag = change == null
        ? null
        : Semantics(
            label: change.words,
            excludeSemantics: true,
            // A tag cuts long text short. This one shrinks instead.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Swap(
                child: Tag(
                  change.text,
                  key: ValueKey((change.text, change.tone)),
                  tone: change.tone,
                  icon: change.icon,
                ),
              ),
            ),
          );
    final number = ConstrainedBox(
      // A long number shrinks, but keeps its height, so the labels of two tiles line up.
      constraints: BoxConstraints(
        minHeight: measureText('0', style, MediaQuery.textScalerOf(context)).height,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: DefaultTextStyle.merge(
          style: style,
          child: value == null
              ? figure!
              : Swap(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(value!, key: ValueKey(value), maxLines: 1),
                ),
        ),
      ),
    );
    final words = value == null ? null : [label, spoken(value!), ?change?.words, ?note].join(', ');

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      // In a row of tiles the lines all sit at the foot.
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Gap.s,
                  runSpacing: Gap.s,
                  children: [IconWell(icon!, size: 38), ?tag],
                ),
              ),
              const SizedBox(height: 14),
              number,
            ] else
              Wrap(
                spacing: Gap.s,
                runSpacing: Gap.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [number, ?tag],
              ),
            const SizedBox(height: 3),
            WholeWords(child: Text(label, style: context.text.bodySmall)),
            if (note != null) ...[
              const SizedBox(height: 2),
              WholeWords(child: Text(note!, style: context.text.bodySmall!.copyWith(fontSize: 13))),
            ],
          ],
        ),
        if (trend != null)
          Padding(
            padding: const EdgeInsets.only(top: Gap.m),
            child: Sparkline(values: trend!),
          ),
      ],
    );
    final tile = Panel(
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      label: words,
      child: !arrow
          ? content
          : Row(
              children: [
                Expanded(child: content),
                Icon(Icons.chevron_right_rounded, color: pal.muted),
              ],
            ),
    );
    return onTap != null || words == null
        ? MergeSemantics(child: tile)
        : Semantics(container: true, label: words, excludeSemantics: true, child: tile);
  }
}

/// A line without axes, just enough to show the way things are going. Part of [StatTile],
/// and small enough for a table row.
class Sparkline extends StatefulWidget {
  const Sparkline({super.key, required this.values, this.height = 36, this.color, this.label});

  /// Oldest first.
  final List<num> values;
  final double height;

  /// Defaults to the role's own colour.
  final Color? color;

  /// Read aloud. Without it the line counts as decoration.
  final String? label;

  @override
  State<Sparkline> createState() => _SparklineState();
}

class _SparklineState extends State<Sparkline> with SingleTickerProviderStateMixin {
  late final _shift = AnimationController(vsync: this, duration: Motion.slow);

  /// Heights from 0 at the bottom to 1 at the top.
  List<double> _from = const [];
  late List<double> _to = _fit(widget.values);
  bool _started = false;

  static List<double> _fit(List<num> values) {
    final real = [
      for (final v in values)
        if (v.isFinite) v.toDouble(),
    ];
    if (real.isEmpty) return real;
    final low = real.reduce(math.min), high = real.reduce(math.max);
    if (low == high) return List.filled(math.max(2, real.length), low == 0 ? 0 : 0.5);
    return [for (final v in real) (v - low) / (high - low)];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(Sparkline old) {
    super.didUpdateWidget(old);
    final next = _fit(widget.values);
    if (listEquals(next, _to)) return;
    _from = _current();
    _to = next;
    _play();
  }

  void _play() => Motion.reduced(context) ? _shift.value = 1 : _shift.forward(from: 0);

  /// Each value a little after the one before it, so the line rises like a wave.
  List<double> _current() {
    final t = _shift.value;
    if (t >= 1 || _to.isEmpty) return _to;
    final old = SmoothCurve(_from), last = _to.length - 1;
    return [
      for (final (i, to) in _to.indexed)
        () {
          final along = i / last;
          final from = old.at(along * math.max(0, _from.length - 1));
          return from + (to - from) * Motion.out.transform((t * 1.45 - 0.45 * along).clamp(0, 1));
        }(),
    ];
  }

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final line = RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, widget.height),
        painter: _SparkPainter(
          values: _current,
          moves: _shift,
          color: widget.color ?? pal.primary,
          core: widget.color == null ? pal.accent : pal.surface,
          ring: pal.surface,
          rest: pal.line,
          wash: pal.isDark ? 0.16 : 0.1,
        ),
      ),
    );
    return widget.label == null
        ? ExcludeSemantics(child: line)
        : Semantics(label: widget.label, child: line);
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({
    required this.values,
    required Listenable moves,
    required this.color,
    required this.core,
    required this.ring,
    required this.rest,
    required this.wash,
  }) : super(repaint: moves);

  final List<double> Function() values;
  final Color color, core, ring, rest;

  /// How strongly the area under the line is tinted.
  final double wash;

  @override
  void paint(Canvas canvas, Size size) {
    // Room for the dot at the end.
    final box = Rect.fromLTRB(1.5, 7, size.width - 7, size.height - 5);
    final now = values();
    if (now.isEmpty) {
      canvas.drawLine(
        box.bottomLeft,
        Offset(size.width - 1.5, box.bottom),
        Paint()
          ..color = rest
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    Offset place(double i, double v) =>
        Offset(box.left + box.width * i / (now.length - 1), box.bottom - v * box.height);
    final path = SmoothCurve(now).path(place);
    final foot = size.height, round = math.min(8.0, box.width / 4);
    final area = Path.from(path)
      ..lineTo(box.right, foot - round)
      ..quadraticBezierTo(box.right, foot, box.right - round, foot)
      ..lineTo(box.left + round, foot)
      ..quadraticBezierTo(box.left, foot, box.left, foot - round)
      ..close();
    final end = place(now.length - 1, now.last);
    canvas
      ..drawPath(area, Paint()..color = color.withValues(alpha: wash))
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(end, 6.5, Paint()..color = ring)
      ..drawCircle(end, 4.5, Paint()..color = color)
      ..drawCircle(end, 2, Paint()..color = core);
  }

  // Reads the line as it is now, so a rebuilt one always needs a fresh look.
  @override
  bool shouldRepaint(_SparkPainter old) => true;
}
