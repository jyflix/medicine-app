import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/doses.dart';
import '../../common/tube_steps.dart';
import 'letters.dart';
import 'rx_look.dart';

/// What happened to a prescription so far: sent, being checked, approved or not.
class RxStory extends StatelessWidget {
  const RxStory(
    this.rx, {
    super.key,
    required this.line,
    required this.now,
    this.orders = const [],
    this.soon = '',
  });

  final Prescription rx;

  /// How far down the line is filled: 1 at the second step, 2 at the last one. The answer shows
  /// once the line gets there.
  final Animation<double> line;
  final DateTime now;

  /// The numbers of the orders that wait for the answer, or for another prescription when this
  /// one was not accepted.
  final List<String> orders;

  /// When there will be an answer.
  final String soon;

  /// Whether a [line] that is filled this far shows the answer.
  static bool answered(double line) => line > 1.9;

  @override
  Widget build(BuildContext context) => Stretch(
    child: AnimatedBuilder(
      animation: line,
      builder: (context, _) {
        final waiting = rx.status == RxStatus.pending, told = !waiting && answered(line.value);
        final by = rx.reviewedBy, at = rx.reviewedAt, pal = context.pal;
        return Column(
          children: [
            TubeStep(
              fill: line.value,
              mark: const StepMark(Icons.check_rounded),
              title: 'Sent',
              body: wholeTimes(dayTimeLabel(rx.createdAt, now)),
            ),
            TubeStep(
              fill: line.value - 1,
              mark: Swap(
                child: waiting
                    ? const StepMark(
                        Icons.hourglass_top_rounded,
                        key: ValueKey('waits'),
                        waits: true,
                      )
                    : const StepMark(Icons.check_rounded, key: ValueKey('done')),
              ),
              title: waiting ? 'Being checked' : 'Checked',
              body: wholeTimes(
                waiting
                    ? [
                        if (soon.isNotEmpty) soon,
                        if (orders.isNotEmpty)
                          '${joinWords(orders)} ${orders.length == 1 ? 'goes' : 'go'} on after that.',
                      ].join(' ')
                    : by == null || at == null
                    ? [if (by != null) 'By $by', if (at != null) dayTimeLabel(at, now)].join()
                    : 'By $by ${whenWords(at, now)}',
              ),
            ),
            // Told to those who hear the page, too.
            Semantics(
              liveRegion: true,
              child: TubeStep(
                last: true,
                mark: Springy(
                  target: told ? 1 : 0,
                  spring: Motion.bouncy,
                  builder: (context, t, child) => Stack(
                    alignment: Alignment.center,
                    children: [
                      const StepMark(null),
                      if (t > 0) Transform.scale(scale: t, child: child),
                    ],
                  ),
                  child: rx.status == RxStatus.rejected
                      ? StepMark(Icons.close_rounded, color: pal.bad)
                      : StepMark(rx.icon(now), color: rx.isOver(now) ? pal.muted : pal.good),
                ),
                title: told ? rx.label(now) : 'Ready to order from',
                body: told ? _answer : 'With its medicines in a basket for you.',
                ahead: !told,
              ),
            ),
          ],
        );
      },
    ),
  );

  String get _answer {
    if (rx.status == RxStatus.rejected) {
      return switch (orders) {
        [] => 'Send a new photo, and we look again.',
        [final order] => '$order waits for a new photo.',
        final orders => '${joinWords(orders)} wait for a new photo.',
      };
    }
    if (rx.usedOn != null) return 'It was good for one order. Ask your doctor for a new one.';
    final until = rx.validUntil;
    if (until == null) return 'You can order from it.';
    if (rx.isOver(now)) {
      return 'It was valid until ${dateLabel(until, now)}. Ask your doctor for a new one.';
    }
    if (rx.onceOnly) return 'It is good for one order, until ${dateLabel(until, now)}.';
    final days = daysBetween(now, until);
    return days == 0
        ? 'Today is the last day to order from it.'
        : 'Valid until ${dateLabel(until, now)}, ${count(days, 'more day')}.';
  }
}
