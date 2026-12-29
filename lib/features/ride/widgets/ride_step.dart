import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show LocationPermission;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/brand.dart';
import '../../../core/kit.dart';
import '../../common/order_parts.dart';
import '../ride_tracker.dart';
import '../rides.dart';
import 'job_facts.dart';
import 'job_parts.dart';

/// On the road: whose door it is, where exactly, and what waits there.
class RideStep extends StatelessWidget {
  const RideStep(this.order, {super.key, this.place, this.isDemo = false});

  final Order order;

  /// See [StepTitle.place].
  final String? place;

  /// Whether the scooter on the map moves by itself, because there is no real one.
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final to = order.address;
    if (to == null) return const SizedBox();
    final person = to.recipient.isEmpty ? order.customer.name : to.recipient;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepTitle('Deliver to ${order.customerFirstName}', place: place),
        const SizedBox(height: Gap.s),
        Place(name: to.line1, lines: [to.line2], landmark: to.landmark),
        const SizedBox(height: Gap.page),
        JobActions(
          order: order,
          who: person,
          phone: order.doorPhone,
          onNavigate: () => directionsTo(context, order),
          onStreetView: () => Launch.streetView(context, to.at).ignore(),
        ),
        const SizedBox(height: Gap.xl),
        if (order.customerNote.isNotEmpty) ...[
          NoteCard(order.customerNote),
          const SizedBox(height: Gap.m),
        ],
        PanelGroup(
          children: [
            PanelRow(
              icon: order.dueAtDoor.isZero ? Icons.check_circle_rounded : order.payMethod.icon,
              title: order.moneyAtDoor,
              subtitle: order.changeToBring.isPositive ? 'Pays with ${order.payWith}' : null,
            ),
            PanelRow(icon: Icons.person_rounded, title: person),
            PanelRow(icon: Icons.shopping_bag_rounded, title: order.load, value: order.number),
            if (order.isCold) const KeepCool(),
            if (isDemo)
              const PanelRow(
                icon: Icons.play_arrow_rounded,
                title: 'Demo ride',
                subtitle: 'Moves by itself',
              ),
          ],
        ),
      ],
    );
  }
}

/// What happens to the rider's location, before the phone asks its own question. Google Play wants
/// to read here what it is for, and that it goes on while the app is closed or not in use.
class ShareAsk extends StatelessWidget {
  const ShareAsk(this.share, {super.key, required this.name});

  final RideShare share;

  /// Who wants to see the rider coming.
  final String name;

  @override
  Widget build(BuildContext context) {
    final (title, why) = switch (share) {
      RideShare.noLocation => (
        'Turn on location',
        'The location of your phone is off, so $name cannot follow you on the map.',
      ),
      RideShare.blocked => (
        'Allow location',
        '$appName may not see your location, so $name cannot follow you on the map. Allow it in '
            'the settings of your phone.',
      ),
      _ => (
        'Share your location',
        '$appName collects your location so that $name and the pharmacy can follow this delivery '
            'on the map, even when the app is closed or not in use. It stops when you arrive.',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Gap.m),
        const Center(child: Spot(SpotKind.map, size: 180)),
        const SizedBox(height: Gap.xl),
        StepTitle(title),
        const SizedBox(height: Gap.s),
        Text(why, style: context.text.bodyLarge),
      ],
    );
  }
}

/// The one thing to press on the road: first a way for the customer to follow, then the swipe
/// for the arrival.
class RideDock extends ConsumerWidget {
  const RideDock({
    super.key,
    required this.share,
    required this.isNear,
    required this.onSkip,
    required this.onArrived,
  });

  /// What there still is to ask. Nothing unless [RideShare.needsHelp].
  final RideShare share;

  /// Whether the door is in sight.
  final bool isNear;
  final VoidCallback onSkip;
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
    child: !share.needsHelp
        ? _Arrived(isNear: isNear, onArrived: onArrived)
        : Column(
            key: ValueKey(share),
            mainAxisSize: MainAxisSize.min,
            spacing: Gap.s,
            children: [
              CapsuleButton(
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
              if (share != RideShare.ask || defaultTargetPlatform != TargetPlatform.iOS)
                CapsuleButton(label: 'Not now', tone: ButtonTone.soft, onPressed: onSkip),
            ],
          ),
  );
}

/// The swipe comes with a nudge once the door is in sight, as nobody looks at the phone while
/// parking.
class _Arrived extends StatefulWidget {
  const _Arrived({required this.isNear, required this.onArrived});

  final bool isNear;
  final Future<void> Function() onArrived;

  @override
  State<_Arrived> createState() => _ArrivedState();
}

class _ArrivedState extends State<_Arrived> {
  @override
  void didUpdateWidget(_Arrived old) {
    super.didUpdateWidget(old);
    if (widget.isNear && !old.isNear) Haptics.snap();
  }

  @override
  Widget build(BuildContext context) => SwipeToConfirm(
    label: 'Swipe on arrival',
    done: 'Arrived',
    icon: Icons.door_front_door_rounded,
    onConfirmed: widget.onArrived,
  );
}
