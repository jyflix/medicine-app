import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../rides.dart';

/// What a delivery asks of the rider. There is always exactly one of these to do.
enum JobStep {
  shop(Icons.storefront_rounded, 'Go to the pharmacy'),
  code(Icons.shopping_bag_rounded, 'Collect the bag'),
  ride(Icons.two_wheeler_rounded, 'Ride to the customer'),
  pay(Icons.payments_rounded, 'Collect the payment'),
  door(Icons.door_front_door_rounded, 'Hand it over');

  const JobStep(this.icon, this.words);

  final IconData icon;
  final String words;

  /// The steps of [order]. One that is paid for has nothing to collect.
  static List<JobStep> of(Order order) => [
    shop,
    code,
    ride,
    if (order.dueAtDoor.isPositive) pay,
    door,
  ];

  /// Where [order] stands, as far as the pharmacy can tell. That the customer has paid, only the
  /// rider's own screen knows.
  static JobStep at(Order order) => switch (order.status) {
    OrderStatus.pickedUp => ride,
    OrderStatus.arrived => order.dueAtDoor.isPositive ? pay : door,
    _ => order.riderHereAt == null ? shop : code,
  };
}

/// The strip of a job, on its card on the first page and at the top of its own page. It is the
/// same thing on both, so it travels from one to the other.
class JourneyStrip extends StatelessWidget {
  const JourneyStrip(this.order, {super.key, required this.step, this.onColor = 0});

  final Order order;
  final JobStep step;

  /// See [JobStrip.onColor].
  final double onColor;

  @override
  Widget build(BuildContext context) {
    final strip = JobStrip(steps: JobStep.of(order), step: step, onColor: onColor);
    if (Motion.reduced(context)) return strip;
    return Hero(
      tag: ('strip', order.id),
      createRectTween: (from, to) => RectTween(begin: from, end: to),
      flightShuttleBuilder: (_, way, direction, from, to) {
        final (a, b) = (_stripOf(from), _stripOf(to));
        return AnimatedBuilder(
          animation: way,
          builder: (context, _) {
            final t = direction == HeroFlightDirection.push ? way.value : 1 - way.value;
            return JobStrip(
              steps: b.steps,
              // When the page is a step ahead of the card, the capsule rides on under way.
              step: t < 0.1 && b.steps.contains(a.step) ? a.step : b.step,
              onColor: lerpDouble(a.onColor, b.onColor, t)!,
            );
          },
        );
      },
      child: strip,
    );
  }

  static JobStrip _stripOf(BuildContext hero) => (hero.widget as Hero).child as JobStrip;
}

/// The steps of a delivery as stops along a road. The capsule stands at the one to do now and
/// rides on to the next, leaving a check behind.
class JobStrip extends StatelessWidget {
  const JobStrip({super.key, required this.steps, required this.step, this.onColor = 0});

  final List<JobStep> steps;
  final JobStep step;

  /// 1 on top of a panel in the role's own colour, 0 on the page, and something in between on
  /// the way from one to the other.
  final double onColor;

  static const _height = 44.0, _thumb = 66.0;

  /// How large the stops are. The first and the last touch the two ends of the strip.
  static const stop = 34.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final at = steps.indexOf(step);
    final road = Color.lerp(pal.line, pal.onPrimary.withValues(alpha: 0.2), onColor)!;
    final done = Color.lerp(pal.primary, pal.onPrimary, onColor)!;
    return Semantics(
      label: 'Step ${at + 1} of ${steps.length}: ${step.words}',
      excludeSemantics: true,
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, box) {
            // The first and the last stop stand on the margins of the page.
            final gap = (box.maxWidth - stop) / (steps.length - 1);
            final last = steps.length - 1;
            // Room to the next stop, on small phones too.
            final thumb = math.min(_thumb, gap - 4);
            return Springy(
              target: at.toDouble(),
              spring: Motion.bouncy,
              builder: (context, t, _) => Stack(
                children: [
                  _line(road, gap * last),
                  _line(done, gap * t.clamp(0, last)),
                  for (final (i, s) in steps.indexed)
                    Positioned(
                      left: i * gap,
                      top: (_height - stop) / 2,
                      child: _Stop(icon: s.icon, passed: t > i + 0.5, onColor: onColor),
                    ),
                  Positioned(
                    left: (gap * t - (thumb - stop) / 2).clamp(0, box.maxWidth - thumb),
                    top: 0,
                    width: thumb,
                    height: _height,
                    child: _Thumb(
                      width: thumb,
                      icon: steps[t.round().clamp(0, last)].icon,
                      onColor: onColor,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static Widget _line(Color color, double length) => Positioned(
    left: stop / 2,
    top: _height / 2 - 3,
    width: length,
    height: 6,
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
    ),
  );
}

class _Stop extends StatelessWidget {
  const _Stop({required this.icon, required this.passed, required this.onColor});

  final IconData icon;
  final bool passed;
  final double onColor;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    Color tint(Color page, Color panel) => Color.lerp(page, panel, onColor)!;
    final ahead = tint(pal.line, Color.lerp(pal.primary, pal.onPrimary, 0.2)!);
    final behind = tint(pal.primary, pal.onPrimary);
    return TweenAnimationBuilder(
      tween: Tween(end: passed ? 1.0 : 0.0),
      duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
      builder: (context, t, child) => DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: Color.lerp(ahead, behind, t)),
        child: child,
      ),
      child: SizedBox.square(
        dimension: JobStrip.stop,
        child: Swap(
          duration: Motion.quick,
          child: Icon(
            passed ? Icons.check_rounded : icon,
            key: ValueKey(passed),
            size: 18,
            color: passed ? tint(pal.onPrimary, pal.primary) : tint(pal.muted, pal.onPrimary),
          ),
        ),
      ),
    );
  }
}

/// The capsule that stands at the step to do. Its halves have the two colours of the role, like
/// every capsule in the app. On a panel in the first of these colours that half is white instead.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.width, required this.icon, required this.onColor});

  final double width;
  final IconData icon;
  final double onColor;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return CustomPaint(
      painter: CapsulePainter(
        a: Color.lerp(pal.primary, Colors.white, onColor)!,
        b: pal.accent,
        aspect: width / JobStrip._height,
        gloss: false,
      ),
      child: Center(
        child: Swap(
          duration: Motion.quick,
          child: Icon(icon, key: ValueKey(icon), size: 24, color: pal.onPrimary),
        ),
      ),
    );
  }
}
