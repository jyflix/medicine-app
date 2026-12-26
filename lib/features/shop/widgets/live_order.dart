import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart' show Ticking;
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
              padding: EdgeInsets.fromLTRB(side, Gap.l, side, 0),
              child: Column(
                spacing: Gap.m,
                children: [
                  for (final order in open.take(_most)) _Card(order, key: ValueKey(order.id)),
                  if (more > 0)
                    Pressable(
                      shape: const StadiumBorder(),
                      onTap: () => context.go(Paths.customerOrders),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 15),
                        child: Text(
                          count(more, 'more open order'),
                          style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
                        ),
                      ),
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
    return Ticking(
      builder: (context, now) {
        final story = homeStory(order, now: now, rx: rx);
        return Panel(
          onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
          label: [
            story.headline,
            if (story.detail.isNotEmpty) story.detail,
            'Order ${order.number}',
          ].join('. '),
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: StoryHeadline(story, style: context.text.headlineSmall!)),
                  if (context.roomy) Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                ],
              ),
              const SizedBox(height: 14),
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

/// The story of the order's own page, short enough for a glance: the last stretch is told in
/// minutes, and at the door the code is already here.
Story homeStory(Order order, {required DateTime now, RxNeed rx = RxNeed.nothing}) {
  final story = storyOf(order, now: now, me: order.customer.id, rx: rx);
  final rider = order.rider == null ? 'the rider' : firstNameOf(order.rider!.name);
  final Story(:key, :before, :number, :after) = story;
  return switch (order.status) {
    OrderStatus.pickedUp when number != null => (
      key: key,
      before: 'On the way, about ',
      number: number,
      after: ' min',
      detail: order.rider == null ? 'Your bag has left the pharmacy' : '$rider has your bag',
    ),
    OrderStatus.arrived when order.deliveryCode != null => (
      key: key,
      before: before,
      number: number,
      after: after,
      detail: 'Your code for $rider is ${order.deliveryCode}',
    ),
    _ => story,
  };
}
