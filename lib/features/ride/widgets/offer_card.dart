import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'job_facts.dart';
import 'time_left.dart';
import 'trip_map.dart';
import 'trip_stops.dart';
import 'work_card.dart';

/// A job to say yes or no to: the way on a map, what it pays, where it goes and what waits at the
/// door. The seconds that are left count down on the map, well away from "Decline".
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
    this.withMap = true,
    this.brief = false,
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

  /// Off where the screen is too short for it.
  final bool withMap;

  /// For somebody who already has a bag or a job to look after: only where it goes. They know the
  /// way to the pharmacy.
  final bool brief;

  /// Without a surface of its own, for as long as it turns into something else.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final map = withMap && !brief;
    // Large letters take some of it, so that the swipe is still on the screen.
    final gap = Gap.l - (context.letters - 1).clamp(0, 0.42) * 12;
    final time = TimeLeft(until: until, clock: clock, onDone: onRanOut, onMap: map);
    return Springy(
      from: 0,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, (1 - t) * 70),
        child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
      ),
      child: Panel(
        color: bare ? Colors.transparent : null,
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            Unfold(
              child: !map
                  ? null
                  : ClipRRect(
                      key: const ValueKey('map'),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.l)),
                      child: TripMap(order, height: TripMap.heightIn(context), corner: time),
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                WorkCard.margin,
                map ? gap : WorkCard.margin,
                WorkCard.margin,
                WorkCard.margin,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OfferPay(order, onPass: onPass),
                  SizedBox(height: gap),
                  OfferStops(order, now: now, brief: brief, end: map ? null : time),
                  SizedBox(height: gap + 2),
                  SwipeToConfirm(label: 'Swipe to accept', done: 'Accepted', onConfirmed: onTake),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Takes an offer off the screen. The pharmacy is told a few seconds later, so until then it can
/// be taken back.
void declineOffer(BuildContext context, WidgetRef ref, String id) {
  final board = ref.read(offerBoardProvider.notifier)..pass(id);
  Toast.show(
    context,
    'Order declined',
    icon: Icons.waving_hand_rounded,
    action: 'Undo',
    onAction: () => board.keep(id),
    stay: OfferBoard.regret,
  );
}

/// What a job pays, as large as it gets, how far it is from the pharmacy to the door, and the way
/// to say no.
class OfferPay extends StatelessWidget {
  const OfferPay(this.order, {super.key, this.size = 40, this.onPass});

  final Order order;

  /// Of the letters of the amount.
  final double size;

  /// Null leaves "Decline" out.
  final VoidCallback? onPass;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _words(context)),
      if (onPass != null) ...[
        const SizedBox(width: Gap.m),
        CapsuleButton(
          label: 'Decline',
          icon: Icons.close_rounded,
          tone: ButtonTone.soft,
          small: true,
          expand: false,
          onPressed: onPass,
        ),
      ],
    ],
  );

  Widget _words(BuildContext context) {
    final pal = context.pal, pay = order.pay, tip = order.bill.tip;
    final minutes = (rideTime(order.distanceKm).inSeconds / 60).ceil();
    final far = '${distanceLabel(order.distanceKm)}, $minutes min';
    return Semantics(
      label: 'Pays $pay${tip.isPositive ? ', with $tip tip' : ''}. $far',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$pay', style: numberStyle(size, color: pal.ink)),
          ),
          Text(far, style: context.text.titleMedium),
          if (tip.isPositive) ...[
            const SizedBox(height: Gap.s),
            Tag('$tip tip', icon: Icons.favorite_rounded, tone: Tone.good),
          ],
        ],
      ),
    );
  }
}

/// Where the bag is, where it goes and what waits at the door, for somebody who has not said yes
/// yet. Nothing in it says who ordered or what.
class OfferStops extends ConsumerWidget {
  const OfferStops(this.order, {super.key, required this.now, this.brief = false, this.end});

  final Order order;
  final DateTime now;

  /// See [OfferCard.brief].
  final bool brief;

  /// See [TripStops.end].
  final Widget? end;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (order.isScheduled)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.l),
          child: JobFact(
            Icons.schedule_rounded,
            slotLabel(order.slot, now),
            ink: context.pal.primaryText,
          ),
        ),
      TripStops(
        from: brief ? null : (place: ref.watch(shopProvider).name, more: order.load),
        to: (place: order.areaName, more: end == null ? order.moneyAtDoor : order.shortMoneyAtDoor),
        end: end,
      ),
    ],
  );
}
