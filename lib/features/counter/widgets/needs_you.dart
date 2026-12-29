import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/order_steps.dart';
import '../../staff/prescriptions.dart';
import '../../staff/riders_here.dart';
import '../../staff/unpack_bag.dart';
import 'folding_grid.dart';
import 'folding_group.dart';
import 'wait_ring.dart';
import 'work_tile.dart';

/// Questions for the pharmacist that nobody has answered yet, each with since when somebody waits.
/// The one who has waited longest comes first.
final questionsProvider = Provider.autoDispose<List<(ChatThread, DateTime)>>((ref) {
  DateTime asked(ChatThread t) {
    // What came after the last answer.
    final news = t.messages.reversed.takeWhile((m) => m.senderId == t.customerId);
    return news.lastOrNull?.at ?? t.updatedAt;
  }

  return [
    for (final t in ref.watch(threadsProvider))
      if (t.isForPharmacist && t.status == TicketStatus.open) (t, asked(t)),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
});

/// Everything that waits for a person at the counter, the most pressing on top: a rider who stands
/// there, then new orders, then the rest as tiles. Each is one tap away from the place where it
/// gets done, and goes once it is.
class NeedsYou extends ConsumerWidget {
  const NeedsYou(this.waiting, {super.key, required this.now});

  final Waiting waiting;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:fresh, :rx, :pack, :bags, :cash) = waiting;
    final questions = ref.watch(questionsProvider), back = ref.watch(comingBackProvider);
    void open(String path) => context.push<void>(path).ignore();

    /// One thing opens itself. Several open the list they are in.
    void toOrders(List<Order> orders, Stage stage) {
      if (orders.length == 1) {
        open(Paths.shopOrder(orders.first.id));
      } else {
        ref.read(stageProvider.notifier).show(stage);
        context.go(Paths.shopOrders);
      }
    }

    final tiles = [
      if (rx.isNotEmpty)
        WorkTile(
          key: const ValueKey('rx'),
          art: const Spot(SpotKind.prescription, size: WorkTile.artSize),
          label: 'Prescriptions',
          count: rx.length,
          onTap: () => rx.length == 1
              ? openPrescription(context, rx.first.id)
              : open(Paths.shopPrescriptions),
        ),
      if (questions.isNotEmpty)
        WorkTile(
          key: const ValueKey('questions'),
          art: const Spot(SpotKind.messages, size: WorkTile.artSize),
          label: 'Questions',
          count: questions.length,
          onTap: () => open(Paths.chat(questions.first.$1.id)),
        ),
      if (pack.isNotEmpty)
        WorkTile(
          key: const ValueKey('pack'),
          art: const Spot(SpotKind.basket, size: WorkTile.artSize),
          label: 'To pack',
          count: pack.length,
          onTap: () => toOrders(pack, Stage.packing),
        ),
      if (back.isNotEmpty)
        WorkTile(
          key: const ValueKey('back'),
          art: const Spot(SpotKind.orders, size: WorkTile.artSize),
          label: 'Returns',
          count: back.length,
          onTap: () => open(Paths.shopOrder(back.first.id)),
        ),
      if (bags.isNotEmpty)
        WorkTile(
          key: const ValueKey('bags'),
          art: const Scooter(size: WorkTile.artSize, rider: false),
          label: 'Waiting for rider',
          count: bags.length,
          onTap: () => toOrders(bags, Stage.packing),
        ),
      if (cash.isNotEmpty)
        WorkTile(
          key: const ValueKey('cash'),
          art: const Spot(SpotKind.wallet, size: WorkTile.artSize),
          label: 'Cash to collect',
          amount: Money.sum(cash.map((b) => b.cash)),
          onTap: () => open(Paths.shopRiders),
        ),
    ];
    final work = [
      for (final here in RidersHere.others(context, ref))
        _RiderCard(
          key: ValueKey('here ${here.rider.id}'),
          here,
          onTap: () => open(Paths.shopOrder(here.next.id)),
        ),
      if (fresh.isNotEmpty)
        _NewOrders(
          key: const ValueKey('fresh'),
          count: fresh.length,
          since: fresh.first.createdAt,
          now: now,
          onTap: () => toOrders(fresh, Stage.fresh),
        ),
      if (tiles.isNotEmpty)
        FoldingGrid(key: const ValueKey('tiles'), height: WorkTile.heightOf(context), tiles: tiles),
    ];
    return Unfold(
      child: work.isEmpty
          ? const Panel(
              key: ValueKey('nothing'),
              child: EmptyState(art: Spot(SpotKind.allDone, size: 128), title: 'All caught up'),
            )
          : FoldingColumn(key: const ValueKey('work'), children: work),
    );
  }
}

/// New orders, in the colour of the shop, with a ring that empties while the first customer waits
/// for a yes.
class _NewOrders extends StatelessWidget {
  const _NewOrders({
    super.key,
    required this.count,
    required this.since,
    required this.now,
    required this.onTap,
  });

  final int count;
  final DateTime since;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, title = count == 1 ? 'New order' : 'New orders';
    final waits = now.difference(since).inMinutes < 1
        ? 'Just now'
        : 'Waiting ${spanLabel(now.difference(since))}';
    return Panel(
      color: pal.primary,
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      label: '$count, $title, $waits',
      child: Row(
        children: [
          WaitRing(
            since: since,
            size: 54,
            onDisc: true,
            child: MediaQuery.withNoTextScaling(
              child: RollingNumber(
                value: count,
                style: numberStyle(24, color: pal.ink),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleLarge!.copyWith(color: pal.onPrimary)),
                Text(
                  waits,
                  style: context.text.bodySmall!.copyWith(
                    color: pal.onPrimary.withValues(alpha: 0.82),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          DecoratedBox(
            decoration: BoxDecoration(
              color: pal.onPrimary.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: 40,
              child: Icon(Icons.arrow_forward_rounded, size: 22, color: pal.onPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// A rider at the counter, with the code they wait to hear for the bag that can go with them.
class _RiderCard extends StatelessWidget {
  const _RiderCard(this.here, {super.key, required this.onTap});

  final RiderHere here;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, title = isHere(here.name);
    final order = here.isReady ? here.next.number : '${here.next.number}, not packed yet';
    final code = here.isReady ? here.next.pickupCode : null;
    return Panel(
      color: pal.accent,
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      label: [title, order, if (code != null) 'the code is ${code.split('').join(' ')}'].join(', '),
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: pal.surface, shape: BoxShape.circle),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Avatar(name: here.rider.name, tint: tintOf(here.rider.id), size: 46),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWords(
                  child: Text(
                    title,
                    style: context.text.titleMedium!.copyWith(color: pal.onAccent),
                  ),
                ),
                Text(
                  order,
                  style: context.text.bodySmall!.copyWith(
                    color: pal.onAccent.withValues(alpha: 0.82),
                  ),
                ),
              ],
            ),
          ),
          if (code != null) ...[
            const SizedBox(width: Gap.m),
            DecoratedBox(
              decoration: ShapeDecoration(color: pal.surface, shape: const StadiumBorder()),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
                child: MediaQuery.withNoTextScaling(
                  child: Text(
                    code,
                    style: numberStyle(22, color: pal.ink).copyWith(letterSpacing: 2),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
