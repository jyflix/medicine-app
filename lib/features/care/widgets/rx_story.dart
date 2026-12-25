import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../doses.dart';
import 'rx_look.dart';

/// What happened to a prescription so far: sent, being checked, approved or not.
class RxStory extends StatelessWidget {
  const RxStory(this.rx, {super.key, required this.line, required this.now, this.stuck = const []});

  final Prescription rx;

  /// How far down the line is filled: 1 at the second step, 2 at the last one. The answer shows
  /// once the line gets there.
  final Animation<double> line;
  final DateTime now;

  /// The numbers of the orders that wait for another one, when this one was not accepted.
  final List<String> stuck;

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
            _Step(
              fill: line.value,
              mark: const _Mark(Icons.check_rounded),
              title: 'Sent',
              body: dayTimeLabel(rx.createdAt, now),
            ),
            _Step(
              fill: line.value - 1,
              mark: Swap(
                child: waiting
                    ? const _Mark(Icons.hourglass_top_rounded, key: ValueKey('waits'), waits: true)
                    : const _Mark(Icons.check_rounded, key: ValueKey('done')),
              ),
              title: waiting ? 'Being checked' : 'Checked',
              body: waiting
                  ? 'We tell you as soon as it is done.'
                  : [if (by != null) 'By $by', if (at != null) dayTimeLabel(at, now)].join(', '),
            ),
            // Told to those who hear the page, too.
            Semantics(
              liveRegion: true,
              child: _Step(
                last: true,
                mark: Springy(
                  target: told ? 1 : 0,
                  spring: Motion.bouncy,
                  builder: (context, t, child) => Stack(
                    alignment: Alignment.center,
                    children: [
                      const _Mark(null),
                      if (t > 0) Transform.scale(scale: t, child: child),
                    ],
                  ),
                  child: rx.status == RxStatus.rejected
                      ? _Mark(Icons.close_rounded, color: pal.bad)
                      : _Mark(rx.icon(now), color: rx.isOver(now) ? pal.muted : pal.good),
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
      return switch (stuck) {
        [] => 'Send a new photo, and we look again.',
        [final order] => '$order waits for a new photo.',
        final orders => '${joinWords(orders)} wait for a new photo.',
      };
    }
    final until = rx.validUntil;
    if (until == null) return 'You can order from it.';
    if (rx.isOver(now)) {
      return 'It was valid until ${dateLabel(until, now)}. Ask your doctor for a new one.';
    }
    final days = daysBetween(now, until);
    return days == 0
        ? 'Today is the last day to order from it.'
        : 'Valid until ${dateLabel(until, now)}, ${count(days, 'more day')}.';
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.mark,
    required this.title,
    required this.body,
    this.fill = 0,
    this.last = false,
    this.ahead = false,
  });

  final Widget mark;
  final String title, body;

  /// How much of the line to the next step is full, 0 to 1.
  final double fill;
  final bool last;

  /// Still to come.
  final bool ahead;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 34,
              child: Column(
                children: [
                  SizedBox.square(dimension: 34, child: mark),
                  if (!last)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: CustomPaint(
                          size: const Size(5, double.infinity),
                          painter: _TubePainter(fill.clamp(0, 1), pal.primary, pal.track),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 5, bottom: last ? 0 : 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Swap(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        title,
                        key: ValueKey(title),
                        style: context.text.titleMedium!.copyWith(color: ahead ? pal.muted : null),
                      ),
                    ),
                    Swap(
                      alignment: Alignment.topLeft,
                      child: Text(body, key: ValueKey(body), style: context.text.bodySmall),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round sign of a step. Without an [icon] it is still to come.
class _Mark extends StatelessWidget {
  const _Mark(this.icon, {super.key, this.color, this.waits = false});

  final IconData? icon;
  final Color? color;

  /// Somebody is at it right now, so it breathes.
  final bool waits;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, icon = this.icon;
    final face = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: icon == null ? pal.surface : (waits ? pal.accent : color ?? pal.primary),
        border: icon == null ? Border.all(color: pal.track, width: 3) : null,
      ),
      child: icon == null ? null : Icon(icon, size: 19, color: waits ? pal.onAccent : pal.surface),
    );
    if (!waits) return face;
    return Ambient(
      child: face,
      builder: (context, seconds, child) {
        final t = (seconds / 2.2) % 1;
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Transform.scale(
              scale: 1 + t * 0.55,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: pal.accent.withValues(alpha: 0.42 * (1 - t)),
                ),
              ),
            ),
            child!,
          ],
        );
      },
    );
  }
}

class _TubePainter extends CustomPainter {
  const _TubePainter(this.t, this.color, this.track);

  final double t;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const round = Radius.circular(2.5);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, round), Paint()..color = track);
    if (t <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & Size(size.width, size.height * t), round),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TubePainter old) => t != old.t || color != old.color || track != old.track;
}
