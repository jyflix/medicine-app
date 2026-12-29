import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../staff/moving_list.dart';
import '../staff/older_orders.dart';
import '../staff/pulse.dart';
import 'orders.dart';
import 'tickets.dart';
import 'widgets/order_card.dart';

/// Every order from the app, by how far it is. Those that will make somebody write come first.
class SupportOrdersScreen extends ConsumerStatefulWidget {
  const SupportOrdersScreen({super.key});

  @override
  ConsumerState<SupportOrdersScreen> createState() => _SupportOrdersScreenState();
}

class _SupportOrdersScreenState extends ConsumerState<SupportOrdersScreen> with MinutePage {
  final _search = TextEditingController();
  OrderFilter _filter = OrderFilter.open;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = this.now, words = _search.text.trim();
    final desk = ref.watch(orderDeskProvider(now));
    return AppPage(
      title: 'Orders',
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: context.roomy ? 'Search orders' : 'Search',
              heroTag: null,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (words.isNotEmpty)
          ..._found(ref.watch(foundOrdersProvider(words)), now)
        else ...[
          PageSliver(
            top: Gap.m,
            bottom: Gap.s,
            child: SliverToBoxAdapter(
              child: CapsuleTabs<OrderFilter>(
                options: [
                  for (final f in OrderFilter.values)
                    Choice(
                      f,
                      f.label,
                      badge: switch (f) {
                        OrderFilter.open => desk.trouble.length + desk.open.length,
                        OrderFilter.late => desk.late.length,
                        _ => null,
                      },
                    ),
                ],
                value: _filter,
                onChanged: (filter) => setState(() => _filter = filter),
              ),
            ),
          ),
          ...switch (_filter) {
            OrderFilter.open => _open(desk, now),
            OrderFilter.late => [
              _moving(desk.late, now),
              if (desk.late.isEmpty) _nothing(SpotKind.allDone, 'No late orders'),
            ],
            OrderFilter.delivered => [
              if (desk.delivered.isEmpty)
                _nothing(SpotKind.orders, 'No delivered orders')
              else
                _byDay(desk.delivered, now),
            ],
            OrderFilter.cancelled => [
              if (desk.cancelled.isEmpty)
                _nothing(SpotKind.orders, 'No cancelled orders')
              else
                _list(desk.cancelled, now),
            ],
          },
        ],
        // Nothing that is still open is that old.
        if (words.isNotEmpty ||
            _filter == OrderFilter.delivered ||
            _filter == OrderFilter.cancelled)
          PageSliver(
            top: 0,
            child: SliverToBoxAdapter(child: _Older(now: now)),
          ),
      ],
    );
  }

  /// What needs a look, and below it what goes well.
  List<Widget> _open(OrderDesk desk, DateTime now) => [
    _head('Needs attention', shown: desk.trouble.isNotEmpty),
    _moving(desk.trouble, now),
    _head('On track', shown: desk.trouble.isNotEmpty && desk.open.isNotEmpty),
    _moving(desk.open, now),
    if (desk.trouble.isEmpty && desk.open.isEmpty) _nothing(SpotKind.allDone, 'No open orders'),
  ];

  Widget _nothing(SpotKind art, String title) => PageSliver(
    child: SliverToBoxAdapter(
      child: EmptyState(key: ValueKey(title), art: Spot(art), title: title),
    ),
  );

  Widget _head(String title, {required bool shown}) => PageSliver(
    top: 0,
    child: SliverToBoxAdapter(
      child: Unfold(
        child: !shown
            ? null
            : Padding(
                key: ValueKey(title),
                padding: const EdgeInsets.only(top: Gap.s, bottom: Gap.m),
                child: SectionTitle(title),
              ),
      ),
    ),
  );

  Widget _moving(List<OrderCase> cases, DateTime now) => PageSliver(
    top: _filter == OrderFilter.open ? 0 : Gap.s,
    child: MovingList(
      items: cases,
      idOf: (one) => one.order.id,
      builder: (context, one) => SupportOrderCard(one.order, now: now, troubles: one.troubles),
    ),
  );

  Widget _byDay(List<OrderCase> cases, DateTime now) {
    // Days and orders in one long list, of which only what is on show gets built.
    final rows = <Object>[];
    for (final one in cases) {
      final day = dayOf(one.order.createdAt);
      if (rows.isEmpty || dayOf((rows.last as OrderCase).order.createdAt) != day) rows.add(day);
      rows.add(one);
    }
    return PageSliver(
      key: const ValueKey(OrderFilter.delivered),
      top: 0,
      child: SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) => switch (rows[i]) {
          final OrderCase one => Padding(
            padding: const EdgeInsets.only(bottom: Gap.m),
            child: SupportOrderCard(one.order, now: now, troubles: one.troubles),
          ),
          final day => Padding(
            padding: const EdgeInsets.only(top: Gap.s, bottom: Gap.m),
            child: SectionTitle(dayLabel(day as DateTime, now)),
          ),
        },
      ),
    );
  }

  /// Orders of many days, where each says its own.
  Widget _list(List<OrderCase> cases, DateTime now) => PageSliver(
    key: const ValueKey('list'),
    top: Gap.s,
    child: SliverList.separated(
      itemCount: cases.length,
      separatorBuilder: (_, _) => const SizedBox(height: Gap.m),
      itemBuilder: (_, i) {
        final (:order, :troubles) = cases[i];
        return SupportOrderCard(
          order,
          key: ValueKey(order.id),
          now: now,
          troubles: troubles,
          dated: true,
        );
      },
    ),
  );

  List<Widget> _found(List<Order> orders, DateTime now) {
    final asked = ref.watch(askedAboutProvider);
    return [
      PageSliver(
        top: Gap.l,
        bottom: Gap.xs,
        child: SliverToBoxAdapter(
          child: orders.isEmpty
              ? const EmptyState(
                  art: Spot(SpotKind.search),
                  title: 'No results',
                  body: 'Try a name, phone or order number',
                )
              : SectionTitle(count(orders.length, 'order')),
        ),
      ),
      _list([
        for (final o in orders) (order: o, troubles: troubleWith(o, now: now, asked: asked[o.id])),
      ], now),
    ];
  }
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
          Text('Since ${midSentence(dayLabel(older.reached, now))}', style: context.text.bodySmall),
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
