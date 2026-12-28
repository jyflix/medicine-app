import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/layout.dart';
import '../common/order_parts.dart';
import '../common/order_words.dart';
import 'widgets/order_again.dart';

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

/// Everything that is not on its way: delivered, cancelled or returned.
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
          child: SliverWidthBuilder(
            builder: (context, wide) {
              final beside = _PastOrder.fitsBeside(context, past, wide);
              return SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => switch (rows[i]) {
                  final Order order => Padding(
                    key: ValueKey(order.id),
                    padding: const EdgeInsets.only(bottom: Gap.m),
                    child: _PastOrder(order, now: now, beside: beside),
                  ),
                  final month => Padding(
                    padding: const EdgeInsets.only(top: Gap.s, bottom: Gap.m),
                    child: SectionTitle('$month'),
                  ),
                },
              );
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
    final rx = ref.watch(rxNeedProvider(order.id));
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
          OrderTrack(status: order.status, ride: rideShare(order, shop.at), heroTag: order.id),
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

class _PastOrder extends StatelessWidget {
  const _PastOrder(this.order, {required this.now, required this.beside});

  final Order order;
  final DateTime now;

  /// Whether a picture, the name, the amount and "Order again" stand side by side.
  final bool beside;

  static const _again = 'Order again';

  /// Whether there is room for that in a card this [wide], for each of [orders]. Asked once for
  /// the whole list, so that its cards look alike.
  static bool fitsBeside(BuildContext context, List<Order> orders, double wide) {
    if (!context.roomy) return false;
    final text = context.text, scaler = MediaQuery.textScalerOf(context);
    String longest(Iterable<String> words) =>
        words.fold('', (most, word) => word.length > most.length ? word : most);
    double widthOf(String words, TextStyle style) => lineWidth(words, style, scaler);
    // The picture and the gap after it.
    final room = wide - 2 * 14 - 70;
    final name = longest(orders.expand((o) => o.summary.split(' ')));
    final amount = longest(orders.map((o) => '${o.bill.total}'));
    final status = longest(orders.map((o) => o.status.labelFor(o, brief: true)));
    return widthOf(name, text.titleMedium!) + 10 + widthOf(amount, numberStyle(16)) < room &&
        // The sign and the margins of the tag, and a gap.
        widthOf(status, text.labelSmall!) + 35 + 12 + widthOf(_again, text.labelLarge!) < room;
  }

  @override
  Widget build(BuildContext context) {
    void open() => context.push<void>(Paths.customerOrder(order.id)).ignore();
    if (beside) {
      return Stack(
        children: [
          OrderTile(order: order, now: now, onTap: open),
          // On the line of the status.
          Positioned(right: 2, bottom: 1, child: _Again(order, inset: 14)),
        ],
      );
    }
    // Between a picture and an amount long words would be torn.
    final amount = '${order.bill.total}', day = midSentence(dayLabel(order.createdAt, now));
    return Panel(
      onTap: open,
      label: '${order.summary}, ${order.status.labelFor(order)}, $amount, $day',
      nested: true,
      padding: const EdgeInsets.fromLTRB(18, 16, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium,
                  ),
                  Text('$amount, $day', style: context.text.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // One below the other where they do not fit side by side. Not a Wrap: with that, Flutter
          // loses count of what it tells screen readers while this tab is scrolled down behind
          // another page.
          OverflowBar(
            spacing: 12,
            children: [
              ExcludeSemantics(child: StatusTag(order)),
              _Again(order),
            ],
          ),
        ],
      ),
    );
  }
}

/// Puts all of an old order into the basket.
class _Again extends ConsumerWidget {
  const _Again(this.order, {this.inset = 0});

  final Order order;

  /// Extra room to the left and right of the words that also takes a tap.
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Pressable(
    shape: const StadiumBorder(),
    onTap: () => orderAgain(context, ref, order),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: inset, vertical: 15),
      child: Text(
        _PastOrder._again,
        style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
      ),
    ),
  );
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
