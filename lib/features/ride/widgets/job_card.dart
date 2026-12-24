import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'figure_row.dart';
import 'job_strip.dart';
import 'offer_card.dart';

/// The delivery that is under way, as the one thing to go on with.
class JobCard extends ConsumerWidget {
  const JobCard(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final now = ref.watch(clockProvider)();
    final step = JobStep.at(order);
    final (what, more) = order.nextThing(now);
    return Panel(
      color: pal.primary,
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
      onTap: () => context.push<void>(Paths.riderJob(order.id)).ignore(),
      label: '$what. $more. Go on with ${order.number}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Swap(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    key: ValueKey(step),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Headline(
                        what,
                        maxLines: 3,
                        style: context.text.headlineLarge!.copyWith(color: pal.onPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(more, style: context.text.titleMedium!.copyWith(color: pal.onPrimary)),
                    ],
                  ),
                ),
              ),
              if (context.hasRoom) ...[
                const SizedBox(width: Gap.m),
                IconWell(
                  Icons.arrow_forward_rounded,
                  size: 64,
                  color: pal.accent,
                  ink: pal.onAccent,
                ),
              ],
            ],
          ),
          const SizedBox(height: Gap.l),
          JobStrip(steps: JobStep.of(order), step: step, onColor: true),
        ],
      ),
    );
  }
}

/// Another job the rider took, waiting for its turn.
class JobRow extends StatelessWidget {
  const JobRow(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (what, _) = order.nextThing(now);
    return PanelRow(
      icon: JobStep.at(order).icon,
      title: order.isForLater(now) ? slotLabel(order.slot, now) : what,
      subtitle: '${order.number}, ${order.areaName}, ${distanceLabel(order.distanceKm)}',
      onTap: () => context.push<void>(Paths.riderJob(order.id)).ignore(),
    );
  }
}

extension on Order {
  /// What to do now, and the one fact that goes with it.
  (String, String) nextThing(DateTime now) => switch (JobStep.at(this)) {
    JobStep.ride => (
      'Ride to $customerFirstName',
      '${distanceLabel(kmLeft)}, ${minutesLeft(now)} min',
    ),
    JobStep.pay => ('Collect $dueAtDoor', 'At the door of $customerFirstName'),
    JobStep.door => ('Enter the door code', '$customerFirstName has it'),
    _ => (
      'Collect $number',
      status == OrderStatus.packed ? 'Ready at the counter' : 'The shop is packing it',
    ),
  };
}
