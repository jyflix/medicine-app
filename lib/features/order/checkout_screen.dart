import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/layout.dart';
import '../common/open_hours.dart';
import '../common/order_parts.dart';
import '../common/pickers.dart';
import '../common/when_picker.dart';
import 'widgets/basket_facts.dart';
import 'widgets/checkout_parts.dart';
import 'widgets/placing.dart';
import 'widgets/rx_block.dart';
import 'widgets/sending.dart';
import 'widgets/tip_picker.dart';

/// Where, when and how to pay, all chosen already. Most people only swipe.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

/// The rows that a tap opens. One is open at a time.
enum _Section { rx, when, pay, tip }

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _track = GlobalKey();

  /// What each item cost when this page opened, to point out what changed since.
  late final _pricesSeen = {
    for (final l in ref.read(cartViewProvider).lines) l.product.id: l.product.price,
  };

  late final Timer _minutes;
  _Section? _open;
  bool _wholeBill = false;

  /// The order that is on its way to the shop. It stays once it is placed, so that this page
  /// does not change any more while the next one takes over.
  SentOrder? _going;

  /// A code that the shop has refused, although it looked fine here: only the shop knows that a
  /// number has ordered before. Taking it off is the way on.
  String? _refused;

  @override
  void initState() {
    super.initState();
    _minutes = Timer.periodic(const Duration(seconds: 30), (_) {
      setState(() {});
      _keepTimePossible();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The answer may have got lost on an earlier visit, while the order went through.
      if (mounted && !_lookForOrder(ref.read(ordersProvider))) _keepTimePossible();
    });
  }

  @override
  void dispose() {
    _minutes.cancel();
    super.dispose();
  }

  /// The shop may close, and a chosen window may pass. Then the next possible time is
  /// chosen, and shown.
  void _keepTimePossible() {
    if (!mounted || _going != null || ref.read(sentOrderProvider) != null) return;
    final shop = ref.read(shopProvider);
    final now = ref.read(clockProvider)();
    final slot = ref.read(cartProvider).slot;
    final slots = slotsFrom(shop, now);
    final open = shop.openOn(now);
    final possible = slot == null ? open : slots.any((s) => s.start == slot.start);
    if (possible || slots.isEmpty) return;
    ref
        .read(cartProvider.notifier)
        .change((c) => c.copyWith(slot: () => open ? null : slots.first));
    setState(() => _open = _Section.when);
  }

  SentOrder _make(Cart cart, CartView view, Prescription? rx) {
    final now = ref.read(clockProvider)();
    final Bill(:couponCode, :pointsUsed, :total) = view.bill;
    final soon = DeliverySlot(
      kind: SlotKind.express,
      start: now,
      end: now.add(Duration(minutes: minutesTo(ref.read(shopProvider), view.address!))),
    );
    return (
      draft: OrderDraft(
        items: [for (final l in view.lines) CartItem(productId: l.product.id, qty: l.qty)],
        addressId: view.address!.id,
        slot: cart.slot ?? soon,
        payMethod: cart.payMethod,
        payWith: noteOf(cart, view),
        couponCode: couponCode,
        points: pointsUsed,
        useWallet: cart.useWallet,
        tip: cart.tip,
        prescriptionId: rx?.id,
        note: cart.note,
        expectedTotal: total,
      ),
      cart: cart,
      view: view,
      rx: rx,
      before: {for (final o in ref.read(ordersProvider)) o.id},
    );
  }

  Future<void> _order(Cart cart, CartView view, Prescription? rx) async {
    final order = ref.read(sentOrderProvider) ?? _make(cart, view, rx);
    setState(() => _going = order);
    // The track closes around the order first, even when the answer is instant.
    final closed = Future<void>.delayed(Motion.base * 1.2);
    final app = Navigator.of(context, rootNavigator: true);
    try {
      final placed = await ref.read(sentOrderProvider.notifier).send(order);
      await closed;
      if (mounted) return _celebrate(placed);
      _tellElsewhere(
        app,
        'Order ${placed.number} placed',
        icon: Icons.check_rounded,
        action: 'Track',
        path: Paths.customerOrder(placed.id),
      );
    } on Object catch (fault) {
      if (!mounted) {
        Haptics.error();
        return _tellElsewhere(
          app,
          'Order not placed',
          icon: Icons.priority_high_rounded,
          action: 'View',
          path: Paths.checkout,
        );
      }
      setState(() {
        _going = null;
        if (fault case AppFault(code: 'coupon')) _refused = order.draft.couponCode;
      });
      // It may have turned up by itself while we waited for the answer.
      if (_lookForOrder(ref.read(ordersProvider))) return;
      _keepTimePossible();
      rethrow;
    }
  }

  /// For somebody who went on while the shop was still answering.
  static void _tellElsewhere(
    NavigatorState app,
    String words, {
    required IconData icon,
    required String action,
    required String path,
  }) {
    if (!app.mounted) return;
    Toast.show(
      app.context,
      words,
      on: app.overlay,
      icon: icon,
      action: action,
      onAction: () => app.context.push<void>(path).ignore(),
    );
  }

  void _celebrate(Order order) {
    if (_track.currentContext?.findRenderObject() case final RenderBox track?) {
      ref
          .read(celebrationProvider.notifier)
          .play(context, order, track.localToGlobal(Offset.zero) & track.size);
    }
    context.go(Paths.orderPlaced(order.id));
  }

  /// After a lost answer the order may turn up by itself, once the connection is back.
  bool _lookForOrder(List<Order> orders) {
    if (_going != null) return false;
    final order = ref.read(sentOrderProvider.notifier).foundIn(orders);
    if (order == null) return false;
    setState(() => _going = ref.read(sentOrderProvider));
    ref.read(cartProvider.notifier).clear();
    _celebrate(order);
    return true;
  }

  void _toggle(_Section section) {
    Haptics.tick();
    setState(() => _open = _open == section ? null : section);
  }

  void _change(Cart Function(Cart) edit) => ref.read(cartProvider.notifier).change(edit);

  /// "Vitamin C 500: out of stock".
  static String _named(Product product, String trouble) =>
      '${product.name}: ${trouble[0].toLowerCase()}${trouble.substring(1)}';

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(shopProvider, (_, _) => _keepTimePossible())
      ..listen(ordersProvider, (_, orders) => _lookForOrder(orders));
    final waiting = ref.watch(sentOrderProvider);
    final sent = _going ?? waiting;
    final Cart cart = sent?.cart ?? ref.watch(cartProvider);
    final CartView view = sent?.view ?? ref.watch(cartViewProvider);
    final rx = sent == null ? ref.watch(basketRxProvider) : sent.rx;
    if (view.isEmpty) return const _Nothing();

    final shop = ref.watch(shopProvider);
    final now = ref.watch(clockProvider)();
    final trouble = sent == null ? ref.watch(troubleProvider) : const <String, Trouble>{};
    final address = view.address;
    final tooFar = address != null && !shop.delivers(address.at);
    final rxMissing = view.needsRx && rx == null;
    final repriced = [
      for (final l in view.lines)
        if (_pricesSeen[l.product.id] case final was? when was != l.product.price) (l.product, was),
    ];

    final rxState = rx?.stateFor(ref.watch(needingRxProvider).keys, ref.watch(findProductProvider));

    return AppPage(
      title: 'Checkout',
      onBack: () => context.canPop() ? context.pop() : context.go(Paths.cart),
      gap: 0,
      bottom: _bottom(
        cart: cart,
        view: view,
        rx: rx,
        frozen: sent != null,
        answerLost: _going == null && waiting != null,
        trouble: trouble,
        tooFar: tooFar,
      ),
      children: [
        Part(
          repriced.isEmpty
              ? null
              : HeadsUp(
                  icon: Icons.sell_outlined,
                  title: 'Prices changed',
                  text: [
                    for (final (p, was) in repriced) '${p.name} is now ${p.price} (was\u00a0$was)',
                  ].join('\n'),
                ),
        ),
        Part(
          trouble.isEmpty
              ? null
              : HeadsUp(
                  icon: Icons.inventory_2_outlined,
                  title: 'Basket changed',
                  text: [
                    for (final l in view.lines)
                      if (trouble[l.product.id] case final t?)
                        _named(l.product, troubleWords(l.product, t, view.lines, cart.slot, now)),
                  ].join('\n'),
                ),
        ),
        AbsorbPointer(
          absorbing: _going != null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Arrive(
                child: DeliveryPlan(
                  shop: shop,
                  address: address,
                  tooFar: tooFar,
                  children: [
                    FoldRow(
                      icon: Icons.schedule_rounded,
                      title: slotLabel(cart.slot, now),
                      subtitle: whenWords(cart.slot, tooFar ? null : address, shop, now),
                      open: _open == _Section.when,
                      onTap: () => _toggle(_Section.when),
                      child: WhenPicker(
                        shop: shop,
                        now: now,
                        slot: cart.slot,
                        onChanged: (slot) => _change((c) => c.copyWith(slot: () => slot)),
                      ),
                    ),
                    FoldRow(
                      icon: view.bill.payable.isZero ? PayMethod.wallet.icon : cart.payMethod.icon,
                      title: payTitle(cart, view),
                      subtitle: payWords(cart, view),
                      open: _open == _Section.pay,
                      onTap: () => _toggle(_Section.pay),
                      child: PayChoice(cart: cart, view: view, onChanged: _change),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.l),
              Part(view.needsRx && (rxMissing || _open == _Section.rx) ? const RxBlock() : null),
              Arrive(
                index: 1,
                child: PanelGroup(
                  children: [
                    if (view.needsRx && rx != null)
                      PanelRow(
                        icon: Icons.description_outlined,
                        title: 'Prescription',
                        subtitle: rx.patientName.isEmpty
                            ? rxState
                            : '${rx.patientName}, ${rxState?.toLowerCase()}',
                        open: _open == _Section.rx,
                        onTap: () => _toggle(_Section.rx),
                      ),
                    PanelRow(
                      icon: Icons.edit_note_rounded,
                      title: cart.note.isEmpty ? 'Add note' : 'Your note',
                      subtitle: cart.note.isEmpty ? null : cart.note,
                      onTap: () => _editNote(cart.note),
                    ),
                    FoldRow(
                      icon: Icons.volunteer_activism_outlined,
                      title: 'Tip your rider',
                      subtitle: _open == _Section.tip ? '100% for your rider' : null,
                      value: cart.tip.isPositive ? '${cart.tip}' : null,
                      open: _open == _Section.tip,
                      onTap: () => _toggle(_Section.tip),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                        child: TipPicker(
                          value: cart.tip,
                          onChanged: (tip) => _change((c) => c.copyWith(tip: tip)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.l),
              Part(
                _wholeBill
                    ? BillPanel(bill: view.bill, live: true, brief: true)
                    : ShortBill(view: view, onTap: () => setState(() => _wholeBill = true)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _addRx() async {
    final added = await addRx(context, ref);
    if (added != null && mounted) _change((c) => c.copyWith(prescriptionId: () => added.id));
  }

  Future<void> _editNote(String note) async {
    final words = await askText(
      context,
      title: note.isEmpty ? 'Add note' : 'Your note',
      hint: 'For the pharmacy or rider',
      confirm: 'Save',
      initial: note,
      required: false,
      maxLength: 300,
      suggestions: const ['Do not ring the bell', guardNote, 'Call me on arrival'],
    );
    if (words != null && mounted) _change((c) => c.copyWith(note: words));
  }

  /// The one thing to do next. When everything is right, that is to swipe.
  Widget _bottom({
    required Cart cart,
    required CartView view,
    required Prescription? rx,
    required bool frozen,
    required bool answerLost,
    required Map<String, Trouble> trouble,
    required bool tooFar,
  }) {
    final missing = ref.watch(shopProvider.select((s) => s.minOrder)) - view.bill.subtotal;
    final (String, VoidCallback)? fix = frozen
        ? null
        : trouble.isNotEmpty
        ? ('Update basket', () => ref.read(cartProvider.notifier).fixAll(trouble))
        : missing.isPositive
        ? ('Add $missing more to order', () => context.push<void>(Paths.search).ignore())
        : view.address == null
        ? ('Add address', () => context.push<void>(Paths.newAddress).ignore())
        : tooFar
        ? ('Change address', () => pickAddress(context).ignore())
        : view.needsRx && rx == null
        ? ('Upload prescription', () => _addRx().ignore())
        : _refused != null && _refused == view.bill.couponCode
        ? ('Remove coupon', () => _change((c) => c.copyWith(couponCode: () => null)))
        : cart.payMethod == PayMethod.wallet && view.bill.payable.isPositive
        ? (
            'Pay ${view.bill.payable} in cash',
            () => _change((c) => c.copyWith(payMethod: PayMethod.cash, useWallet: true)),
          )
        : null;
    final total = view.bill.total;
    return LayoutBuilder(
      builder: (context, box) {
        // Very large words and very large sums do not fit on the track beside the capsule, not
        // even in letters a fifth smaller. The amount then moves above it.
        final whole = 'Swipe to order, $total', room = box.maxWidth - 142;
        final onTrack = lineWidth(
          whole,
          context.text.labelLarge!,
          MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
        );
        final fits = onTrack * 0.8 <= room;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Unfold(
              child: answerLost
                  ? const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: HeadsUp(
                        icon: Icons.cloud_off_rounded,
                        title: 'No reply from the shop',
                        text: 'Swipe again. It will not be ordered twice.',
                      ),
                    )
                  : null,
            ),
            Unfold(child: fix == null && !fits ? TotalAbove(total) : null),
            Swap(
              key: _track,
              child: fix == null
                  ? SwipeToConfirm(
                      key: const ValueKey('swipe'),
                      label: fits
                          ? whole
                          : context.roomy
                          ? 'Swipe to order'
                          : 'Order',
                      done: 'Order placed',
                      onConfirmed: () => _order(cart, view, rx),
                    )
                  : CapsuleButton(key: ValueKey(fix.$1), label: fix.$1, onPressed: fix.$2),
            ),
          ],
        );
      },
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Checkout',
    onBack: () => context.canPop() ? context.pop() : context.go(Paths.customerHome),
    children: [
      EmptyState(
        art: const Spot(SpotKind.basket),
        title: 'Your basket is\u00a0empty',
        action: 'Start shopping',
        onAction: () => context.go(Paths.customerHome),
      ),
    ],
  );
}
