import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'widgets/layout.dart';
import 'widgets/order_again.dart';
import 'widgets/order_words.dart';

/// Which past orders to look at.
enum _Show {
  all('All'),
  delivered('Delivered'),
  failed('Cancelled or returned'),
  rx('With a prescription');

  const _Show(this.label);

  final String label;

  bool has(Order order) => switch (this) {
    all => true,
    delivered => order.status == OrderStatus.delivered,
    failed => order.status.isFailed,
    rx => order.needsRx,
  };
}

final _pastProvider = Provider<List<Order>>(
  (ref) => [...ref.watch(ordersProvider).where((o) => !o.status.isOpen)],
);

/// Orders with the name of their month in front of the first of each.
List<Object> _byMonth(Iterable<Order> orders, DateTime now) {
  final rows = <Object>[];
  String? month;
  for (final order in orders) {
    final at = order.createdAt;
    final name = at.year == now.year && at.month == now.month ? 'This month' : monthLabel(at);
    if (name != month) rows.add(month = name);
    rows.add(order);
  }
  return rows;
}

/// What is on its way on top, and below it everything from before, month by month.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  _Show _show = _Show.all;

  /// The orders that were on their way at some time while this page was here, newest first.
  /// One that ends folds away in its place instead of vanishing.
  final _places = <String>[];

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(openOrdersProvider);
    _places.insertAll(0, [
      for (final o in open)
        if (!_places.contains(o.id)) o.id,
    ]);
    final past = ref.watch(_pastProvider);
    final now = ref.watch(clockProvider)();
    // Only choices that lead somewhere, and none when they would all show the same.
    final choices = [
      for (final show in _Show.values)
        if (past.any(show.has)) show,
    ];
    final show = choices.contains(_show) ? _show : _Show.all;
    final rows = _byMonth(past.where(show.has), now);
    if (open.isEmpty && past.isEmpty) return const _NoOrders();
    return AppPage(
      title: 'Orders',
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: Column(
              children: [
                for (final (i, id) in _places.indexed)
                  Part(key: ValueKey(id), gap: Gap.m, switch (open
                      .where((o) => o.id == id)
                      .firstOrNull) {
                    null => null,
                    final order => Arrive(index: i, child: _OpenOrder(order)),
                  }),
              ],
            ),
          ),
        ),
        if (choices.length > 1)
          PageSliver(
            top: open.isEmpty ? 0 : Gap.m,
            child: SliverToBoxAdapter(
              child: ChoiceChips<_Show>(
                options: [for (final c in choices) Choice(c, c.label)],
                value: show,
                onChanged: (c) => setState(() => _show = c),
              ),
            ),
          ),
        PageSliver(
          child: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) => switch (rows[i]) {
              final Order order => Padding(
                key: ValueKey(order.id),
                padding: const EdgeInsets.only(bottom: Gap.m),
                child: _PastOrder(order, now: now),
              ),
              final month => Padding(
                padding: const EdgeInsets.only(top: Gap.s, bottom: Gap.m),
                child: SectionTitle('$month'),
              ),
            },
          ),
        ),
      ],
    );
  }
}

/// An order on its way, with everything about it alive.
class _OpenOrder extends ConsumerWidget {
  const _OpenOrder(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    final shop = ref.watch(shopProvider);
    return Panel(
      onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Ticking(
            builder: (context, now) => StoryHeadline(
              storyOf(order, now: now, me: me, rx: rx),
              style: context.text.headlineSmall!,
            ),
          ),
          const SizedBox(height: Gap.l),
          OrderTrack(status: order.status, ride: rideShare(order, shop.at)),
          const SizedBox(height: Gap.m),
          Text(
            '${order.summary}\n${order.number}, ${order.bill.total}',
            style: context.text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _PastOrder extends ConsumerWidget {
  const _PastOrder(this.order, {required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final again = Pressable(
      shape: const StadiumBorder(),
      onTap: () => orderAgain(context, ref, order),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          'Order again',
          style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
        ),
      ),
    );
    final roomy = isRoomy(context);
    return Stack(
      children: [
        OrderTile(
          order: order,
          now: now,
          onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
          footer: roomy ? null : Align(alignment: Alignment.centerRight, child: again),
        ),
        // On the line of the status, where there is room for it.
        if (roomy) Positioned(right: 2, bottom: 2, child: again),
      ],
    );
  }
}

class _NoOrders extends StatelessWidget {
  const _NoOrders();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Orders',
    children: [
      EmptyState(
        art: const Spot(SpotKind.orders),
        title: 'No orders yet',
        body: 'Once you order, you can follow it here all the way to your door.',
        action: 'Browse the shop',
        onAction: () => context.go(Paths.customerHome),
      ),
    ],
  );
}
