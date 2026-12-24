import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'job_done.dart';
import 'offer_card.dart';
import 'route_sketch.dart';
import 'trip_summary.dart';

/// What the page of a job says before it is the rider's and after it is over.

/// Back to wherever the job was opened from.
void leaveJob(BuildContext context) =>
    context.canPop() ? context.pop() : context.go(Paths.riderHome);

/// Delivered, just now.
class JobFinished extends ConsumerWidget {
  const JobFinished(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final next = ref.watch(jobsProvider).where((o) => !o.isForLater(now)).firstOrNull;
    return AppPage(
      title: 'Delivered',
      subtitle: order.number,
      onBack: () => leaveJob(context),
      hero: JobDone(order),
      slivers: const [],
      bottom: next == null
          ? CapsuleButton(label: 'Done', onPressed: () => leaveJob(context))
          : CapsuleButton(
              label: next.isCollected
                  ? 'Next: ride to ${next.customerFirstName}'
                  : 'Next: collect ${next.number}',
              icon: Icons.arrow_forward_rounded,
              onPressed: () => context.pushReplacement(Paths.riderJob(next.id)),
            ),
    );
  }
}

/// Nobody could take it, so the bag goes back to the pharmacy.
class JobReturned extends ConsumerWidget {
  const JobReturned(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)(), shop = ref.row(Col.settings, 'shop');
    // By tomorrow the bag has long been back on the shelf.
    if (shop == null || dayOf(order.endedAt) != dayOf(now)) return JobPast(order);
    final height = (MediaQuery.sizeOf(context).height * 0.28).clamp(170.0, 300.0);
    return AppPage(
      title: 'Bring it back',
      subtitle: '${order.number}, ${count(order.units, 'item')}',
      hero: RideScene(height: height, speed: 1, label: 'On the way back to the pharmacy'),
      bottom: CapsuleButton(
        label: 'Directions to the pharmacy',
        icon: Icons.near_me_rounded,
        onPressed: () => Launch.directions(
          context,
          shop.at,
          name: shop.name,
          address: shop.addressLine,
          twoWheeler: true,
        ).ignore(),
      ),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(shop.name, style: context.text.headlineMedium),
              const SizedBox(height: 2),
              Text(shop.addressLine, style: context.text.bodyLarge),
              const SizedBox(height: Gap.l),
              const JobFact(Icons.inventory_2_rounded, 'Give the closed bag to the shopkeeper'),
              const SizedBox(height: Gap.s),
              JobFact(Icons.payments_rounded, 'You are paid ${order.earned} for the trip'),
            ],
          ),
        ),
        CapsuleButton(
          label: 'Call the pharmacy',
          icon: Icons.call_rounded,
          tone: ButtonTone.soft,
          onPressed: () => Launch.call(context, shop.phone).ignore(),
        ),
      ],
    );
  }
}

/// A trip that ended some time ago, or was cancelled before it began.
class JobPast extends ConsumerWidget {
  const JobPast(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    if (order.status == OrderStatus.cancelled) {
      return AppPage(
        title: order.number,
        children: [
          EmptyState(
            art: const Spot(SpotKind.basket),
            title: 'This order was cancelled',
            body: 'You do not have to collect anything.',
            action: 'Back to Drive',
            onAction: () => context.go(Paths.riderHome),
          ),
        ],
      );
    }
    return AppPage(
      title: 'Trip ${order.number}',
      subtitle: dayTimeLabel(order.endedAt, now),
      children: [TripSummary(order, now: now)],
    );
  }
}

/// A job somebody else has, or that never was.
class JobGone extends StatelessWidget {
  const JobGone({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Delivery',
    children: [
      EmptyState(
        art: const Spot(SpotKind.map),
        title: 'This job is no longer yours',
        body: 'The pharmacy gave it to somebody else or closed it. There is nothing left to do.',
        action: 'Back to Drive',
        onAction: () => context.go(Paths.riderHome),
      ),
    ],
  );
}

/// A job that is still up for grabs, opened from a message.
class JobOffer extends ConsumerWidget {
  const JobOffer(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, now = ref.watch(clockProvider)();
    final online = ref.watch(onlineProvider);
    return AppPage(
      title: 'Job on offer',
      subtitle: '${distanceLabel(order.distanceKm)} to ${order.areaName}',
      bottom: online
          ? SwipeToConfirm(
              label: 'Take it',
              done: 'It is yours',
              onConfirmed: () => ref.read(apiProvider).takeJob(order.id),
            )
          : CapsuleButton(
              label: 'Go online to take it',
              icon: Icons.power_settings_new_rounded,
              onPressed: () => ref.read(apiProvider).setOnline(true),
            ),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('You earn', style: context.text.titleMedium!.copyWith(color: pal.muted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('${order.pay}', style: numberStyle(56, color: pal.ink)),
              ),
              if (order.bill.tip.isPositive)
                Text(
                  'with ${order.bill.tip} tip',
                  style: context.text.titleMedium!.copyWith(color: pal.good),
                ),
              const SizedBox(height: Gap.l),
              RouteSketch(km: order.distanceKm, area: order.areaName),
              const SizedBox(height: Gap.l),
              JobFacts(order, now: now),
            ],
          ),
        ),
      ],
    );
  }
}
