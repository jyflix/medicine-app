import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../doses.dart';
import 'rx_look.dart';

/// What happened to a prescription so far: sent, being checked, approved or not. When the
/// answer comes in while somebody is looking, the line runs down to it.
class RxStory extends StatefulWidget {
  const RxStory(this.rx, {super.key, required this.now});

  final Prescription rx;
  final DateTime now;

  @override
  State<RxStory> createState() => _RxStoryState();
}

class _RxStoryState extends State<RxStory> with SingleTickerProviderStateMixin {
  /// How far down the line is filled: 1 at the second step, 2 at the last one.
  late final _line = AnimationController.unbounded(vsync: this, value: _goal);

  double get _goal => widget.rx.status == RxStatus.pending ? 1 : 2;

  @override
  void didUpdateWidget(RxStory old) {
    super.didUpdateWidget(old);
    if (old.rx.status == widget.rx.status) return;
    if (widget.rx.status == RxStatus.approved) Haptics.success();
    if (widget.rx.status == RxStatus.rejected) Haptics.error();
    if (Motion.reduced(context)) {
      _line.value = _goal;
    } else {
      _line.animateWith(SpringSimulation(_flow, _line.value, _goal, 0, snapToEnd: true));
    }
  }

  static final _flow = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 900),
    bounce: 0,
  );

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rx = widget.rx, now = widget.now, pal = context.pal;
    final waiting = rx.status == RxStatus.pending, refused = rx.status == RxStatus.rejected;
    final by = rx.reviewedBy, at = rx.reviewedAt;
    return AnimatedBuilder(
      animation: _line,
      builder: (context, _) {
        final arrived = _line.value > 1.9;
        return Column(
          children: [
            _Step(
              fill: _line.value,
              mark: const _Mark(Icons.check_rounded),
              title: 'Sent',
              body: dayTimeLabel(rx.createdAt, now),
            ),
            _Step(
              fill: _line.value - 1,
              mark: _Mark(
                waiting ? Icons.hourglass_top_rounded : Icons.check_rounded,
                waits: waiting,
              ),
              title: waiting ? 'Being checked' : 'Checked',
              body: waiting
                  ? 'The pharmacist reads it. You hear from us as soon as it is done.'
                  : [if (by != null) 'By $by', if (at != null) dayTimeLabel(at, now)].join(', '),
            ),
            _Step(
              last: true,
              mark: Springy(
                target: !waiting && arrived ? 1 : 0,
                spring: Motion.bouncy,
                builder: (context, t, child) => Stack(
                  alignment: Alignment.center,
                  children: [
                    const _Mark(null),
                    if (t > 0) Transform.scale(scale: t, child: child),
                  ],
                ),
                child: _Mark(
                  refused ? Icons.close_rounded : rx.icon(now),
                  color: refused ? pal.bad : (rx.isOver(now) ? pal.muted : pal.good),
                ),
              ),
              title: waiting ? 'Ready to order from' : rx.label(now),
              body: switch (rx.status) {
                RxStatus.pending => 'With the medicines on it in a basket for you.',
                RxStatus.rejected => 'Send a new photo, and we look again.',
                RxStatus.approved => switch (rx.validUntil) {
                  null => 'You can order from it.',
                  final until when rx.isOver(now) =>
                    'It was valid until ${dateLabel(until, now)}. Ask your doctor for a new one.',
                  final until => switch (daysBetween(now, until)) {
                    0 => 'Today is the last day to order from it.',
                    final days =>
                      'Valid until ${dateLabel(until, now)}, ${count(days, 'more day')}.',
                  },
                },
              },
              ahead: waiting,
            ),
          ],
        );
      },
    );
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
                    if (body.isNotEmpty) Text(body, style: context.text.bodySmall),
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
  const _Mark(this.icon, {this.color, this.waits = false});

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
