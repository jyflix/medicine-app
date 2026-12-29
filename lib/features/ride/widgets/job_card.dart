import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'figure_row.dart';
import 'job_facts.dart';
import 'job_strip.dart';

/// The delivery that is under way, as the one thing to go on with.
class JobCard extends ConsumerWidget {
  const JobCard(this.order, {super.key, this.withSteps = true, this.bare = false});

  final Order order;

  /// Whether it shows how far the job has come. Off while an offer below needs the room.
  final bool withSteps;

  /// Without a surface of its own, for as long as it is only just turning into this card.
  final bool bare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final now = ref.watch(clockProvider)();
    final step = JobStep.at(order);
    final (what, more) = order.nextThing(now);
    return Panel(
      color: bare ? Colors.transparent : pal.primary,
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
      onTap: () => context.push<void>(Paths.riderJob(order.id)).ignore(),
      label: '$what. $more. Open ${order.number}.',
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
                      const SizedBox(height: Gap.xs),
                      Text(more, style: context.text.titleMedium!.copyWith(color: pal.onPrimary)),
                    ],
                  ),
                ),
              ),
              if (context.roomy) ...[
                const SizedBox(width: Gap.m),
                IconWell(
                  Icons.arrow_forward_rounded,
                  size: 56,
                  color: pal.accent,
                  ink: pal.onAccent,
                ),
              ],
            ],
          ),
          Unfold(
            child: !withSteps
                ? null
                : Padding(
                    key: const ValueKey('steps'),
                    padding: const EdgeInsets.only(top: Gap.l),
                    child: JourneyStrip(order, step: step, onColor: 1),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Another job the rider took, waiting for its turn.
class JobRow extends StatelessWidget {
  const JobRow(this.order, {super.key, required this.now, this.bare = false});

  final Order order;
  final DateTime now;

  /// Without a surface of its own, for as long as it is only just turning into this row.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final later = order.isForLater(now);
    final (what, more) = order.nextThing(now);
    return Panel(
      color: bare ? Colors.transparent : null,
      padding: EdgeInsets.zero,
      child: PanelRow(
        icon: JobStep.at(order).icon,
        title: later ? slotLabel(order.slot, now) : what,
        subtitle: later || order.isCollected
            ? '${order.areaName}, ${distanceLabel(order.distanceKm)}'
            : more,
        onTap: () => context.push<void>(Paths.riderJob(order.id)).ignore(),
      ),
    );
  }
}

/// A bag that nobody took. It stays here until the shop has unpacked it, so that it does not
/// ride around until tomorrow.
class BackRow extends StatelessWidget {
  const BackRow(this.order, {super.key, this.bare = false});

  final Order order;

  /// Without a surface of its own, for as long as it is only just turning into this row.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      color: bare ? Colors.transparent : null,
      padding: EdgeInsets.zero,
      child: PanelRow(
        leading: !context.roomy
            ? null
            : IconWell(Icons.undo_rounded, color: pal.warnSoft, ink: pal.warn),
        title: 'Return ${order.number}',
        subtitle: order.isCold ? 'To the pharmacy, keep it cool' : 'To the pharmacy',
        onTap: () => context.push<void>(Paths.riderJob(order.id)).ignore(),
      ),
    );
  }
}

extension on Order {
  /// What to do now, and the one fact that goes with it.
  (String, String) nextThing(DateTime now) => switch (JobStep.at(this)) {
    JobStep.ride => (
      'Deliver to $customerFirstName',
      '${distanceLabel(kmLeft)}, ${minutesLeft(now)} min',
    ),
    JobStep.pay => ('Collect $dueAtDoor', 'From $customerFirstName'),
    JobStep.door => ('Enter delivery code', 'From $customerFirstName'),
    _ => ('Pick up $number', status == OrderStatus.packed ? 'Ready for pickup' : 'Being packed'),
  };
}
