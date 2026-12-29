import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart' show globalRect;
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../staff/cautions.dart';
import '../staff/decisions.dart';
import '../staff/order_facts.dart';
import '../staff/order_sheets.dart';
import '../staff/order_steps.dart';
import '../staff/prescriptions.dart';
import '../staff/recalled_packs.dart';
import '../staff/refunds.dart';
import '../staff/scanner.dart';
import '../staff/shelves.dart';
import '../staff/step_button.dart';
import '../staff/unpack_bag.dart';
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
  final _rows = <String, GlobalKey<ShakerState>>{};

  /// Ticks that are on their way to the shop's records. They show at once.
  final _ticks = <String, bool>{};
  final _saving = <Future<void>>{};

  /// The bag has folded shut, so the code can come out.
  bool _shut = false;
  bool _codeOpen = false;
  Timer? _popCode;

  /// The rider has just typed the code, and the scooter fetches the bag.
  bool _leaving = false;

  /// The bag was closed, and somebody has opened it again.
  bool _reopened = false;

  @override
  void initState() {
    super.initState();
    final order = ref.read(backendProvider).db.find(Col.orders, widget.id);
    _shut = _codeOpen = order != null && order.allPacked && !order.hasRecalled;
  }

  @override
  void dispose() {
    _popCode?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// What lies in the bag. A pack that is recalled has to come out again, and so has one that
  /// must stay in the shop while the bag is still open.
  Set<String> _packed(Order order) {
    final stays = order.status == OrderStatus.accepted
        ? staysInShop(order, ref.read(findProductProvider))
        : const <String>{};
    return {
      for (final l in order.lines)
        if (!l.hasRecalled && !stays.contains(l.productId) && (_ticks[l.productId] ?? l.packed))
          l.productId,
    };
  }

  GlobalKey _pictureOf(String productId) => _pictures.putIfAbsent(productId, GlobalKey.new);

  GlobalKey<ShakerState> _rowOf(String productId) => _rows.putIfAbsent(productId, GlobalKey.new);

  Rect? _spotOf(String productId) {
    final context = _pictures[productId]?.currentContext;
    return context == null ? null : globalRect(context);
  }

  /// Shows the tick straight away. If the shop's rules refuse it, the pack hops back out.
  void _tick(Order order, OrderLine line, bool on) {
    if (on && line.hasRecalled) {
      _rowOf(line.productId).currentState?.play();
      attempt(context, () => _save(order, line, on)).ignore();
      return;
    }
    Haptics.tap();
    setState(() {
      _ticks[line.productId] = on;
      // From now on it closes by itself again, as soon as everything is inside.
      _reopened = false;
    });
    if (_packed(order).length == order.lines.length) _toTop();
    late final Future<void> work;
    work = _save(order, line, on)
        .catchError((Object error) {
          if (mounted) showFault(context, error);
        })
        .whenComplete(() {
          _saving.remove(work);
          // A later tap on the same line counts, not this one.
          if (mounted && _ticks[line.productId] == on) {
            setState(() => _ticks.remove(line.productId));
          }
        });
    _saving.add(work);
  }

  /// The shop may not know yet that the order was accepted a moment ago.
  Future<void> _save(Order order, OrderLine line, bool on) async {
    await ref.read(decisionsProvider.notifier).send();
    await ref.read(apiProvider).setLinePacked(order.id, line.productId, on);
  }

  /// A pack was held in front of the scanner. The right one goes into the bag, at a wrong one
  /// the row it was taken for shakes its head.
  void _onScan(Order order, String code) {
    final shelf = ref.read(shelvesProvider), found = byBarcode(shelf, code);
    final line = order.lines.where((l) => l.productId == found?.id).firstOrNull;
    if (line != null) {
      _show(line);
      if (!_packed(order).contains(line.productId)) return _tick(order, line, true);
      Haptics.tick();
      return Toast.show(context, '${line.name} is already in the bag');
    }
    final twins = {
      for (final p in shelf)
        if (found != null && p.isSameMedicine(found)) p.id,
    };
    final meant = order.lines.where((l) => twins.contains(l.productId)).firstOrNull;
    if (meant != null) _show(meant);
    for (final l in order.lines) {
      if (meant == null || l == meant) _rowOf(l.productId).currentState?.play();
    }
    Haptics.error();
    Toast.show(
      context,
      found == null
          ? 'Unknown barcode $code'
          : meant == null
          ? '${found.name} is not in this order'
          : 'This is ${found.name} by ${found.maker}',
      tone: Tone.bad,
    );
  }

  void _show(OrderLine line) {
    final row = _pictures[line.productId]?.currentContext;
    if (row == null) return;
    Scrollable.ensureVisible(
      row,
      alignment: 0.6,
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Motion.travel,
    ).ignore();
  }

  void _toTop() {
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    if (Motion.reduced(context)) return _scroll.jumpTo(0);
    _scroll.animateTo(0, duration: Motion.slow, curve: Motion.travel).ignore();
  }

  void _onShut(bool shut) {
    setState(() => _shut = shut);
    _popCode?.cancel();
    if (!shut || _codeOpen) return;
    _popCode = Timer(const Duration(milliseconds: 420), () => setState(() => _codeOpen = true));
  }

  Future<void> _finish(Order order) async {
    // The last ticks may still be on their way.
    if (_saving.isNotEmpty) await Future.wait([..._saving]);
    if (mounted) ref.read(decisionsProvider.notifier).pack(context, order);
  }

  /// Lets the bag be fetched in front of the eyes of whoever packed it, or lets it open again.
  void _onStep(Order? before, Order? now) {
    final opens = before?.status == OrderStatus.packed && now?.status == OrderStatus.accepted;
    if (opens || _reopened && now?.status != OrderStatus.accepted) {
      setState(() => _reopened = opens);
      _toTop();
    }
    if (before?.status != OrderStatus.packed || now?.status != OrderStatus.pickedUp) return;
    if (Motion.reduced(context) || !TickerMode.valuesOf(context).enabled) return;
    setState(() => _leaving = true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Order?>(orderNowProvider(widget.id), _onStep);
    final order = ref.watch(orderNowProvider(widget.id));
    if (order == null) {
      return AppPage(
        title: 'Order',
        children: [
          EmptyState(
            art: const Spot(SpotKind.search),
            title: 'Order not found',
            action: 'View orders',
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
    return AppPage(
      title: _nameOf(order),
      subtitle: '${order.number}, ${midSentence(dayTimeLabel(order.createdAt, now))}',
      actions: [if (order.customer.phone.isNotEmpty) _call(order)],
      children: [
        if (order.status.isFailed) Arrive(child: OverPanel(order)),
        Arrive(index: 1, child: SaleReceipt(order)),
        if (order.refunds.isNotEmpty)
          Arrive(
            index: 2,
            child: Panel(child: RefundList(order, now: now)),
          ),
        if (order.needsRx) Arrive(index: 2, child: RegisterFacts(order)),
        Arrive(index: 3, child: SaleActions(order)),
      ],
    );
  }

  static String _nameOf(Order order) =>
      order.customer.name.isEmpty ? walkInCustomer : order.customer.name;

  Widget _call(Order order) => RoundButton(
    icon: Icons.call_outlined,
    label: 'Call ${customerOf(order)}',
    onTap: () => Launch.call(context, order.customer.phone),
  );

  Widget _delivery(Order order) {
    final now = ref.watch(clockProvider)(), me = ref.watch(meProvider);
    final rx = ref.watch(prescriptionNowProvider(order.prescriptionId));
    final find = ref.watch(findProductProvider);
    final gate = rxGateOf(order, rx, ref.watch(roleProvider), find);
    final customer = ref.row(Col.users, order.customer.id);
    final family = customer?.patients ?? const <Patient>[];
    final shelf = {for (final p in ref.rows(Col.products)) p.id: p};
    final status = order.status, packed = _packed(order);
    final early = status == OrderStatus.placed || status == OrderStatus.accepted;
    final inShop = early || status == OrderStatus.packed;
    final hasBag = inShop && status != OrderStatus.placed || _leaving;
    final onRoad = status == OrderStatus.pickedUp || status == OrderStatus.arrived;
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
        _ when hasBag && _shut && order.pickupCode != null => PickupPanel(
          key: const ValueKey('code'),
          order: order,
          open: _codeOpen,
          used: _leaving,
        ),
        _ when order.comingBack => BagComesBack(order, key: const ValueKey('back')),
        _ when status.isDone => OverPanel(order, key: const ValueKey('over')),
        _ => null,
      }),
      _Block(onRoad && !_leaving ? RoadPanel(order) : null),
      _Block(
        // While it is being packed, a rider only matters once they stand there and wait.
        status == OrderStatus.packed || onRoad || early && order.riderHereAt != null
            ? PanelGroup(
                children: [
                  RiderLine(order),
                  if (status == OrderStatus.packed) ...[PrintBill(order, rx), ReopenBag(order)],
                ],
              )
            : null,
      ),
      _Block(
        inShop && gate != RxGate.open
            ? RxStop(order: order, gate: gate, rx: rx, key: ValueKey((gate, rx?.id)))
            : null,
      ),
      _Block(
        !order.hasRecalled
            ? null
            : inShop
            ? RecalledPacks(order)
            : onRoad
            ? RecalledOnRoad(order)
            : null,
      ),
      _Block(
        inShop && (cautions.isNotEmpty || familyAllergies(family).isNotEmpty)
            ? CautionList(cautions: cautions, family: family)
            : null,
      ),
      _Block(status.isOpen && order.customerNote.isNotEmpty ? CustomerNote(order) : null),
      const _Heading('Items'),
      _Block(
        PackingList(
          lines: order.lines,
          packed: packed,
          pictureOf: _pictureOf,
          shakerOf: _rowOf,
          kindOf: (line) => _kindOf(line, shelf),
          batches: status != OrderStatus.placed,
          flagged: {for (final c in cautions) ...c.productIds},
          stays: early ? staysInShop(order, find) : const {},
          asked: askedIn(order, find),
          onTakeOff: (line) => _takeOff(order, line),
          onTick: status == OrderStatus.accepted ? (line, on) => _tick(order, line, on) : null,
          onMissing: (line) => takeOffOrder(context, order, productId: line.productId),
        ),
      ),
      _Block(
        early
            ? Center(
                child: CapsuleButton(
                  label: 'Item not available',
                  icon: Icons.remove_shopping_cart_outlined,
                  small: true,
                  expand: false,
                  tone: ButtonTone.soft,
                  onPressed: () => takeOffOrder(context, order).ignore(),
                ),
              )
            : null,
      ),
      const _Heading('Delivery'),
      _Block(DeliveryGroup(order)),
      // While it has to be reviewed first, it stands at the top.
      if (order.needsRx &&
          (rx == null ? status == OrderStatus.delivered : !inShop || gate != RxGate.pending)) ...[
        const _Heading('Prescription'),
        _Block(rx == null ? RegisterFacts(order) : RxLine(rx)),
      ],
      const _Heading('Bill'),
      _Block(BillBlock(order, rx)),
      if (!status.isFailed && order.refunds.isNotEmpty)
        _Block(Panel(child: RefundList(order, now: now))),
      const _Heading('Order updates'),
      _Block(
        Panel(
          child: OrderTimeline(
            order: order,
            me: me?.id,
            now: now,
            nameOf: (id) => ref.row(Col.users, id)?.name,
          ),
        ),
      ),
      _Block(status.isOpen ? OrderActions(order) : null),
    ];

    // What is not there takes no turn, or the others would leave a hole while they come in.
    var turn = 0;
    final page = AppPage(
      controller: _scroll,
      title: _nameOf(order),
      subtitle: [order.number, ?_about(order, now)].join(', '),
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
      bottom: inShop ? _next(order, gate, packed, find) : null,
      slivers: [
        BagHeader(
          !hasBag
              ? null
              : PackingBag(
                  order: order,
                  packed: packed,
                  spotOf: _spotOf,
                  isHeldOpen: _reopened,
                  onShut: _onShut,
                  leaves: _leaving,
                  onGone: () => setState(() => _leaving = false),
                ),
        ),
        PageSliver(
          child: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final block in blocks)
                  Arrive(
                    index: block is _Block && block.child == null ? turn : turn++,
                    child: block,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    return ScanListener(
      onScan: status == OrderStatus.accepted ? (code) => _onScan(order, code) : null,
      child: page,
    );
  }

  /// What is special about an order: that it is for later, or from another day, or came by phone.
  static String? _about(Order order, DateTime now) => switch (order) {
    _ when Stage.of(order) == Stage.done =>
      DateUtils.isSameDay(order.createdAt, now)
          ? null
          : midSentence(dayLabel(order.createdAt, now)),
    _ when order.isScheduled => midSentence(slotLabel(order.slot, now)),
    _ => order.byPhone ? 'by phone' : null,
  };

  /// What tells [line] from others of its name on the [shelf]: who makes it, or else how much is in
  /// a pack.
  static String _kindOf(OrderLine line, Map<String, Product> shelf) {
    // A line may come without its maker. Then the shelf knows it.
    final maker = line.maker.isEmpty ? shelf[line.productId]?.maker ?? '' : line.maker;
    final others = shelf.values.where((p) => p.name == line.name && p.id != line.productId);
    final byMaker = maker.isNotEmpty && others.any((p) => p.maker != maker);
    return [
      if (byMaker) maker,
      if (!byMaker || others.any((p) => p.maker == maker)) packOf(line),
    ].join(', ');
  }

  Future<void> _takeOff(Order order, OrderLine line) =>
      takeOffOrder(context, order, productId: line.productId, title: removeItem);

  /// What comes next. The button never moves, only its words change.
  Widget _next(Order order, RxGate gate, Set<String> packed, FindProduct find) {
    final left = order.lines.length - packed.length, stays = staysInShop(order, find);
    // For an item that is missing the customer chooses, not the shop.
    final asked = packed.contains(order.offer?.productId) ? null : order.offer?.productId;
    final toTick = order.status == OrderStatus.placed
        ? const <OrderLine>[]
        : order.lines.where(
            (l) =>
                !l.hasRecalled &&
                l.productId != asked &&
                !stays.contains(l.productId) &&
                !packed.contains(l.productId),
          );
    return switch (NextStep.of(order, gate, find)) {
      NextStep.check => StepButton(
        step: NextStep.check,
        label: 'Review prescription',
        icon: Icons.description_outlined,
        onPressed: () => openPrescription(context, order.prescriptionId!, fromOrder: true),
      ),
      NextStep.accept => StepButton(
        step: NextStep.accept,
        label: 'Accept order',
        onPressed: () => ref.read(decisionsProvider.notifier).accept(context, order),
      ),
      NextStep.pack || NextStep.swap || NextStep.takeOff when toTick.isNotEmpty => StepButton(
        step: 'ticking',
        label: '${count(left, 'item')} left',
        tone: ButtonTone.soft,
        onPressed: () => _show(toTick.first),
      ),
      NextStep.swap => StepButton(
        step: NextStep.swap,
        label: 'Swap batch',
        icon: Icons.swap_horiz_rounded,
        onPressed: () => swapRecalled(context, ref, order),
      ),
      NextStep.takeOff => () {
        final line = order.lines.firstWhere((l) => stays.contains(l.productId));
        return StepButton(
          step: NextStep.takeOff,
          label: removeItem,
          onPressed: () => _takeOff(order, line).ignore(),
        );
      }(),
      NextStep.pack when asked != null => StepButton(
        step: 'asked',
        label: 'Waiting for ${customerOf(order)}',
        onPressed: null,
      ),
      NextStep.pack => StepButton(
        step: NextStep.pack,
        label: 'Mark as packed',
        icon: Icons.shopping_bag_rounded,
        onPressed: () => _finish(order),
      ),
      NextStep.give => StepButton(
        step: NextStep.give,
        label: 'Assign rider',
        icon: Icons.two_wheeler_rounded,
        onPressed: () => unawaited(giveToRider(context, order)),
      ),
      NextStep.wait => StepButton(
        step: NextStep.wait,
        label: order.status == OrderStatus.placed
            ? 'Waiting for ${customerOf(order)}'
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
