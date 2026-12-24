import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/order_parts.dart';
import '../rides.dart';
import 'route_sketch.dart';

/// A job to say yes or no to: what it pays, where it goes and what waits at the door. The
/// ring around "Pass" empties as the offer runs out.
class OfferCard extends StatelessWidget {
  const OfferCard({
    super.key,
    required this.order,
    required this.until,
    required this.now,
    required this.clock,
    required this.onTake,
    required this.onPass,
    required this.onRanOut,
  });

  final Order order;

  /// When the offer leaves the screen.
  final DateTime until;
  final DateTime now;
  final DateTime Function() clock;
  final Future<void> Function() onTake;
  final VoidCallback onPass;
  final VoidCallback onRanOut;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final pay = order.pay;
    return Springy(
      from: 0,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, (1 - t) * 70),
        child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
      ),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: 'Pays $pay${order.bill.tip.isPositive ? ', with tip' : ''}',
                    excludeSemantics: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text('$pay', style: numberStyle(40, color: pal.ink)),
                          if (order.bill.tip.isPositive) ...[
                            const SizedBox(width: Gap.s),
                            Text(
                              'with ${order.bill.tip} tip',
                              style: context.text.titleMedium!.copyWith(color: pal.good),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Gap.m),
                Pressable(
                  onTap: onPass,
                  label: 'Pass on this job',
                  shape: const CircleBorder(),
                  depth: 0.9,
                  child: CountdownRing(
                    endsAt: until,
                    total: OfferBoard.stay,
                    clock: clock,
                    size: 62,
                    onDone: onRanOut,
                    child: Text(
                      'Pass',
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                      style: context.text.labelMedium!.copyWith(color: pal.muted),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.m),
            RouteSketch(km: order.distanceKm, area: order.areaName),
            const SizedBox(height: Gap.m),
            JobFacts(order, now: now),
            const SizedBox(height: Gap.l),
            SwipeToConfirm(label: 'Take it', done: 'It is yours', onConfirmed: onTake),
          ],
        ),
      ),
    );
  }
}

/// What is in the bag, what waits at the door and, if it is not now, when.
class JobFacts extends StatelessWidget {
  const JobFacts(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Gap.l,
    runSpacing: Gap.xs,
    children: [
      if (order.isScheduled)
        JobFact(Icons.schedule_rounded, slotLabel(order.slot, now), strong: true),
      JobFact(Icons.shopping_bag_rounded, count(order.units, 'item')),
      JobFact(
        order.dueAtDoor.isZero ? Icons.check_circle_rounded : order.payMethod.icon,
        order.moneyAtDoor,
      ),
    ],
  );
}

/// An icon and a few words, large enough to read at arm's length.
class JobFact extends StatelessWidget {
  const JobFact(this.icon, this.words, {super.key, this.strong = false, this.ink});

  final IconData icon;
  final String words;

  /// For the one that changes everything, such as a later slot.
  final bool strong;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final color = ink ?? (strong ? pal.primaryText : pal.ink);
    final letters = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: letters.scale(20), color: ink ?? pal.primaryText),
        const SizedBox(width: 6),
        Flexible(
          child: Text(words, style: context.text.titleMedium!.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// How a rider talks about a job.
extension JobWords on Order {
  /// The neighbourhood. The city is the same for every order, so it says nothing.
  String get areaName => switch (address) {
    null => 'the customer',
    final a when a.line2.trim().isNotEmpty => a.line2.trim(),
    final a => a.areaOnly.isEmpty ? 'the customer' : a.areaOnly,
  };

  String get moneyAtDoor => dueAtDoor.isZero
      ? 'Paid already'
      : payMethod == PayMethod.cash
      ? 'Collect $dueAtDoor in cash'
      : 'Collect $dueAtDoor by ${payMethod == PayMethod.card ? 'card' : 'UPI'}';

  String get customerFirstName => customer.name.trim().split(RegExp(r'\s+')).first;

  /// Whoever opens the door, who may not be the one who ordered.
  String get doorPhone => switch (address?.phone) {
    final phone? when phone.isNotEmpty => phone,
    _ => customer.phone,
  };
}
