import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/basket_button.dart';
import '../common/layout.dart';
import '../common/order_parts.dart';
import '../common/order_words.dart';
import 'widgets/reorder.dart';

/// Which past orders to look at.
enum _Show {
  all('All'),
  delivered('Delivered'),
  failed('Cancelled'),
  rx('Prescription');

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
      actions: const [BasketButton()],
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: Column(
              children: [
                for (final (i, id) in _places.indexed)
                  Part(key: ValueKey(id), switch (open.where((o) => o.id == id).firstOrNull) {
                    null => null,
                    final order => Arrive(index: i, child: _OpenOrder(order)),
                  }),
              ],
            ),
          ),
        ),
        if (choices.length > 1)
          PageSliver(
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
                padding: const EdgeInsets.only(bottom: Gap.l),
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
    final rx = ref.watch(rxNeedProvider(order.id));
    final shop = ref.watch(shopProvider);
    final story = storyOf(order, now: ref.watch(clockProvider)(), me: me, rx: rx);
    void open() => context.push<void>(Paths.customerOrder(order.id)).ignore();
    return Panel(
      onTap: open,
      nested: true,
      label: '${story.headline}. ${order.summary}',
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
          const SizedBox(height: Gap.l),
          Row(
            spacing: Gap.m,
            children: [
              Expanded(child: _Packs(order.lines, size: 44)),
              CapsuleButton(
                label: switch (story.key) {
                  'offer' => 'See options',
                  'rx-no' => 'Upload',
                  'door' => 'Show code',
                  _ => 'Track order',
                },
                small: true,
                expand: false,
                onPressed: open,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// An order from before: what it looked like, when it was and what it cost, and a button that
/// brings all of it again.
class _PastOrder extends ConsumerStatefulWidget {
  const _PastOrder(this.order, {required this.now});

  final Order order;
  final DateTime now;

  @override
  ConsumerState<_PastOrder> createState() => _PastOrderState();
}

class _PastOrderState extends ConsumerState<_PastOrder> {
  /// The packs fly to the basket from here.
  final _packs = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final order = widget.order, text = context.text;
    final names = [for (final line in order.lines) line.name].join(', ');
    final day = dayLabel(order.createdAt, widget.now), amount = '${order.bill.total}';
    final facts = Text.rich(
      TextSpan(
        text: '$day, ',
        children: [
          TextSpan(
            text: amount,
            style: numberStyle(15, weight: FontWeight.w600, color: context.pal.ink),
          ),
        ],
      ),
      style: text.bodySmall,
    );
    return Panel(
      onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
      nested: true,
      label: '$names. ${order.status.labelFor(order)}, ${midSentence(day)}, $amount',
      padding: const EdgeInsets.fromLTRB(18, 18, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Expanded(child: _Packs(order.lines, stack: _packs)),
                StatusTag(order),
              ],
            ),
          ),
          const SizedBox(height: Gap.m),
          ExcludeSemantics(
            child: Text(
              names,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleMedium,
            ),
          ),
          const SizedBox(height: Gap.s),
          Row(
            spacing: Gap.m,
            children: [
              Expanded(child: ExcludeSemantics(child: facts)),
              CapsuleButton(
                label: 'Reorder',
                icon: Icons.replay_rounded,
                tone: ButtonTone.soft,
                small: true,
                expand: false,
                // Work that is done at once, for the check that tells so.
                onPressed: () => reorder(_packs.currentContext ?? context, ref, order)
                    ? Future<void>.value()
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The packs of an order at the start of a row, as many as there is room for beside the rest.
class _Packs extends StatelessWidget {
  const _Packs(this.lines, {this.stack, this.size = 56});

  final List<OrderLine> lines;

  /// Finds the pictures themselves, without the room after them.
  final Key? stack;
  final double size;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: PackStack(
        lines,
        key: stack,
        size: size,
        most: PackStack.placesIn(box.maxWidth, size: size),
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
        action: 'Start shopping',
        onAction: () => context.go(Paths.customerHome),
      ),
    ],
  );
}
