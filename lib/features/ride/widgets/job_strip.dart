import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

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

  /// Where [order] stands, as far as the pharmacy can tell. What the rider does in between,
  /// such as walking up to the counter, only their own screen knows.
  static JobStep at(Order order) => switch (order.status) {
    OrderStatus.pickedUp => ride,
    OrderStatus.arrived => order.dueAtDoor.isPositive ? pay : door,
    _ => shop,
  };
}

/// The steps of a delivery as stops along a road. The capsule stands at the one to do now and
/// rides on to the next, leaving a check behind.
class JobStrip extends StatelessWidget {
  const JobStrip({super.key, required this.steps, required this.step, this.onColor = false});

  final List<JobStep> steps;
  final JobStep step;

  /// On top of a panel in the role's own colour.
  final bool onColor;

  static const _height = 44.0, _thumb = 66.0, _stop = 34.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final at = steps.indexOf(step);
    final road = onColor ? pal.onPrimary.withValues(alpha: 0.2) : pal.line;
    final done = onColor ? pal.onPrimary : pal.primary;
    return Semantics(
      label: 'Step ${at + 1} of ${steps.length}: ${step.words}',
      excludeSemantics: true,
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, box) {
            // The first and the last stop stand on the margins of the page.
            final gap = (box.maxWidth - _stop) / (steps.length - 1);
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
                      top: (_height - _stop) / 2,
                      child: _Stop(icon: s.icon, passed: t > i + 0.5, onColor: onColor),
                    ),
                  Positioned(
                    left: (gap * t - (thumb - _stop) / 2).clamp(0, box.maxWidth - thumb),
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
    left: _stop / 2,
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
  final bool passed, onColor;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink) = switch ((passed, onColor)) {
      (true, false) => (pal.primary, pal.onPrimary),
      (true, true) => (pal.onPrimary, pal.primary),
      (false, false) => (pal.line, pal.muted),
      (false, true) => (Color.lerp(pal.primary, pal.onPrimary, 0.2)!, pal.onPrimary),
    };
    return AnimatedContainer(
      duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
      width: JobStrip._stop,
      height: JobStrip._stop,
      decoration: BoxDecoration(shape: BoxShape.circle, color: back),
      child: Swap(
        duration: Motion.quick,
        child: Icon(
          passed ? Icons.check_rounded : icon,
          key: ValueKey(passed),
          size: 18,
          color: ink,
        ),
      ),
    );
  }
}

/// One half in each colour, like every capsule in the app. On a panel in the first of them
/// that half is white instead.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.width, required this.icon, required this.onColor});

  final double width;
  final IconData icon;
  final bool onColor;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return CustomPaint(
      painter: CapsulePainter(
        a: onColor ? Colors.white : pal.primary,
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
