import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/brand.dart';
import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/large_text.dart';
import '../../staff/order_steps.dart';
import '../../staff/prescriptions.dart';
import '../../staff/riders_here.dart';
import '../../staff/ring_row.dart';
import '../../staff/unpack_bag.dart';
import 'folding_group.dart';
import 'wait_ring.dart';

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

/// Everything that waits for a person at the counter, the most pressing on top. Each line is
/// one tap away from the place where it gets done, and folds up once it is.
class NeedsYou extends ConsumerWidget {
  const NeedsYou(this.waiting, {super.key, required this.now});

  final Waiting waiting;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:fresh, :rx, :pack, :bags, :cash) = waiting;
    final questions = ref.watch(questionsProvider);

    /// One thing opens itself. Several open the list they are in.
    void toOrders(List<Order> orders, Stage stage) {
      if (orders.length == 1) {
        context.push<void>(Paths.shopOrder(orders.first.id)).ignore();
      } else {
        ref.read(stageProvider.notifier).show(stage);
        context.go(Paths.shopOrders);
      }
    }

    final lines = [
      for (final here in RidersHere.others(context, ref))
        _Line(
          key: ValueKey('here ${here.rider.id}'),
          badge: Avatar(name: here.rider.name, tint: tintOf(here.rider.id), size: 56),
          title: '${here.name} is here',
          text: [
            'For ${here.next.number}',
            if (now.difference(here.since).inMinutes > 0) spanLabel(now.difference(here.since)),
            if (!here.isReady) 'not packed yet',
          ].join(', '),
          code: here.isReady ? here.next.pickupCode : null,
          onTap: () => context.push<void>(Paths.shopOrder(here.next.id)).ignore(),
        ),
      if (fresh.isNotEmpty)
        _Line(
          key: const ValueKey('fresh'),
          count: fresh.length,
          since: fresh.first.createdAt,
          title: fresh.length == 1 ? 'New order' : 'New orders',
          text: '${customerOf(fresh.first)} has waited ${_waited(fresh.first.createdAt)}',
          onTap: () => toOrders(fresh, Stage.fresh),
        ),
      if (rx.isNotEmpty)
        _Line(
          key: const ValueKey('rx'),
          count: rx.length,
          title: rx.length == 1 ? 'Prescription to check' : 'Prescriptions to check',
          text:
              '${rx.first.patientName}, '
              '${midSentence(agoLabel(ref.watch(rxWaitsSinceProvider(rx.first.id)) ?? rx.first.createdAt, now))}',
          onTap: () => rx.length == 1
              ? openPrescription(context, rx.first.id)
              : context.push<void>(Paths.shopPrescriptions).ignore(),
        ),
      if (questions.isNotEmpty)
        _Line(
          key: const ValueKey('questions'),
          count: questions.length,
          title: questions.length == 1 ? 'Question' : 'Questions',
          text:
              '${questions.first.$1.customerName.split(' ').first} has waited '
              '${_waited(questions.first.$2)}',
          onTap: () => context.push<void>(Paths.chat(questions.first.$1.id)).ignore(),
        ),
      if (pack.isNotEmpty)
        _Line(
          key: const ValueKey('pack'),
          count: pack.length,
          title: pack.length == 1 ? 'Order to pack' : 'Orders to pack',
          text:
              '${customerOf(pack.first)}, ${pack.first.packedCount} of '
              '${pack.first.lines.length} in the bag',
          onTap: () => toOrders(pack, Stage.packing),
        ),
      for (final o in ref.watch(comingBackProvider))
        _Line(
          key: ValueKey('back ${o.id}'),
          badge: const IconWell(Icons.keyboard_return_rounded, size: 56),
          title: 'Bag to unpack',
          text: '${bringsBackWords(o)}, ${o.number}',
          onTap: () => context.push<void>(Paths.shopOrder(o.id)).ignore(),
        ),
      if (bags.isNotEmpty)
        _Line(
          key: const ValueKey('bags'),
          count: bags.length,
          title: bags.length == 1 ? 'Bag waiting for a rider' : 'Bags waiting for a rider',
          text:
              '${customerOf(bags.first)}, packed '
              '${midSentence(agoLabel(bags.first.timeOf(OrderStatus.packed) ?? bags.first.updatedAt, now))}',
          onTap: () => toOrders(bags, Stage.packing),
        ),
      if (cash.isNotEmpty)
        _Line(
          key: const ValueKey('cash'),
          count: cash.length,
          title: 'Cash to collect',
          text: joinWords([
            for (final b in cash.take(3)) b.rider.firstName,
            if (cash.length > 3) '${cash.length - 3} more',
          ]),
          value: Money.sum(cash.map((b) => b.cash)),
          onTap: () => context.push<void>(Paths.shopRiders).ignore(),
        ),
    ];
    return Unfold(
      child: lines.isEmpty
          ? Panel(
              key: const ValueKey('nothing'),
              child: EmptyState(
                art: const Spot(SpotKind.allDone, size: 128),
                title: 'All caught up',
                body: ref.watch(willRingProvider)
                    ? 'Your phone rings for new orders while $appName is open.'
                    : 'New orders appear here by themselves.',
              ),
            )
          : FoldingGroup(key: const ValueKey('lines'), rows: lines),
    );
  }

  String _waited(DateTime since) => spanLabel(now.difference(since));
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    this.count = 1,
    this.badge,
    required this.title,
    required this.text,
    required this.onTap,
    this.since,
    this.value,
    this.code,
  });

  final int count;

  /// Stands in the place of the [count].
  final Widget? badge;
  final String title;
  final String text;
  final VoidCallback onTap;

  /// Draws a ring that empties while a customer waits for an answer.
  final DateTime? since;

  /// An amount of money at the end of the line.
  final Money? value;

  /// The digits that somebody waits to hear.
  final String? code;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final number = MediaQuery.withNoTextScaling(
      child: RollingNumber(
        value: count,
        style: numberStyle(23, color: since == null ? pal.onSoft : pal.ink),
      ),
    );
    final badge = this.badge != null
        ? this.badge!
        : since == null
        ? DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: pal.soft),
            child: SizedBox.square(dimension: 56, child: Center(child: number)),
          )
        : WaitRing(since: since!, size: 56, child: number);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WholeWords(child: Text(title, style: context.text.titleMedium)),
        const SizedBox(height: 1),
        WholeWords(child: Text(text, style: context.text.bodySmall)),
      ],
    );
    final end = switch ((value, code)) {
      (final value?, _) => RollingMoney(
        value: value,
        style: numberStyle(17, color: pal.ink),
      ),
      (_, final code?) => MediaQuery.withNoTextScaling(
        child: Text(code, style: numberStyle(22, color: pal.ink).copyWith(letterSpacing: 2)),
      ),
      _ => null,
    };
    final more = Icon(Icons.chevron_right_rounded, color: pal.muted);

    return Pressable(
      onTap: onTap,
      depth: 0.985,
      label: [
        if (this.badge == null) '$count',
        title,
        text,
        ?value?.format(),
        if (code != null) 'the code is ${code!.split('').join(' ')}',
      ].join(', '),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: isLargeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [badge, const Spacer(), more]),
                  const SizedBox(height: Gap.s),
                  words,
                  ?end,
                ],
              )
            : Row(
                children: [
                  badge,
                  const SizedBox(width: 16),
                  Expanded(child: words),
                  if (end != null) ...[const SizedBox(width: 12), end],
                  const SizedBox(width: 4),
                  more,
                ],
              ),
      ),
    );
  }
}
