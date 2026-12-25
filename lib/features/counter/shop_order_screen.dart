import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../app/reveal.dart' show globalRect;
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../staff/cautions.dart';
import '../staff/order_facts.dart';
import '../staff/order_sheets.dart';
import '../staff/order_steps.dart';
import '../staff/prescriptions.dart';
import '../staff/step_button.dart';
import 'widgets/order_top.dart';
import 'widgets/packing_bag.dart';
import 'widgets/packing_list.dart';

/// One order at the counter, from the first yes until it is over. The bag at the top fills
/// up while the items are ticked off, and the button at the bottom always does what comes
/// next.
class ShopOrderScreen extends StatelessWidget {
  const ShopOrderScreen({super.key, required this.id});

  final String id;

  @override
  // Going straight from one order to another must not bring the ticks along.
  Widget build(BuildContext context) => _OrderPage(key: ValueKey(id), id: id);
}

class _OrderPage extends ConsumerStatefulWidget {
  const _OrderPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<_OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends ConsumerState<_OrderPage> {
  final _scroll = ScrollController();

  /// The picture of each item in the list, where its pack sets off.
  final _pictures = <String, GlobalKey>{};

  /// Ticks that are on their way to the shop's records. They show at once.
  final _ticks = <String, bool>{};
  final _saving = <Future<void>>{};

  /// Whether the packing starts while this page is open, so that the bag makes an entrance.
  bool _sawItNew = false;

  /// The bag has folded shut, so the code can come out.
  bool _shut = false;
  bool _codeOpen = false;
  Timer? _popCode;

  @override
  void initState() {
    super.initState();
    final order = ref.read(backendProvider).db.find(Col.orders, widget.id);
    _sawItNew = order?.status == OrderStatus.placed;
    _shut = _codeOpen = order?.allPacked ?? false;
  }

  @override
  void dispose() {
    _popCode?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Set<String> _packed(Order order) => {
    for (final l in order.lines)
      if (_ticks[l.productId] ?? l.packed) l.productId,
  };

  GlobalKey _pictureOf(String productId) => _pictures.putIfAbsent(productId, GlobalKey.new);

  Rect? _spotOf(String productId) {
    final context = _pictures[productId]?.currentContext;
    return context == null ? null : globalRect(context);
  }

  /// Shows the tick straight away. If the shop's rules refuse it, the pack hops back out.
  void _tick(Order order, OrderLine line, bool on) {
    Haptics.tap();
    setState(() => _ticks[line.productId] = on);
    if (_packed(order).length == order.lines.length) _toTop();
    late final Future<void> work;
    work = ref
        .read(apiProvider)
        .setLinePacked(order.id, line.productId, on)
        .then<void>((_) {}, onError: (Object error) => mounted ? showFault(context, error) : null)
        .whenComplete(() {
          _saving.remove(work);
          // A later tap on the same line counts, not this one.
          if (mounted && _ticks[line.productId] == on) {
            setState(() => _ticks.remove(line.productId));
          }
        });
    _saving.add(work);
  }

  void _toTop() {
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    if (Motion.reduced(context)) return _scroll.jumpTo(0);
    _scroll.animateTo(0, duration: Motion.slow, curve: Motion.travel).ignore();
  }

  /// Goes to the first item that is not in the bag yet.
  void _toNextItem(Order order, Set<String> packed) {
    final line = order.lines.firstWhere((l) => !packed.contains(l.productId));
    final row = _pictures[line.productId]?.currentContext;
    if (row == null) return;
    Scrollable.ensureVisible(
      row,
      alignment: 0.6,
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Motion.travel,
    ).ignore();
  }

  void _onShut(bool shut) {
    setState(() => _shut = shut);
    _popCode?.cancel();
    if (!shut || _codeOpen) return;
    _popCode = Timer(const Duration(milliseconds: 420), () => setState(() => _codeOpen = true));
  }

  Future<void> _finish(Order order) async {
    // The last ticks may still be on their way.
    await Future.wait([..._saving]);
    await ref.read(apiProvider).packOrder(order.id);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.row(Col.orders, widget.id);
    if (order == null) {
      return AppPage(
        title: 'Order',
        children: [
          EmptyState(
            art: const Spot(SpotKind.search),
            title: 'This order is no longer here',
            body: 'The message that led here may be an old one.',
            action: 'See all orders',
            onAction: () => context.go(Paths.shopOrders),
          ),
        ],
      );
    }
    return order.isCounter ? _sale(order) : _delivery(order);
  }

  /// A sale over the counter is over the moment it is made, so this is its receipt.
  Widget _sale(Order order) {
    final now = ref.watch(clockProvider)();
    final name = order.customer.name;
    return AppPage(
      title: order.number,
      subtitle:
          '${name.isEmpty ? 'Walk-in customer' : name}, ${dayTimeLabel(order.createdAt, now)}',
      actions: [if (order.customer.phone.isNotEmpty) _call(order)],
      children: [
        if (order.status.isFailed) Arrive(child: OverPanel(order)),
        Arrive(index: 1, child: SaleReceipt(order)),
        if (order.needsRx) Arrive(index: 2, child: RegisterFacts(order)),
        Arrive(index: 3, child: MoreActions(order: order, rx: null)),
      ],
    );
  }

  Widget _call(Order order) => RoundButton(
    icon: Icons.call_outlined,
    label: 'Call ${customerOf(order)}',
    onTap: () => Launch.call(context, order.customer.phone),
  );

  Widget _delivery(Order order) {
    final now = ref.watch(clockProvider)(), me = ref.watch(meProvider);
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    final gate = rxGateOf(order, rx, ref.watch(roleProvider));
    final customer = ref.row(Col.users, order.customer.id);
    final family = customer?.patients ?? const <Patient>[];
    final shelf = {for (final p in ref.rows(Col.products)) p.id: p};
    final status = order.status, packed = _packed(order);
    final early = status == OrderStatus.placed || status == OrderStatus.accepted;
    final inShop = early || status == OrderStatus.packed;
    final cautions = inShop
        ? cautionsFor(
            [for (final l in order.lines) ?shelf[l.productId]],
            family: family,
            patient: rx?.patientName ?? '',
            catalogue: shelf.values,
          )
        : const <Caution>[];
    final unread =
        ref
            .watch(threadsProvider)
            .where((t) => t.orderId == order.id)
            .firstOrNull
            ?.unreadFor(me?.id ?? '') ??
        0;

    final blocks = <Widget>[
      _Block(switch (status) {
        OrderStatus.placed => WaitingPanel(order, key: const ValueKey('waiting')),
        OrderStatus.accepted || OrderStatus.packed when _shut && order.pickupCode != null => Column(
          key: const ValueKey('code'),
          children: [
            PickupPanel(order: order, open: _codeOpen),
            if (status == OrderStatus.packed) ...[
              const SizedBox(height: Gap.m),
              PanelGroup(children: [RiderLine(order)]),
            ],
          ],
        ),
        OrderStatus.pickedUp ||
        OrderStatus.arrived => RoadPanel(order, key: const ValueKey('road')),
        _ when status.isDone => OverPanel(order, key: const ValueKey('over')),
        _ => null,
      }),
      _Block(
        inShop && gate != RxGate.open
            ? RxStop(order: order, gate: gate, rx: rx, key: ValueKey((gate, rx?.id)))
            : null,
      ),
      _Block(
        inShop && (cautions.isNotEmpty || familyAllergies(family).isNotEmpty)
            ? CautionList(cautions: cautions, family: family)
            : null,
      ),
      _Block(status.isOpen && order.customerNote.isNotEmpty ? CustomerNote(order) : null),
      _Block(
        status == OrderStatus.accepted
            ? PackingList(
                key: const ValueKey('packing'),
                lines: order.lines,
                packed: packed,
                pictureOf: _pictureOf,
                flagged: {for (final c in cautions) ...c.productIds},
                onTick: (line, on) => _tick(order, line, on),
                onMissing: (line) => takeOffOrder(context, order, productId: line.productId),
              )
            : OrderLinesPanel(key: const ValueKey('lines'), lines: order.lines),
      ),
      _Block(
        early
            ? PanelGroup(
                children: [
                  PanelRow(
                    icon: Icons.remove_shopping_cart_outlined,
                    title: 'Something is not available',
                    onTap: () => takeOffOrder(context, order),
                  ),
                ],
              )
            : null,
      ),
      const _Heading('Delivery'),
      _Block(DeliveryGroup(order)),
      if (order.needsRx && (rx != null || status == OrderStatus.delivered)) ...[
        const _Heading('Prescription'),
        _Block(rx == null ? RegisterFacts(order) : RxLine(rx)),
      ],
      const _Heading('Payment'),
      _Block(PaymentBlock(order)),
      _Block(MoreActions(order: order, rx: rx)),
      const _Heading('What happened'),
      Panel(
        child: OrderTimeline(
          order: order,
          me: me?.id,
          now: now,
          nameOf: (id) => ref.row(Col.users, id)?.name,
        ),
      ),
    ];

    return AppPage(
      controller: _scroll,
      title: order.number,
      subtitle: '${order.customer.name}, ${_about(order, now)}',
      actions: [
        if (customer != null)
          RoundButton(
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Message ${customerOf(order)}',
            badge: unread,
            onTap: () => openOrderChat(context, ref, order.id),
          ),
        if (order.customer.phone.isNotEmpty) _call(order),
      ],
      bottom: inShop ? _next(order, gate, packed) : null,
      slivers: [
        if (status == OrderStatus.accepted || status == OrderStatus.packed)
          BagHeader(
            grows: _sawItNew,
            child: PackingBag(order: order, packed: packed, spotOf: _spotOf, onShut: _onShut),
          ),
        PageSliver(
          child: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, block) in blocks.indexed)
                  i < 6 ? Arrive(index: i, child: block) : block,
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _about(Order order, DateTime now) => switch (Stage.of(order)) {
    Stage.done => midSentence(dayLabel(order.createdAt, now)),
    Stage.road => '${distanceLabel(order.distanceKm)} away',
    _ => midSentence(slotLabel(order.slot, now)),
  };

  /// What comes next. The button never moves, only its words change.
  Widget _next(Order order, RxGate gate, Set<String> packed) {
    final api = ref.read(apiProvider);
    final left = order.lines.length - packed.length;
    return switch (NextStep.of(order, gate)) {
      NextStep.check => StepButton(
        step: NextStep.check,
        label: 'Check prescription',
        icon: Icons.description_outlined,
        onPressed: () => openPrescription(context, order.prescriptionId!, fromOrder: true),
      ),
      NextStep.accept => StepButton(
        step: NextStep.accept,
        label: 'Accept order',
        onPressed: () => api.acceptOrder(order.id),
      ),
      NextStep.pack when left > 0 => StepButton(
        step: 'ticking',
        label: '${count(left, 'item')} left',
        tone: ButtonTone.soft,
        onPressed: () => _toNextItem(order, packed),
      ),
      NextStep.pack => StepButton(
        step: NextStep.pack,
        label: 'Packed',
        icon: Icons.shopping_bag_rounded,
        onPressed: () => _finish(order),
      ),
      NextStep.give => StepButton(
        step: NextStep.give,
        label: 'Give to rider',
        icon: Icons.two_wheeler_rounded,
        onPressed: () => unawaited(giveToRider(context, order)),
      ),
      NextStep.wait => StepButton(
        step: NextStep.wait,
        label: order.status == OrderStatus.placed
            ? 'Waiting for a prescription'
            : 'Waiting for ${firstNameOf(order.rider?.name ?? '', unknown: 'the rider')}',
        onPressed: null,
      ),
    };
  }
}

/// A block of the page that folds open and shut as the order moves on.
class _Block extends StatelessWidget {
  const _Block(this.child);

  final Widget? child;

  @override
  Widget build(BuildContext context) => Unfold(
    child: switch (child) {
      null => null,
      final child => Padding(
        key: child.key,
        padding: const EdgeInsets.only(bottom: Gap.l),
        child: child,
      ),
    },
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.m),
    child: SectionTitle(words),
  );
}
