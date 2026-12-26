import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart' show globalRect;
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/decisions.dart';
import '../staff/large_text.dart';
import '../staff/moving_list.dart';
import '../staff/notice_bell.dart';
import '../staff/order_steps.dart';
import '../staff/ring_row.dart';
import '../staff/sales_figures.dart';
import 'widgets/card_flight.dart';
import 'widgets/order_card.dart';

/// All orders by how far they are. Each has its one next action at its foot. An order that
/// moves on flies to the tab where it lives from then on.
class ShopOrdersScreen extends ConsumerStatefulWidget {
  const ShopOrdersScreen({super.key});

  @override
  ConsumerState<ShopOrdersScreen> createState() => _ShopOrdersScreenState();
}

class _ShopOrdersScreenState extends ConsumerState<ShopOrdersScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _tabs = GlobalKey();

  /// Where each card is, for when it takes off.
  final _cards = <String, GlobalKey>{};

  /// Orders in the air. Their new tab counts them when they land.
  final _airborne = <String, Stage>{};
  OrderChannel? _channel;

  /// The lists as they were when a page was opened from them. They wait until it is gone, so
  /// that what was done there is seen happening here.
  Map<Stage, List<Order>>? _held;
  Timer? _letGo;
  late final GoRouter _router = GoRouter.of(context);

  @override
  void initState() {
    super.initState();
    _router.routerDelegate.addListener(_moved);
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_moved);
    _letGo?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _moved() {
    final path = _router.state.uri.path;
    _letGo?.cancel();
    if (path.startsWith(Paths.shopOrder('')) || path.startsWith(Paths.shopPrescription(''))) {
      _held ??= ref.read(openByStageProvider);
    } else if (_held case final before?) {
      final back = path == Paths.shopOrders;
      _letGo = Timer(back ? Motion.base : Duration.zero, () {
        setState(() => _held = null);
        if (back) _watch(before, ref.read(openByStageProvider));
      });
    }
  }

  void _show(Stage stage) {
    ref.read(stageProvider.notifier).show(stage);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Sends the cards that leave the list on show to their new tab.
  void _watch(Map<Stage, List<Order>>? before, Map<Stage, List<Order>> now) {
    final stage = ref.read(stageProvider);
    if (before == null || Motion.reduced(context) || _search.text.isNotEmpty) return;
    if (!(ModalRoute.isCurrentOf(context) ?? true) || !TickerMode.valuesOf(context).enabled) return;
    final still = {for (final o in now[stage] ?? const <Order>[]) o.id};
    final leaving = before[stage]?.where((o) => !still.contains(o.id)) ?? const <Order>[];
    // More than a few at once are nothing that somebody here just did.
    for (final order in leaving.take(4)) {
      final card = _cards.remove(order.id)?.currentContext;
      final latest = ref.read(orderNowProvider(order.id));
      if (card == null || latest == null) continue;
      final to = _airborne[order.id] = Stage.of(latest);
      final from = globalRect(card);
      // News can arrive in the middle of a build, when nothing may be looked up yet.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tab = mounted ? _tabRect(to) : null;
        if (tab == null) return _landed(order.id);
        CardFlight.send(
          context,
          card: OrderCard(order, isNew: stage == Stage.fresh),
          from: from,
          to: tab,
          onLanding: () {
            Haptics.tick();
            _landed(order.id);
          },
        );
      });
    }
  }

  void _landed(String id) {
    if (mounted) setState(() => _airborne.remove(id));
  }

  /// The place of one tab inside the bar, which shares its width out by itself.
  Rect? _tabRect(Stage stage) {
    final bar = _tabs.currentContext;
    if (bar == null) return null;
    final tabs = <Element>[];
    void look(Element e) => e.widget is Pressable ? tabs.add(e) : e.visitChildElements(look);
    bar.visitChildElements(look);
    return tabs.length == Stage.values.length ? globalRect(tabs[stage.index]) : globalRect(bar);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(openByStageProvider, (before, now) {
      if (_held == null) _watch(before, now);
    });
    final live = ref.watch(openByStageProvider);
    final stage = ref.watch(stageProvider), open = _held ?? live;
    final words = _search.text.trim();
    int badge(Stage s) => open[s]!.where((o) => _airborne[o.id] != s).length;

    return AppPage(
      controller: _scroll,
      title: 'Orders',
      actions: const [NoticeBell()],
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: 'Order number, name or phone',
              heroTag: null,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (words.isNotEmpty)
          ..._found(findOrders(ref.watch(ordersNowProvider), words))
        else ...[
          PinnedHeaderSliver(
            child: ColoredBox(
              color: context.pal.bg,
              child: LayoutBuilder(
                builder: (context, box) => Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: pageInset(box.maxWidth),
                    vertical: Gap.m,
                  ),
                  child: CapsuleTabs(
                    key: _tabs,
                    options: [
                      for (final s in Stage.values)
                        Choice(s, s.label, badge: s == Stage.done ? null : badge(s)),
                    ],
                    value: stage,
                    onChanged: _show,
                  ),
                ),
              ),
            ),
          ),
          if (stage == Stage.done) ..._done() else ..._live(stage, open[stage]!, open),
        ],
      ],
    );
  }

  List<Widget> _live(Stage stage, List<Order> orders, Map<Stage, List<Order>> open) => [
    PageSliver(
      key: ValueKey(stage),
      top: Gap.xs,
      child: MovingList(
        items: orders,
        idOf: (o) => o.id,
        builder: (context, order) => KeyedSubtree(
          key: _cards.putIfAbsent(order.id, GlobalKey.new),
          child: OrderCard(order, isNew: stage == Stage.fresh),
        ),
      ),
    ),
    if (orders.isEmpty) SliverToBoxAdapter(child: Arrive(child: _nothing(stage, open))),
  ];

  /// What to say on an empty tab, with the way to where there is something to do.
  Widget _nothing(Stage stage, Map<Stage, List<Order>> open) {
    final toPack = open[Stage.packing]!.length, fresh = open[Stage.fresh]!.length;
    return switch (stage) {
      Stage.fresh => EmptyState(
        art: const Spot(SpotKind.orders),
        title: 'No new orders',
        body: [
          'They appear here by themselves.',
          if (ref.watch(willRingProvider)) 'Your phone rings while $appName is open.',
        ].join(' '),
        action: toPack > 0 ? 'Go to packing' : null,
        onAction: () => _show(Stage.packing),
      ),
      Stage.packing => EmptyState(
        art: const Spot(SpotKind.allDone),
        title: 'Nothing to pack',
        body: 'Orders come here when you accept them.',
        action: fresh > 0 ? 'See ${count(fresh, 'new order')}' : null,
        onAction: () => _show(Stage.fresh),
      ),
      _ => const EmptyState(
        art: Spot(SpotKind.map),
        title: 'Nobody is on the road',
        body: 'Orders come here when a rider collects them.',
      ),
    };
  }

  List<Widget> _done() {
    final now = ref.watch(clockProvider)();
    // Days and orders in one long list, of which only what is on show gets built.
    final rows = <Widget Function()>[];
    var day = <Order>[];
    void close() {
      if (day.isEmpty) return;
      final orders = day;
      rows.add(() => _DayTitle(orders, now));
      rows.addAll([for (final o in orders) () => OrderCard(key: ValueKey(o.id), o)]);
      day = [];
    }

    for (final o in ref.watch(doneOrdersProvider)) {
      if (_channel != null && o.channel != _channel) continue;
      if (day.isNotEmpty && dayOf(day.first.createdAt) != dayOf(o.createdAt)) close();
      day.add(o);
    }
    close();
    return [
      PageSliver(
        top: Gap.xs,
        bottom: Gap.s,
        child: SliverToBoxAdapter(
          child: ChoiceChips(
            options: const [
              Choice<OrderChannel?>(null, 'All'),
              Choice(OrderChannel.app, 'From the app'),
              Choice(OrderChannel.phone, 'By phone'),
              Choice(OrderChannel.counter, 'Over the counter'),
            ],
            value: _channel,
            onChanged: (channel) => setState(() => _channel = channel),
          ),
        ),
      ),
      if (rows.isEmpty)
        const SliverToBoxAdapter(
          child: EmptyState(
            art: Spot(SpotKind.orders),
            title: 'Nothing finished yet',
            body: 'Delivered orders and sales over the counter are kept here.',
          ),
        )
      else
        _lazy(rows.length, (i) => rows[i]()),
    ];
  }

  List<Widget> _found(List<Order> orders) => [
    PageSliver(
      top: Gap.l,
      child: SliverToBoxAdapter(
        child: orders.isEmpty
            ? const EmptyState(
                art: Spot(SpotKind.search),
                title: 'No order matches that',
                body: 'Try the number on the bag, part of a name or a phone number.',
              )
            : Text(count(orders.length, 'order'), style: context.text.titleLarge),
      ),
    ),
    _lazy(orders.length, (i) => OrderCard(key: ValueKey(orders[i].id), orders[i])),
  ];

  Widget _lazy(int length, Widget Function(int i) build) => PageSliver(
    top: Gap.m,
    child: SliverList.separated(
      itemCount: length,
      separatorBuilder: (_, _) => const SizedBox(height: Gap.m),
      itemBuilder: (_, i) => build(i),
    ),
  );
}

/// A day in the list of finished orders, and what it brought in.
class _DayTitle extends StatelessWidget {
  const _DayTitle(this.orders, this.now);

  final List<Order> orders;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final day = orders.first.createdAt, sales = Sales.of(orders);
    // Orders of today can still be on their way, so this is less than its sales so far.
    final many = dayOf(day) == dayOf(now) ? '${sales.orders} done' : count(sales.orders, 'sale');
    final title = Semantics(
      header: true,
      child: Text(dayLabel(day, now), style: context.text.titleLarge),
    );
    final sum = Text('$many, ${sales.total}', style: context.text.bodySmall);
    if (isLargeText(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, sum]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: title),
        const SizedBox(width: Gap.m),
        sum,
      ],
    );
  }
}
