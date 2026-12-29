import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show LocationPermission;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/brand.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../ride_tracker.dart';
import '../rides.dart';
import 'figure_row.dart';
import 'glance.dart';
import 'job_parts.dart';
import 'offer_card.dart';

/// On the road: how far, how long, and where exactly.
class RideStep extends ConsumerWidget {
  const RideStep(this.order, {super.key, required this.share, required this.arriving});

  final Order order;
  final RideShare share;

  /// The button at the bottom is for the arrival now. So the map offers directions, and nothing
  /// is asked any more about the location.
  final bool arriving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.row(Col.settings, 'shop'), to = order.address;
    if (shop == null || to == null) return const SizedBox();
    final now = ref.watch(clockProvider)();
    final person = to.recipient.isEmpty ? order.customer.name : to.recipient;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Before the map, as the answer is the one thing to do until there is one.
        JobInset(
          child: Unfold(
            child: share.needsHelp && !arriving
                ? _ShareAsk(share, name: order.customerFirstName)
                : null,
          ),
        ),
        Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: Glance.height / 2),
              child: JobMap(
                order: order,
                shop: shop.at,
                riding: true,
                note: share == RideShare.demo ? 'Demo ride' : null,
                pill: MapPill(
                  icon: Icons.near_me_rounded,
                  label: 'Directions',
                  shown: arriving,
                  onTap: () => directionsTo(context, order),
                ),
              ),
            ),
            JobInset(
              child: Glance(km: order.kmLeft, minutes: order.minutesLeft(now)),
            ),
          ],
        ),
        JobInset(
          top: Gap.l,
          child: PlacePanel(
            order: order,
            who: person,
            phone: order.doorPhone,
            children: [
              Headline(to.line1, style: context.text.headlineLarge!),
              if (to.line2.isNotEmpty)
                Headline(to.line2, style: context.text.titleLarge!.copyWith(height: 1.35)),
              const SizedBox(height: Gap.m),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Gap.s,
                children: [
                  if (to.landmark.isNotEmpty) JobFact(Icons.flag_rounded, to.landmark),
                  if (order.customerNote.isNotEmpty)
                    JobFact(Icons.format_quote_rounded, order.customerNote, strong: true),
                  JobFact(Icons.person_rounded, person),
                  JobFact(
                    order.dueAtDoor.isZero ? Icons.check_circle_rounded : order.payMethod.icon,
                    order.moneyAtDoor,
                  ),
                  if (order.isCold) const KeepCool(),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the way to the door in the phone's own maps app.
void directionsTo(BuildContext context, Order order) {
  final to = order.address;
  if (to == null) return;
  Launch.directions(
    context,
    to.at,
    name: order.customer.name,
    address: to.oneLine,
    twoWheeler: true,
  ).ignore();
}

/// What happens to the rider's location, before the phone asks its own question. Google Play wants
/// to read here what it is for, and that it goes on while the app is closed or not in use.
class _ShareAsk extends StatelessWidget {
  const _ShareAsk(this.share, {required this.name});

  final RideShare share;
  final String name;

  @override
  Widget build(BuildContext context) {
    final (title, why) = switch (share) {
      RideShare.noLocation => (
        'Location is turned off',
        'Turn it on and $name can watch you come closer.',
      ),
      RideShare.blocked => (
        '$appName may not see your location',
        'Allow it in the settings of your phone, and $name can watch you come closer.',
      ),
      _ => (
        'Let $name see you coming',
        '$appName collects your location and sends it to the pharmacy, so that $name can follow '
            'this delivery on the map, even when the app is closed or not in use. Only while you '
            'carry this order. It stops when you arrive.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.l),
      child: Panel(
        color: context.pal.soft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (context.roomy) ...[
              Icon(Icons.share_location_rounded, size: 28, color: context.pal.onSoft),
              const SizedBox(width: Gap.m),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleLarge!.copyWith(color: context.pal.onSoft)),
                  const SizedBox(height: 2),
                  Text(why, style: context.text.bodyLarge!.copyWith(color: context.pal.onSoft)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one thing to press on the road. It is always in the same place: first a way for the
/// customer to follow, then directions, and at the door the swipe.
class RideDock extends ConsumerWidget {
  const RideDock({
    super.key,
    required this.order,
    required this.share,
    required this.arriving,
    required this.onSkip,
    required this.onThere,
    required this.onArrived,
  });

  final Order order;
  final RideShare share;
  final bool arriving;
  final VoidCallback onSkip, onThere;
  final Future<void> Function() onArrived;

  /// Lets the phone ask its question. Without a yes the ride goes on, just as after "Not now".
  Future<void> _ask(BuildContext context, WidgetRef ref) async {
    final answer = await ref.read(rideTrackerProvider.notifier).allow();
    // A look at the settings answers nothing yet.
    if (!context.mounted || share != RideShare.ask) return;
    if (answer case LocationPermission.whileInUse || LocationPermission.always) return;
    onSkip();
    // An Android phone asks no more after the second no, and then there was nothing to be seen.
    final never = answer == LocationPermission.deniedForever;
    if (never && defaultTargetPlatform == TargetPlatform.android) sayLocationIsBlocked(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Swap(
    alignment: Alignment.bottomCenter,
    child: arriving
        ? _Arrived(onArrived)
        : share.needsHelp
        ? _Pair(
            key: ValueKey(share),
            main: CapsuleButton(
              label: switch (share) {
                RideShare.noLocation => 'Turn on location',
                RideShare.blocked => 'Open settings',
                _ => 'Continue',
              },
              icon: share == RideShare.ask
                  ? Icons.arrow_forward_rounded
                  : Icons.share_location_rounded,
              // The button does not wait, as there may never be an answer. A second tap leads on.
              onPressed: () =>
                  (share == RideShare.blocked ? Launch.settings(context) : _ask(context, ref))
                      .ignore(),
            ),
            // For Apple, words before a question of the phone may lead to it and nowhere else.
            // The rider can still say no to the question.
            other: share == RideShare.ask && defaultTargetPlatform == TargetPlatform.iOS
                ? null
                : 'Not now',
            onOther: onSkip,
          )
        : _Pair(
            key: const ValueKey('directions'),
            main: CapsuleButton(
              label: 'Directions',
              icon: Icons.near_me_rounded,
              onPressed: () => directionsTo(context, order),
            ),
            other: 'I am already there',
            onOther: onThere,
          ),
  );
}

/// The swipe comes with a nudge, as nobody looks at the phone while parking.
class _Arrived extends StatefulWidget {
  const _Arrived(this.onArrived);

  final Future<void> Function() onArrived;

  @override
  State<_Arrived> createState() => _ArrivedState();
}

class _ArrivedState extends State<_Arrived> {
  @override
  void initState() {
    super.initState();
    Haptics.snap();
  }

  @override
  Widget build(BuildContext context) => SwipeToConfirm(
    label: context.roomy ? 'I have arrived' : 'Arrived',
    done: 'You are there',
    icon: Icons.door_front_door_rounded,
    onConfirmed: widget.onArrived,
  );
}

/// The main button and a quiet way around it, if there is one.
class _Pair extends StatelessWidget {
  const _Pair({super.key, required this.main, required this.other, required this.onOther});

  final Widget main;
  final String? other;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      main,
      if (other case final other?)
        TextButton(
          onPressed: onOther,
          child: Text(other, textAlign: TextAlign.center),
        ),
    ],
  );
}
