import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'job_done.dart';
import 'job_facts.dart';
import 'job_parts.dart';
import 'offer_card.dart';
import 'trip_map.dart';
import 'trip_summary.dart';

// What the page of a job says before it is the rider's and after it is over.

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
      onBack: () => leaveJob(context),
      hero: JobDone(order),
      slivers: const [],
      bottom: next == null
          ? CapsuleButton(label: 'Done', onPressed: () => leaveJob(context))
          : CapsuleButton(
              label: !next.isCollected
                  ? 'Pick up ${next.number}'
                  : here
                  ? 'Next bag'
                  : 'Deliver to ${next.customerFirstName}',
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
      title: 'Do not deliver',
      bottom: CapsuleButton(
        label: 'Return to pharmacy',
        icon: Icons.undo_rounded,
        onPressed: onBringBack,
      ),
      children: [
        Panel(
          color: pal.badSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.report_rounded, size: 44, color: pal.bad),
              const SizedBox(height: Gap.m),
              Text('Medicine recalled', style: context.text.headlineMedium),
              const SizedBox(height: Gap.xs),
              Text(what, style: context.text.titleMedium),
              const SizedBox(height: Gap.m),
              Text(
                'Return the whole bag.\nYou still earn ${order.riderPay}.',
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
      title: back ? 'Returned' : 'Return to pharmacy',
      hero: RideScene(
        height: height,
        speed: back ? 0 : 1,
        label: back ? 'Back at the pharmacy' : 'On the way back to the pharmacy',
      ),
      bottom: back
          ? CapsuleButton(label: 'Done', onPressed: () => leaveJob(context))
          : CapsuleButton(
              label: 'Navigate',
              icon: Icons.navigation_rounded,
              onPressed: () => directionsToShop(context, shop),
            ),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Place(name: shop.name, lines: shop.addressLines),
              const SizedBox(height: Gap.l),
              Swap(
                alignment: Alignment.centerLeft,
                waits: true,
                child: back
                    ? JobFact(
                        Icons.check_circle_rounded,
                        'Received by pharmacy',
                        key: const ValueKey('back'),
                        ink: context.pal.good,
                      )
                    : JobFact(
                        Icons.inventory_2_rounded,
                        'Do not open ${order.number}',
                        key: const ValueKey('bring'),
                      ),
              ),
              if (order.isCold && !back) ...const [
                SizedBox(height: Gap.m),
                JobFact(Icons.ac_unit_rounded, 'Keep cool'),
              ],
              const SizedBox(height: Gap.m),
              JobFact(Icons.payments_rounded, 'You earn ${order.earned}'),
            ],
          ),
        ),
        Unfold(
          child: back
              ? null
              : CapsuleButton(
                  key: const ValueKey('call'),
                  label: 'Call pharmacy',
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
            title: 'Order cancelled',
            body: 'Nothing to pick up',
            action: 'Back to Home',
            onAction: () => context.go(Paths.riderHome),
          ),
        ],
      );
    }
    return AppPage(
      title: 'Trip',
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
        title: 'Order not available',
        body: 'Another rider may have it',
        action: 'Back to Home',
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
    final now = ref.watch(clockProvider)(), online = ref.watch(onlineProvider);
    return AppPage(
      title: 'New order',
      bottom: online
          ? SwipeToConfirm(label: 'Swipe to accept', done: 'Accepted', onConfirmed: onTake)
          : CapsuleButton(
              label: 'Go online to accept',
              icon: Icons.power_settings_new_rounded,
              onPressed: () => ref.read(apiProvider).setOnline(true),
            ),
      children: [
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.l)),
                child: TripMap(order, height: 220),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OfferPay(
                      order,
                      size: 48,
                      onPass: !online
                          ? null
                          : () {
                              declineOffer(context, ref, order.id);
                              leaveJob(context);
                            },
                    ),
                    const SizedBox(height: Gap.xl),
                    OfferStops(order, now: now),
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
