import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../orders.dart';
import 'order_sheets.dart';
import 'wait_ring.dart';

/// Everything that waits for a person at the counter, the most pressing on top. Each line is
/// one tap away from the place where it gets done, and folds up once it is.
class NeedsYou extends ConsumerWidget {
  const NeedsYou({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = waitingAt(
      now,
      orders: ref.watch(openOrdersProvider),
      prescriptions: ref.watch(prescriptionsProvider),
      riders: ref.watch(riderBooksProvider),
    );
    final (:fresh, :rx, :pack, :bags, :cash) = waiting;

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
          text: '${rx.first.patientName}, ${midway(agoLabel(rx.first.createdAt, now))}',
          onTap: () => context
              .push<void>(
                rx.length == 1 ? Paths.shopPrescription(rx.first.id) : Paths.shopPrescriptions,
              )
              .ignore(),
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
      if (bags.isNotEmpty)
        _Line(
          key: const ValueKey('bags'),
          count: bags.length,
          title: bags.length == 1 ? 'Bag waiting for a rider' : 'Bags waiting for a rider',
          text:
              '${customerOf(bags.first)}, packed '
              '${midway(agoLabel(bags.first.timeOf(OrderStatus.packed) ?? bags.first.updatedAt, now))}',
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
          ? const Panel(
              key: ValueKey('nothing'),
              child: EmptyState(
                art: Spot(SpotKind.allDone, size: 128),
                title: 'All caught up',
                body: 'The bell rings when something needs you.',
              ),
            )
          : Panel(
              key: const ValueKey('lines'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: _Lines(lines),
            ),
    );
  }

  String _waited(DateTime since) => spanLabel(now.difference(since));
}

/// Lines that fold in and out one by one, with hairlines only between those that are there.
class _Lines extends StatefulWidget {
  const _Lines(this.lines);

  final List<_Line> lines;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  static const _order = ['fresh', 'rx', 'pack', 'bags', 'cash'];

  @override
  Widget build(BuildContext context) {
    final lines = {for (final l in widget.lines) (l.key! as ValueKey<String>).value: l};
    return Column(
      children: [
        for (final id in _order)
          Unfold(
            child: switch (lines[id]) {
              null => null,
              final line => Column(
                key: ValueKey(id),
                children: [
                  if (line != widget.lines.first) const Divider(indent: 18, endIndent: 18),
                  line,
                ],
              ),
            },
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.count,
    required this.title,
    required this.text,
    required this.onTap,
    this.since,
    this.value,
  });

  final int count;
  final String title;
  final String text;
  final VoidCallback onTap;

  /// Draws a ring that empties while a customer waits for an answer.
  final DateTime? since;

  /// An amount of money at the end of the line.
  final Money? value;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final number = MediaQuery.withNoTextScaling(
      child: RollingNumber(
        value: count,
        style: numberStyle(23, color: since == null ? pal.onSoft : pal.ink),
      ),
    );
    return Pressable(
      onTap: onTap,
      depth: 0.985,
      label: ['$count', title, text, ?value?.format()].join(', '),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Row(
          children: [
            if (since case final since?)
              WaitRing(since: since, size: 56, child: number)
            else
              DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: pal.soft),
                child: SizedBox.square(dimension: 56, child: Center(child: number)),
              ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleMedium),
                  const SizedBox(height: 1),
                  Text(text, style: context.text.bodySmall),
                  if (value case final value? when _large(context))
                    RollingMoney(
                      value: value,
                      style: numberStyle(17, color: pal.ink),
                    ),
                ],
              ),
            ),
            if (value case final value? when !_large(context)) ...[
              const SizedBox(width: 12),
              RollingMoney(
                value: value,
                style: numberStyle(17, color: pal.ink),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: pal.muted),
          ],
        ),
      ),
    );
  }

  static bool _large(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 21;
}
