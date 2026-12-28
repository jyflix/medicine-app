import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/order_parts.dart';
import '../rides.dart';
import 'figure_row.dart';
import 'route_sketch.dart';
import 'work_card.dart';

// The card of a job on offer, and the few words that describe a job, which the other pages of a
// rider use as well.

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
    this.compact = false,
    this.bare = false,
  });

  final Order order;

  /// When the offer leaves the screen.
  final DateTime until;
  final DateTime now;
  final DateTime Function() clock;
  final Future<void> Function() onTake;
  final VoidCallback onPass;
  final VoidCallback onRanOut;

  /// In as few lines as possible, for somebody who has a delivery to look after.
  final bool compact;

  /// Without a surface of its own, for as long as it turns into something else.
  final bool bare;

  @override
  Widget build(BuildContext context) => Springy(
    from: 0,
    target: 1,
    spring: Motion.bouncy,
    builder: (context, t, child) => Transform.translate(
      offset: Offset(0, (1 - t) * 70),
      child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
    ),
    child: Panel(
      color: bare ? Colors.transparent : null,
      padding: const EdgeInsets.fromLTRB(WorkCard.margin, 16, WorkCard.margin, WorkCard.margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Row(
                    children: [
                      // The place gets whatever the pay leaves, and never less than a third.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: box.maxWidth * (compact && context.roomBesidePay ? 2 / 3 : 1),
                        ),
                        child: _Pays(order),
                      ),
                      if (context.roomBesidePay)
                        Flexible(
                          child: Swap(
                            alignment: Alignment.centerLeft,
                            child: compact
                                ? _Where(order, key: const ValueKey('where'))
                                : const SizedBox(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _pass(context),
            ],
          ),
          Unfold(
            child: compact
                ? null
                : Padding(
                    key: const ValueKey('sketch'),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: RouteSketch(km: order.distanceKm, area: order.areaName),
                  ),
          ),
          SizedBox(height: compact ? Gap.s : Gap.m),
          JobFacts(order, now: now, brief: compact),
          SizedBox(height: compact ? Gap.m : Gap.l),
          SwipeToConfirm(label: 'Take it', done: 'It is yours', onConfirmed: onTake),
        ],
      ),
    ),
  );

  Widget _pass(BuildContext context) => Pressable(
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
        style: context.text.labelMedium!.copyWith(color: context.pal.muted),
      ),
    ),
  );
}

extension on BuildContext {
  /// Whether the name of a place fits between the pay and "Pass". With larger letters it goes
  /// below, where it has a line of its own.
  bool get roomBesidePay => roomForThree && MediaQuery.textScalerOf(this).scale(10) < 12;
}

/// What a job pays, as large as it gets.
class _Pays extends StatelessWidget {
  const _Pays(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, pay = order.pay, tip = order.bill.tip;
    return Semantics(
      label: 'Pays $pay${tip.isPositive ? ', with tip' : ''}',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$pay', style: numberStyle(40, color: pal.ink)),
            if (tip.isPositive)
              Text('with $tip tip', style: context.text.titleSmall!.copyWith(color: pal.good)),
          ],
        ),
      ),
    );
  }
}

/// How far and where to, beside the pay. A [RouteSketch] says the same with a picture.
class _Where extends StatelessWidget {
  const _Where(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(distanceLabel(order.distanceKm), style: numberStyle(18, color: context.pal.ink)),
        const SizedBox(height: 1),
        WholeWords(
          child: Text(
            order.areaName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleSmall!.copyWith(color: context.pal.muted, height: 1.15),
          ),
        ),
      ],
    ),
  );
}

/// What is in the bag, what waits at the door and, if it is not now, when.
class JobFacts extends StatelessWidget {
  const JobFacts(this.order, {super.key, required this.now, this.brief = false});

  final Order order;
  final DateTime now;

  /// Without what can wait until the job is taken.
  final bool brief;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Gap.l,
    runSpacing: Gap.xs,
    children: [
      if (order.isScheduled)
        JobFact(Icons.schedule_rounded, slotLabel(order.slot, now), strong: true),
      if (brief && !context.roomBesidePay)
        JobFact(Icons.near_me_rounded, '${distanceLabel(order.distanceKm)}, ${order.areaName}'),
      if (!brief) JobFact(Icons.shopping_bag_rounded, packs(order.units)),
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

/// For a bag with something in it that belongs in the fridge.
class KeepCool extends StatelessWidget {
  const KeepCool({super.key});

  @override
  Widget build(BuildContext context) =>
      const JobFact(Icons.ac_unit_rounded, 'Keep it cool', strong: true);
}

/// How a rider talks about a job.
extension JobWords on Order {
  bool get isCold => lines.any((l) => l.cold);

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
