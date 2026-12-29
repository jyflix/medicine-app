import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import '../staff/minute_builder.dart';
import '../staff/money_halves.dart';
import '../staff/moving_list.dart';
import '../staff/order_steps.dart';
import '../staff/rider_money.dart';
import '../staff/settle_up.dart';

/// Everyone who delivers: what they are doing, the cash they bring back and the pay they are due.
class RidersScreen extends ConsumerWidget {
  const RidersScreen({super.key});

  static const _title = 'Riders & cash';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(riderBooksProvider);
    if (books.isEmpty) {
      return const AppPage(
        title: _title,
        children: [
          EmptyState(
            art: Spot(SpotKind.team),
            title: 'No riders yet',
            body: 'An admin has to approve them first',
          ),
        ],
      );
    }
    Money all(Money Function(RiderBook book) of) =>
        Money.sum(books.map(of).where((sum) => sum.isPositive));
    return AppPage(
      title: _title,
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: Arrive(
              child: MoneyHalves(cash: all((b) => b.cash), pay: all((b) => b.owed)),
            ),
          ),
        ),
        PageSliver(
          top: Gap.l,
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

class _RiderCard extends ConsumerWidget {
  const _RiderCard(this.book);

  final RiderBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = this.book.live(ref);
    final (:rider, :cash, :owed, :carrying) = book;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Avatar(name: rider.name, tint: rider.tint, online: book.onDuty, size: 50),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(rider.name, style: context.text.titleLarge),
                    _State(book),
                  ],
                ),
              ),
              if (rider.phone.isNotEmpty) ...[
                const SizedBox(width: Gap.s),
                RoundButton(
                  icon: Icons.call_outlined,
                  label: 'Call ${rider.firstName}',
                  onTap: () => Launch.call(context, rider.phone),
                ),
              ],
            ],
          ),
          for (final order in carrying)
            Padding(
              padding: const EdgeInsets.only(top: Gap.m),
              child: MinuteBuilder(builder: (_, _) => _Carried(order)),
            ),
          const SizedBox(height: Gap.l),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.m,
            children: [
              Expanded(
                child: _Purse(label: 'To collect', amount: cash),
              ),
              Expanded(
                child: _Purse(label: 'To pay', amount: owed),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ButtonRow(
            least: 200,
            buttons: [
              (
                1,
                CapsuleButton(
                  label: 'Payments',
                  tone: ButtonTone.soft,
                  small: true,
                  onPressed: () => showRiderMoney(context, rider).ignore(),
                ),
              ),
              if (cash.isPositive || owed.isPositive)
                (
                  1,
                  CapsuleButton(
                    label: 'Settle up',
                    small: true,
                    onPressed: () => settleUp(context, rider).ignore(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a rider is doing, and how far from the shop.
class _State extends ConsumerWidget {
  const _State(this.book);

  final RiderBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = book.carrying, at = book.rider.rider?.at;
    final isHere = jobs.any((o) => o.riderHereAt != null && !o.isOut);
    final (words, tone) = isHere
        ? ('At the counter', Tone.warn)
        : jobs.any((o) => o.isOut)
        ? ('On the way', null)
        : jobs.isNotEmpty
        ? ('Assigned', null)
        : book.onDuty
        ? ('Available', Tone.good)
        : ('Offline', Tone.plain);
    return Wrap(
      spacing: Gap.s,
      runSpacing: Gap.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tag(words, tone: tone),
        if (at != null && book.onDuty && !isHere)
          Text(
            distanceLabel(ref.watch(shopProvider).at.kmTo(at)),
            style: context.text.labelMedium!.copyWith(color: context.pal.muted),
          ),
      ],
    );
  }
}

/// One order a rider has, and how far they are with it.
class _Carried extends ConsumerWidget {
  const _Carried(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final where = switch (order.status) {
      OrderStatus.accepted => 'Packing',
      OrderStatus.packed => 'Ready',
      OrderStatus.arrived => 'At the door',
      _ => watchTimeLeft(ref, order) ?? 'Nearly there',
    };
    return Pressable(
      onTap: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
      depth: 0.985,
      label: 'Order for ${customerOf(order)}, $where',
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.fromLTRB(14, Gap.s, 10, Gap.s),
        decoration: BoxDecoration(color: pal.sunken, borderRadius: Corner.medium),
        child: Row(
          children: [
            Icon(
              order.isOut ? Icons.two_wheeler_rounded : Icons.shopping_bag_outlined,
              size: 22,
              color: pal.primaryText,
            ),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Text(
                customerOf(order),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleSmall,
              ),
            ),
            const SizedBox(width: Gap.m),
            Text(where, style: context.text.titleSmall!.copyWith(color: pal.muted)),
            const SizedBox(width: Gap.xs),
            Icon(Icons.chevron_right_rounded, size: 20, color: pal.muted),
          ],
        ),
      ),
    );
  }
}

/// Money between a rider and the shop. The amount rolls down when it is settled.
class _Purse extends StatelessWidget {
  const _Purse({required this.label, required this.amount});

  final String label;
  final Money amount;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: RollingMoney(
              value: amount,
              style: numberStyle(25, color: amount.isPositive ? pal.ink : pal.muted),
            ),
          ),
          Text(label, style: context.text.bodySmall),
        ],
      ),
    );
  }
}
