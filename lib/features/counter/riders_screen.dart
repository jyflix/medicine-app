import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'orders.dart';
import 'widgets/every_minute.dart';
import 'widgets/moving_list.dart';
import 'widgets/order_sheets.dart';
import 'widgets/rider_money.dart';

/// Everyone who delivers: who is on duty, what they carry, the cash they bring back and
/// what the shop owes them.
class RidersScreen extends ConsumerWidget {
  const RidersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(riderBooksProvider);
    if (books.isEmpty) {
      return const AppPage(
        title: 'Riders and cash',
        children: [
          EmptyState(
            art: Spot(SpotKind.team),
            title: 'No riders yet',
            body: 'They appear here once the admin has approved them.',
          ),
        ],
      );
    }
    return AppPage(
      title: 'Riders and cash',
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(child: Arrive(child: _Totals(books))),
        ),
        PageSliver(
          top: Gap.m,
          // Whoever comes on duty moves up.
          child: MovingList(
            items: books,
            idOf: (book) => book.rider.id,
            builder: (_, book) => _RiderCard(book),
          ),
        ),
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.books);

  final List<RiderBook> books;

  @override
  Widget build(BuildContext context) {
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    final cash = books.where((b) => b.cash.isPositive),
        owed = books.where((b) => b.owed.isPositive);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.m,
        children: [
          Expanded(
            child: StatTile(
              label: 'Cash to collect',
              figure: RollingMoney(value: Money.sum(cash.map((b) => b.cash)), style: style),
              note: cash.isEmpty ? 'All handed in' : 'From ${count(cash.length, 'rider')}',
            ),
          ),
          Expanded(
            child: StatTile(
              label: 'To pay out',
              figure: RollingMoney(value: Money.sum(owed.map((b) => b.owed)), style: style),
              note: owed.isEmpty ? 'All paid' : 'To ${count(owed.length, 'rider')}',
            ),
          ),
        ],
      ),
    );
  }
}

class _RiderCard extends ConsumerWidget {
  const _RiderCard(this.book);

  final RiderBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:rider, :cash, :owed, :carrying) = book;
    final shop = ref.watch(shopProvider);
    final wheels = [?rider.rider?.vehicle.label, ?rider.rider?.plate];
    final roomy = MediaQuery.textScalerOf(context).scale(16) < 21;
    final purses = [
      _Purse(
        label: 'Cash in hand',
        amount: cash,
        nothing: 'Nothing to hand in',
        action: 'Cash received',
        onTap: () => takeCash(context, rider),
      ),
      _Purse(
        label: 'The shop owes',
        amount: owed,
        nothing: 'All paid',
        action: 'Pay',
        onTap: () => payOut(context, rider),
      ),
    ];
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Pressable(
                  onTap: () => showRiderMoney(context, rider),
                  depth: 0.985,
                  label: '${rider.name}, ${riderWords(book, shop)}',
                  hint: 'Shows what was earned and handed in',
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
                    child: Row(
                      children: [
                        Avatar(name: rider.name, tint: rider.tint, online: book.onDuty, size: 50),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(rider.name, style: context.text.titleLarge),
                              Text(
                                riderWords(book, shop),
                                style: context.text.bodySmall!.copyWith(color: context.pal.ink),
                              ),
                              Text(
                                wheels.where((w) => w.isNotEmpty).join(', '),
                                style: context.text.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (rider.phone.isNotEmpty)
                RoundButton(
                  icon: Icons.call_outlined,
                  label: 'Call ${rider.firstName}',
                  onTap: () => Launch.call(context, rider.phone),
                ),
              const SizedBox(width: 12),
            ],
          ),
          for (final order in carrying) _Carried(order),
          const Divider(indent: 16, endIndent: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: roomy
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: Gap.m,
                    children: [for (final purse in purses) Expanded(child: purse)],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Gap.l,
                    children: purses,
                  ),
          ),
        ],
      ),
    );
  }
}

/// One order a rider has, and how far they are with it.
class _Carried extends StatelessWidget {
  const _Carried(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) => EveryMinute(
    builder: (context, now) {
      final where = switch (order.status) {
        OrderStatus.accepted => 'Waits until it is packed',
        OrderStatus.packed => 'Collects it here',
        OrderStatus.arrived => 'At the door',
        _ => switch (order.eta?.difference(now)) {
          final left? when left.inSeconds > 45 =>
            'There in ${spanLabel(left + const Duration(seconds: 30))}',
          _ => 'Nearly there',
        },
      };
      return Pressable(
        onTap: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
        depth: 0.985,
        label: '${order.number} for ${customerOf(order)}, $where',
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(30, 6, 16, 6),
          child: Row(
            children: [
              Icon(
                order.status.index < OrderStatus.pickedUp.index
                    ? Icons.shopping_bag_outlined
                    : Icons.two_wheeler_rounded,
                size: 22,
                color: context.pal.primaryText,
              ),
              const SizedBox(width: 28),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${order.number} for ${customerOf(order)}',
                      style: context.text.titleMedium,
                    ),
                    Text(where, style: context.text.bodySmall),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.pal.muted),
            ],
          ),
        ),
      );
    },
  );
}

/// Money between a rider and the shop. The amount rolls down when it is settled, and the
/// button leaves with it.
class _Purse extends StatelessWidget {
  const _Purse({
    required this.label,
    required this.amount,
    required this.nothing,
    required this.action,
    required this.onTap,
  });

  final String label, nothing, action;
  final Money amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.bodySmall),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RollingMoney(
                  value: amount,
                  style: numberStyle(23, color: amount.isPositive ? pal.ink : pal.muted),
                ),
              ),
            ],
          ),
        ),
        Unfold(
          child: amount.isPositive
              ? Padding(
                  key: const ValueKey('act'),
                  padding: const EdgeInsets.only(top: 10),
                  child: CapsuleButton(label: action, tone: ButtonTone.soft, onPressed: onTap),
                )
              : Text(nothing, key: const ValueKey('done'), style: context.text.bodySmall),
        ),
      ],
    );
  }
}
