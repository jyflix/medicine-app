import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../admin/widgets/older_orders.dart';
import '../admin/widgets/pulse.dart';
import '../common/order_parts.dart';
import '../counter/widgets/moving_list.dart';
import 'orders.dart';

/// Every order from the app. Those that will make somebody write come first.
class SupportOrdersScreen extends ConsumerStatefulWidget {
  const SupportOrdersScreen({super.key});

  @override
  ConsumerState<SupportOrdersScreen> createState() => _SupportOrdersScreenState();
}

class _SupportOrdersScreenState extends ConsumerState<SupportOrdersScreen> with EveryMinute {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = this.now, words = _search.text.trim();
    final desk = ref.watch(orderDeskProvider(now));
    final open = desk.open.length + desk.trouble.where((t) => t.order.status.isOpen).length;
    return AppPage(
      title: 'Orders',
      subtitle: open == 0 ? 'Nothing open right now' : count(open, 'open order'),
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: context.roomy ? 'Order number, name or phone' : 'Search',
              heroTag: null,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (words.isNotEmpty)
          ..._found(ref.watch(foundOrdersProvider(words)), now)
        else if (desk.trouble.isEmpty && desk.open.isEmpty && desk.done.isEmpty)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: Spot(SpotKind.orders),
                title: 'No orders yet',
                body: 'Orders from the app show here by themselves.',
              ),
            ),
          )
        else ...[
          _head('Needs a look', shown: desk.trouble.isNotEmpty),
          _moving([for (final t in desk.trouble) (order: t.order, troubles: t.troubles)], now),
          _head('Open', shown: desk.open.isNotEmpty),
          _moving([for (final o in desk.open) (order: o, troubles: const [])], now),
          ..._byDay(desk.done, now),
        ],
        PageSliver(
          top: 0,
          child: SliverToBoxAdapter(child: _Older(now: now)),
        ),
      ],
    );
  }

  Widget _head(String title, {required bool shown}) => PageSliver(
    top: 0,
    child: SliverToBoxAdapter(
      child: Unfold(
        child: !shown
            ? null
            : Padding(
                key: ValueKey(title),
                padding: const EdgeInsets.only(top: Gap.l, bottom: Gap.m),
                child: SectionTitle(title),
              ),
      ),
    ),
  );

  Widget _moving(List<({Order order, List<Trouble> troubles})> rows, DateTime now) => PageSliver(
    top: 0,
    child: MovingList(
      items: rows,
      idOf: (row) => row.order.id,
      builder: (context, row) => _Tile(row.order, now: now, troubles: row.troubles),
    ),
  );

  List<Widget> _byDay(List<Order> orders, DateTime now) {
    // Days and orders in one long list, of which only what is on show gets built.
    final rows = <Object>[];
    for (final o in orders) {
      final day = dayOf(o.createdAt);
      if (rows.isEmpty || dayOf((rows.last as Order).createdAt) != day) rows.add(day);
      rows.add(o);
    }
    if (rows.isEmpty) return const [];
    return [
      PageSliver(
        top: 0,
        child: SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) => switch (rows[i]) {
            final Order o => Padding(
              padding: const EdgeInsets.only(bottom: Gap.m),
              child: _Tile(o, now: now),
            ),
            final day => Padding(
              padding: const EdgeInsets.only(top: Gap.l, bottom: Gap.m),
              child: SectionTitle(dayLabel(day as DateTime, now)),
            ),
          },
        ),
      ),
    ];
  }

  List<Widget> _found(List<Order> orders, DateTime now) => [
    PageSliver(
      top: Gap.l,
      bottom: Gap.m,
      child: SliverToBoxAdapter(
        child: orders.isEmpty
            ? const EmptyState(
                art: Spot(SpotKind.search),
                title: 'No order matches that',
                body: 'Try the order number, part of a name or a phone number.',
              )
            : Text(count(orders.length, 'order'), style: context.text.titleLarge),
      ),
    ),
    PageSliver(
      top: 0,
      child: SliverList.separated(
        itemCount: orders.length,
        separatorBuilder: (_, _) => const SizedBox(height: Gap.m),
        itemBuilder: (_, i) => _Tile(orders[i], key: ValueKey(orders[i].id), now: now),
      ),
    ),
  ];
}

/// One order, with what makes it stand out.
class _Tile extends StatelessWidget {
  const _Tile(this.order, {super.key, required this.now, this.troubles = const []});

  final Order order;
  final DateTime now;
  final List<Trouble> troubles;

  @override
  Widget build(BuildContext context) => OrderTile(
    order: order,
    now: now,
    showCustomer: true,
    onTap: () => context.push<void>(Paths.supportOrder(order.id)).ignore(),
    footer: troubles.isEmpty && !order.refunded.isPositive
        ? null
        // In line with the words of the tile, which begin after its picture.
        : Container(
            alignment: AlignmentDirectional.centerStart,
            padding: EdgeInsetsDirectional.only(start: context.roomy ? 70 : 0),
            child: Wrap(
              spacing: Gap.s,
              runSpacing: Gap.xs,
              children: [
                for (final t in troubles) Tag(t.words, tone: t.tone, icon: t.icon),
                if (order.refunded.isPositive) Tag('${order.refunded} refunded'),
              ],
            ),
          ),
  );
}

/// The end of the list: the way to orders that are not on this phone any more.
class _Older extends ConsumerWidget {
  const _Older({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final older = ref.watch(olderOrdersProvider);
    if (!ref.watch(hasOlderOrdersProvider)) return const SizedBox(width: double.infinity);
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Column(
        spacing: Gap.m,
        children: [
          Text(
            'This list goes back to ${midSentence(dayLabel(older.reached, now))}.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
          CapsuleButton(
            label: 'Show older orders',
            tone: ButtonTone.soft,
            icon: Icons.history_rounded,
            onPressed: ref.read(olderOrdersProvider.notifier).more,
          ),
        ],
      ),
    );
  }
}
