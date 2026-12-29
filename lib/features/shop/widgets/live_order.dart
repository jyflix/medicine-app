import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart' show Ticking, paired;
import '../../common/order_words.dart';

/// The open orders: first whatever the customer has to do, then the nearest one. Takes no
/// room when there is none.
class LiveOrders extends ConsumerWidget {
  const LiveOrders({super.key});

  static const _most = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int rank(Order order) => switch (order.status) {
      OrderStatus.arrived => 0,
      OrderStatus.placed when ref.watch(rxNeedProvider(order.id)) == RxNeed.another => 1,
      final status => 1 + OrderStatus.arrived.index - status.index,
    };
    final open = [...ref.watch(openOrdersProvider)]
      ..sort((a, b) {
        final first = rank(a) - rank(b);
        return first != 0 ? first : (a.eta ?? a.createdAt).compareTo(b.eta ?? b.createdAt);
      });
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final more = open.length - _most;
    return Unfold(
      child: open.isEmpty
          ? null
          : Padding(
              key: const ValueKey('live'),
              padding: EdgeInsets.fromLTRB(side, Gap.m, side, 0),
              child: Column(
                spacing: Gap.m,
                children: [
                  for (final order in open.take(_most)) _Card(order, key: ValueKey(order.id)),
                  if (more > 0)
                    CapsuleButton(
                      label: count(more, 'more order'),
                      icon: Icons.receipt_long_rounded,
                      tone: ButtonTone.soft,
                      small: true,
                      onPressed: () => context.go(Paths.customerOrders),
                    ),
                ],
              ),
            ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = ref.watch(rxNeedProvider(order.id));
    final shop = ref.watch(shopProvider);
    final code = order.status == OrderStatus.arrived ? order.deliveryCode : null;
    return Ticking(
      builder: (context, now) {
        final story = homeStory(order, now: now, rx: rx);
        final (:key, :before, :number, :after, :detail) = story;
        return Panel(
          onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
          label: [
            story.headline,
            if (story.detail.isNotEmpty) story.detail,
            if (code != null) 'The code is $code',
            'Order ${order.number}',
          ].join('. '),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: StoryHeadline(
                      (
                        key: key,
                        before: before,
                        number: number,
                        after: after,
                        detail: paired(detail),
                      ),
                      style: context.text.headlineSmall!,
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  if (code != null)
                    _Code(code)
                  else if (context.roomy)
                    Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                ],
              ),
              const SizedBox(height: Gap.l),
              OrderTrack(
                status: order.status,
                ride: rideShare(order, shop.at),
                compact: true,
                heroTag: order.id,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// What the rider asks for at the door, large enough to be read out from an arm's length.
class _Code extends StatelessWidget {
  const _Code(this.code);

  final String code;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.accent),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Text(
        code,
        style: numberStyle(20, color: context.pal.onAccent).copyWith(letterSpacing: 2),
      ),
    ),
  );
}

/// The story of the order's own page, short enough for a glance: the last stretch is told in
/// minutes, and at the door it says what the rider needs.
Story homeStory(Order order, {required DateTime now, RxNeed rx = RxNeed.nothing}) {
  final story = storyOf(order, now: now, me: order.customer.id, rx: rx);
  final rider = order.rider == null ? 'the rider' : givenNameOf(order.rider!.name);
  final Story(:key, :before, :number, :after) = story;
  return switch (order.status) {
    OrderStatus.pickedUp when number != null => (
      key: key,
      before: 'Arriving in ',
      number: number,
      after: ' min',
      detail: order.rider == null ? 'Your order is on the way' : '$rider picked up your order',
    ),
    OrderStatus.arrived when order.deliveryCode != null => (
      key: key,
      before: before,
      number: number,
      after: after,
      detail: switch (dueAtTheDoor(order)) {
        final due when due.isPositive => 'Share the code and pay $due',
        _ => 'Share the code with $rider',
      },
    ),
    _ => story,
  };
}
