import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'job_done.dart';
import 'job_parts.dart';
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
    // Two bags for one house are two jobs behind one door.
    final here = next?.customer.id == order.customer.id && next?.address?.id == order.address?.id;
    return AppPage(
      title: 'Delivered',
      subtitle: order.number,
      onBack: () => leaveJob(context),
      hero: JobDone(order),
      slivers: const [],
      bottom: next == null
          ? CapsuleButton(label: 'Done', onPressed: () => leaveJob(context))
          : CapsuleButton(
              label: !next.isCollected
                  ? 'Next: collect ${next.number}'
                  : here
                  ? 'Next: the other bag'
                  : 'Next: ride to ${next.customerFirstName}',
              icon: Icons.arrow_forward_rounded,
              onPressed: () => context.pushReplacement(Paths.riderJob(next.id)),
            ),
    );
  }
}

/// Something in the bag was recalled while the rider had it with them.
class JobCalledBack extends ConsumerWidget {
  const JobCalledBack(this.order, {super.key, required this.onBringBack});

  final Order order;
  final Future<void> Function() onBringBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, shop = ref.row(Col.settings, 'shop');
    final what = shortList([
      for (final l in order.lines)
        if (l.hasRecalled) l.name,
    ]);
    return AppPage(
      title: 'Do not hand it over',
      subtitle: '${order.number}, ${count(order.units, 'item')}',
      bottom: CapsuleButton(
        label: 'Bring it back',
        icon: Icons.undo_rounded,
        onPressed: onBringBack,
      ),
      children: [
        Panel(
          color: pal.badSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.report_rounded, size: 40, color: pal.bad),
              const SizedBox(height: Gap.m),
              Text('The shop needs this bag back', style: context.text.headlineMedium),
              const SizedBox(height: Gap.xs),
              Text(
                'The $what in it was recalled. Bring back the whole bag. You are still paid '
                '${order.riderPay} for the trip.',
                style: context.text.bodyLarge,
              ),
            ],
          ),
        ),
        if (shop != null) Reach(order: order, who: shop.name, phone: shop.phone),
      ],
    );
  }
}

/// Nobody could take it, so the bag goes back to the pharmacy. As soon as they have unpacked it
/// there the scooter stops, and the rider is done with it.
class JobReturned extends ConsumerStatefulWidget {
  const JobReturned(this.order, {super.key});

  final Order order;

  @override
  ConsumerState<JobReturned> createState() => _JobReturnedState();
}

class _JobReturnedState extends ConsumerState<JobReturned> {
  /// Whether this page has shown the way back. Later it is a trip like any other.
  late final bool _cameBack = widget.order.comingBack;

  @override
  Widget build(BuildContext context) {
    final order = widget.order, shop = ref.row(Col.settings, 'shop');
    if (shop == null || !_cameBack) return JobPast(order);
    final height = (MediaQuery.sizeOf(context).height * 0.28).clamp(170.0, 300.0);
    final back = !order.comingBack;
    return AppPage(
      title: back ? 'Thank you, all here' : 'Bring it back',
      subtitle: '${order.number}, ${count(order.units, 'item')}',
      hero: RideScene(
        height: height,
        speed: back ? 0 : 1,
        label: back ? 'Back at the pharmacy' : 'On the way back to the pharmacy',
      ),
      bottom: back
          ? CapsuleButton(label: 'Done', onPressed: () => leaveJob(context))
          : CapsuleButton(
              label: context.roomy ? 'Directions to the pharmacy' : 'Directions',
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
              Text(
                shop.name,
                style: context.roomy ? context.text.headlineMedium : context.text.titleLarge,
              ),
              const SizedBox(height: 2),
              Text(shop.addressLine, style: context.text.bodyLarge),
              const SizedBox(height: Gap.l),
              Swap(
                alignment: Alignment.centerLeft,
                waits: true,
                child: back
                    ? JobFact(
                        Icons.check_circle_rounded,
                        'They have the bag and have unpacked it',
                        key: const ValueKey('back'),
                        ink: context.pal.good,
                      )
                    : const JobFact(
                        Icons.inventory_2_rounded,
                        'Give the closed bag to the shopkeeper',
                        key: ValueKey('bring'),
                      ),
              ),
              const SizedBox(height: Gap.s),
              if (order.isCold && !back) ...[const KeepCool(), const SizedBox(height: Gap.s)],
              JobFact(Icons.payments_rounded, 'You are paid ${order.earned} for the trip'),
            ],
          ),
        ),
        Unfold(
          child: back
              ? null
              : CapsuleButton(
                  key: const ValueKey('call'),
                  label: 'Call the pharmacy',
                  icon: Icons.call_rounded,
                  tone: ButtonTone.soft,
                  onPressed: () => Launch.call(context, shop.phone).ignore(),
                ),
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
      children: [Panel(child: TripSummary(order))],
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
  const JobOffer(this.order, {super.key, required this.onTake});

  final Order order;
  final Future<void> Function() onTake;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, now = ref.watch(clockProvider)();
    final online = ref.watch(onlineProvider);
    return AppPage(
      title: 'Job on offer',
      subtitle: '${distanceLabel(order.distanceKm)} to ${order.areaName}',
      bottom: online
          ? SwipeToConfirm(label: 'Take it', done: 'It is yours', onConfirmed: onTake)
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
