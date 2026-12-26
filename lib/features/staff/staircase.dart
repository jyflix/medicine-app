import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';

/// One step of a [Staircase]: what is added there or, below zero, taken away. A [sum] stands on
/// the ground, like the first and the last one.
typedef Stair = ({String label, Money amount, bool sum});

/// How one amount becomes another. Every step begins where the one above it ended, and they
/// are built one after the other. When an amount changes later, they all move at once. Give it
/// another key for steps that have nothing to do with these.
///
/// Very large letters need all of the room. They say the same.
class Staircase extends StatefulWidget {
  const Staircase(this.steps, {super.key});

  final List<Stair> steps;

  @override
  State<Staircase> createState() => _StaircaseState();
}

class _StaircaseState extends State<Staircase> {
  /// Milliseconds: until the first step, so that a sheet is there by then, for each step, and
  /// from one to the next.
  static const _wait = 160, _each = 320, _after = 120;

  bool _stands = false;

  @override
  void didUpdateWidget(Staircase old) {
    super.didUpdateWidget(old);
    _stands = _stands || !listEquals(old.steps, widget.steps);
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.steps;
    final pal = context.pal, roomy = context.roomy;
    final spans = <Offset>[];
    var at = 0;
    for (final step in steps) {
      final from = step.sum ? 0 : at;
      at = from + step.amount.minor;
      spans.add(Offset(from.toDouble(), at.toDouble()));
    }
    final most = spans.fold(1.0, (most, s) => math.max(most, math.max(s.dx, s.dy)));
    final all = _wait + _after * (steps.length - 1) + _each;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, step) in steps.indexed)
          MergeSemantics(
            child: !roomy
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: Gap.s),
                    child: _words(context, step),
                  )
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: Gap.m,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: _words(context, step),
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: ExcludeSemantics(
                            child: TweenAnimationBuilder(
                              tween: Tween(
                                begin: Offset(spans[i].dx, spans[i].dx) / most,
                                end: spans[i] / most,
                              ),
                              duration: Motion.reduced(context)
                                  ? Duration.zero
                                  : _stands
                                  ? Motion.slow
                                  : Duration(milliseconds: all),
                              curve: _stands
                                  ? Motion.out
                                  : Interval(
                                      (_wait + _after * i) / all,
                                      (_wait + _after * i + _each) / all,
                                      curve: Motion.out,
                                    ),
                              builder: (context, span, _) => CustomPaint(
                                painter: _StairPainter(
                                  span,
                                  end: spans[i].dy / most,
                                  isSum: step.sum,
                                  isFirst: i == 0,
                                  isLast: i == steps.length - 1,
                                  color: step.sum
                                      ? pal.primary
                                      : step.amount.isNegative
                                      ? pal.muted
                                      : pal.accent,
                                  line: pal.muted.withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }

  Widget _words(BuildContext context, Stair step) {
    final (:label, :amount, :sum) = step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          style: sum
              ? context.text.titleSmall
              : context.text.bodySmall!.copyWith(color: context.pal.muted),
        ),
        Text(
          sum ? '$amount' : amount.format(plus: true),
          style: numberStyle(
            sum ? 17 : 15,
            weight: sum ? FontWeight.w700 : FontWeight.w500,
            color: context.pal.ink,
          ),
        ),
      ],
    );
  }
}

/// A step, and the thin line down to it and on to the next one.
class _StairPainter extends CustomPainter {
  const _StairPainter(
    this.span, {
    required this.end,
    required this.isSum,
    required this.isFirst,
    required this.isLast,
    required this.color,
    required this.line,
  });

  /// Where it begins and how far it is built, as shares of the width.
  final Offset span;

  /// Where it will end.
  final double end;
  final bool isSum, isFirst, isLast;
  final Color color, line;

  /// How thick a step is, and how long it is at least.
  static const _thick = 16.0, _least = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final from = span.dx * size.width, to = span.dy * size.width;
    final top = (size.height - _thick) / 2, bottom = top + _thick;
    final thin = Paint()
      ..color = line
      ..strokeWidth = 1.5;
    double inside(double x) => x.clamp(0.75, size.width - 0.75);
    final isBuilt = (span.dy - end).abs() < 0.002;
    // It comes down to where the last step ended, which is where a sum will end as well.
    if (!isFirst && (isBuilt || !isSum && from != to)) {
      final x = inside(isSum ? to : from);
      canvas.drawLine(Offset(x, 0), Offset(x, top), thin);
    }
    if (!isLast && isBuilt) {
      canvas.drawLine(Offset(inside(to), bottom), Offset(inside(to), size.height), thin);
    }
    if (from == to) return;
    final long = math.max(_least, (to - from).abs());
    final left = (to < from ? from - long : from).clamp(0.0, size.width - long);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, long, _thick),
        Radius.circular(math.min(5, long / 2)),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_StairPainter old) =>
      old.span != span ||
      old.end != end ||
      old.color != color ||
      old.line != line ||
      old.isLast != isLast;
}
