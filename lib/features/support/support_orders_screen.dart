import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/order_parts.dart';
import '../staff/moving_list.dart';
import '../staff/older_orders.dart';
import '../staff/pulse.dart';
import 'orders.dart';

/// Every order from the app. Those that will make somebody write come first.
class SupportOrdersScreen extends ConsumerStatefulWidget {
  const SupportOrdersScreen({super.key});

  @override
  ConsumerState<SupportOrdersScreen> createState() => _SupportOrdersScreenState();
}

class _SupportOrdersScreenState extends ConsumerState<SupportOrdersScreen> with MinutePage {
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
        else if (desk.trouble.isEmpty && desk.open.isEmpty && desk.done.isEmpty)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: EmptyState(art: Spot(SpotKind.orders), title: 'No orders yet'),
            ),
          )
        else ...[
          _head('Needs attention', shown: desk.trouble.isNotEmpty),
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
                title: 'No results',
                body: 'Try an order number, a name or a phone number',
              )
            : SectionTitle(count(orders.length, 'order')),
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
        : Column(
            spacing: 6,
            children: [
              for (final t in troubles) _Notice(t),
              if (order.refunded.isPositive)
                _Notice((
                  words: '${order.refunded} refunded',
                  icon: Icons.undo_rounded,
                  tone: Tone.plain,
                )),
            ],
          ),
  );
}

/// Something about an order that somebody should know, across the foot of its card.
class _Notice extends StatelessWidget {
  const _Notice(this.what);

  final Trouble what;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink) = switch (what.tone) {
      Tone.bad => (pal.badSoft, pal.bad),
      Tone.warn => (pal.warnSoft, pal.warn),
      Tone.good => (pal.goodSoft, pal.good),
      Tone.plain => (pal.soft, pal.onSoft),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: back, borderRadius: Corner.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.m, vertical: 9),
        child: Row(
          spacing: Gap.s,
          children: [
            Icon(what.icon, size: 18, color: ink),
            Expanded(
              child: Text(
                what.words,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium!.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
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
          Text(
            'Orders since ${midSentence(dayLabel(older.reached, now))}',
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
