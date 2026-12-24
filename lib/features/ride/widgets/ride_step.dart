import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../ride_tracker.dart';
import '../rides.dart';
import 'glance.dart';
import 'job_parts.dart';
import 'offer_card.dart';

/// On the road: how far, how long, and where exactly.
class RideStep extends ConsumerWidget {
  const RideStep(this.order, {super.key, required this.share, required this.arriving});

  final Order order;
  final RideShare share;

  /// The button for directions had to make room, so the map offers them.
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Unfold(
                child: share.needsHelp ? _ShareAsk(share, name: order.customerFirstName) : null,
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(to.line1, style: context.text.headlineLarge),
                    if (to.line2.isNotEmpty)
                      Text(to.line2, style: context.text.titleLarge!.copyWith(height: 1.35)),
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
                          order.dueAtDoor.isZero
                              ? Icons.check_circle_rounded
                              : Icons.payments_rounded,
                          order.moneyAtDoor,
                        ),
                      ],
                    ),
                    const SizedBox(height: Gap.l),
                    ReachRow(order: order, who: person, phone: order.doorPhone),
                  ],
                ),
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

/// Why it helps when customers can see the scooter, before the phone asks its own question.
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
        'Pillion may not see your location',
        'Allow it in the settings of your phone, and $name can watch you come closer.',
      ),
      _ => (
        'Let $name see you coming',
        'The map shows your position only while you carry this order. It stops when you arrive.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.l),
      child: Panel(
        color: context.pal.soft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.share_location_rounded, size: 28, color: context.pal.onSoft),
            const SizedBox(width: Gap.m),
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
                _ => 'Share my position',
              },
              icon: Icons.share_location_rounded,
              onPressed: () => share == RideShare.blocked
                  ? Launch.settings(context)
                  : ref.read(rideTrackerProvider.notifier).allow(),
              celebrate: false,
            ),
            other: 'Not now',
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
    label: 'I have arrived',
    done: 'You are there',
    icon: Icons.door_front_door_rounded,
    onConfirmed: widget.onArrived,
  );
}

/// The main button and a quiet way around it.
class _Pair extends StatelessWidget {
  const _Pair({super.key, required this.main, required this.other, required this.onOther});

  final Widget main;
  final String other;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      main,
      TextButton(onPressed: onOther, child: Text(other)),
    ],
  );
}
