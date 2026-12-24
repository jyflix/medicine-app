import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../common/pickers.dart';
import 'widgets/basket_facts.dart';
import 'widgets/layout.dart';
import 'widgets/placing.dart';
import 'widgets/rx_block.dart';
import 'widgets/tip_picker.dart';
import 'widgets/when_picker.dart';

/// Where, when and how to pay, all chosen already. Most people only swipe.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

/// An order as it was sent, kept until the shop has answered.
///
/// When the answer gets lost on the way, the order may still exist. The server recognises
/// the very same order when it comes again and answers with the first one, so another try
/// sends [draft] as it is, however prices or the clock have moved since.
typedef _Sent = ({
  OrderDraft draft,
  Cart cart,
  CartView view,
  Prescription? rx,
  Set<String> before,
});

enum _Section { rx, when, pay }

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _track = GlobalKey();

  /// What each item cost when this page opened, to point out what changed since.
  late final _pricesSeen = {
    for (final l in ref.read(cartViewProvider).lines) l.product.id: l.product.price,
  };

  late final Timer _minutes;
  _Section? _open;
  bool _wholeBill = false;
  _Sent? _sent;
  bool _sending = false;
  bool _answerLost = false;
  bool _placed = false;

  @override
  void initState() {
    super.initState();
    _minutes = Timer.periodic(const Duration(seconds: 30), (_) {
      setState(() {});
      _keepTimePossible();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepTimePossible());
  }

  @override
  void dispose() {
    _minutes.cancel();
    super.dispose();
  }

  /// The shop may close, and a chosen window may pass. Then the next possible time is
  /// chosen, and shown.
  void _keepTimePossible() {
    if (!mounted || _sent != null) return;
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

  Future<void> _order(Cart cart, CartView view, Prescription? rx) async {
    final now = ref.read(clockProvider)();
    final sent = _sent ??= (
      draft: OrderDraft(
        items: [for (final l in view.lines) CartItem(productId: l.product.id, qty: l.qty)],
        addressId: view.address!.id,
        slot:
            cart.slot ??
            DeliverySlot(
              kind: SlotKind.express,
              start: now,
              end: now.add(Duration(minutes: _minutesTo(view.address!))),
            ),
        payMethod: cart.payMethod,
        couponCode: view.bill.couponCode,
        points: view.bill.pointsUsed,
        useWallet: cart.useWallet,
        tip: cart.tip,
        prescriptionId: rx?.id,
        note: cart.note,
        expectedTotal: view.bill.total,
      ),
      cart: cart,
      view: view,
      rx: rx,
      before: {for (final o in ref.read(ordersProvider)) o.id},
    );
    setState(() => _sending = true);
    // The track closes around the order first, even when the answer is instant.
    final closed = Future<void>.delayed(Motion.base * 1.2);
    try {
      final order = await ref.read(apiProvider).placeOrder(sent.draft);
      await closed;
      if (mounted) _celebrate(order);
    } on Object catch (error) {
      if (!mounted) return;
      final lost = error is! AppFault || error.code == 'offline' || error.code == 'no-answer';
      setState(() {
        _sending = false;
        _answerLost = lost;
        if (!lost) _sent = null;
      });
      _keepTimePossible();
      rethrow;
    }
  }

  void _celebrate(Order order) {
    setState(() {
      _placed = true;
      _sending = false;
      _answerLost = false;
    });
    if (_track.currentContext?.findRenderObject() case final RenderBox track?) {
      ref
          .read(celebrationProvider.notifier)
          .play(context, order, track.localToGlobal(Offset.zero) & track.size);
    }
    context.go(Paths.orderPlaced(order.id));
    ref.read(cartProvider.notifier).clear();
  }

  /// After a lost answer the order may turn up by itself once the connection is back.
  void _lookForOrder(List<Order> orders) {
    final sent = _sent;
    if (!_answerLost || _sending || sent == null) return;
    final wanted = {for (final i in sent.draft.items) i.productId: i.qty};
    final order = orders
        .where((o) => !sent.before.contains(o.id))
        .where((o) => mapEquals({for (final l in o.lines) l.productId: l.qty}, wanted))
        .firstOrNull;
    if (order != null) _celebrate(order);
  }

  /// Minutes until an order leaves the shop and reaches [address], as the shop plans it.
  /// Roads are about a third longer than a straight line.
  int _minutesTo(Address address) =>
      10 + etaMinutes(ref.read(shopProvider).at.kmTo(address.at) * 1.35);

  void _toggle(_Section section) {
    Haptics.tick();
    setState(() => _open = _open == section ? null : section);
  }

  void _change(Cart Function(Cart) edit) => ref.read(cartProvider.notifier).change(edit);

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(shopProvider, (_, _) => _keepTimePossible())
      ..listen(ordersProvider, (_, orders) => _lookForOrder(orders))
      ..listen(cartProvider, (_, _) {
        // Somebody who changes their order after a lost answer means a new one.
        if (_sent == null || _sending || _placed) return;
        setState(() {
          _sent = null;
          _answerLost = false;
        });
      });
    final liveCart = ref.watch(cartProvider);
    final liveView = ref.watch(cartViewProvider);
    final liveRx = ref.watch(basketRxProvider);
    final sent = _sent;
    final cart = sent?.cart ?? liveCart;
    final view = sent?.view ?? liveView;
    final rx = sent == null ? liveRx : sent.rx;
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

    return AppPage(
      title: 'Checkout',
      gap: 0,
      bottom: _bottom(
        cart: cart,
        view: view,
        rx: rx,
        frozen: sent != null,
        trouble: trouble,
        tooFar: tooFar,
      ),
      children: [
        Part(
          repriced.isEmpty
              ? null
              : _Notice(
                  icon: Icons.sell_outlined,
                  title: 'Prices changed',
                  text: [
                    for (final (p, was) in repriced) '${p.name} is now ${p.price}, it was $was.',
                  ].join('\n'),
                ),
        ),
        Part(
          trouble.isEmpty
              ? null
              : _Notice(
                  icon: Icons.inventory_2_outlined,
                  title: 'Your basket needs a look',
                  text: [
                    for (final l in view.lines)
                      if (trouble[l.product.id] case final t?)
                        '${l.product.name}: '
                            '${inSentence(troubleWords(l.product, t, view.lines, cart.slot, now))}',
                  ].join('\n'),
                ),
        ),
        AbsorbPointer(
          absorbing: _sending || _placed,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Arrive(
                child: _Plan(
                  shop: shop,
                  address: address,
                  tooFar: tooFar,
                  children: [
                    _FoldRow(
                      icon: Icons.schedule_rounded,
                      title: cart.slot == null ? 'As soon as possible' : slotLabel(cart.slot, now),
                      subtitle: _whenWords(cart.slot, address, shop, now),
                      open: _open == _Section.when,
                      onTap: () => _toggle(_Section.when),
                      child: WhenPicker(
                        shop: shop,
                        now: now,
                        slot: cart.slot,
                        onChanged: (slot) => _change((c) => c.copyWith(slot: () => slot)),
                      ),
                    ),
                    _FoldRow(
                      icon: view.bill.payable.isZero ? PayMethod.wallet.icon : cart.payMethod.icon,
                      title: _payTitle(cart, view),
                      subtitle: _payWords(cart, view),
                      open: _open == _Section.pay,
                      onTap: () => _toggle(_Section.pay),
                      child: _PayChoice(cart: cart, view: view, onChanged: _change),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.l),
              Part(view.needsRx && (rxMissing || _open == _Section.rx) ? const RxBlock() : null),
              Arrive(
                index: 1,
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tip your rider', style: context.text.titleMedium),
                      Text('All of it goes to them.', style: context.text.bodySmall),
                      const SizedBox(height: 8),
                      TipPicker(
                        value: cart.tip,
                        onChanged: (tip) => _change((c) => c.copyWith(tip: tip)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Gap.l),
              Arrive(
                index: 2,
                child: PanelGroup(
                  children: [
                    if (view.needsRx && rx != null)
                      PanelRow(
                        icon: Icons.description_outlined,
                        title: 'Prescription for ${rx.patientName}',
                        subtitle: rx.status.label,
                        onTap: () => _toggle(_Section.rx),
                      ),
                    PanelRow(
                      icon: Icons.edit_note_rounded,
                      title: cart.note.isEmpty ? 'Add a note' : 'Your note',
                      subtitle: cart.note.isEmpty ? 'Which bell to ring, for example' : cart.note,
                      onTap: () => _editNote(cart.note),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.l),
              Part(
                _wholeBill
                    ? BillPanel(bill: view.bill, live: true)
                    : _ShortBill(view: view, onTap: () => setState(() => _wholeBill = true)),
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
      title: 'A note for this order',
      hint: 'For the shop or the rider',
      confirm: 'Save the note',
      initial: note,
      required: false,
      maxLength: 300,
      suggestions: const [
        'Please do not ring the bell',
        'Leave it with the guard',
        'Call me when you are here',
      ],
    );
    if (words != null && mounted) _change((c) => c.copyWith(note: words));
  }

  String _whenWords(DeliverySlot? slot, Address? address, ShopSettings shop, DateTime now) {
    if (slot != null) {
      if (!shop.openOn(now)) return 'The shop is closed now. This is the time you chose.';
      return shop.expressFee.isPositive
          ? 'Without the ${shop.expressFee} express fee'
          : 'Two hours';
    }
    if (address == null) return 'Usually within the hour';
    // Rounded, because a promise to the minute would be made up.
    final minutes = (_minutesTo(address) / 5).round() * 5;
    return 'About $minutes min, around ${clockLabel(now.add(Duration(minutes: minutes)))}';
  }

  static String _payTitle(Cart cart, CartView view) => view.bill.payable.isZero
      ? 'Paid from your wallet'
      : switch (cart.payMethod) {
          PayMethod.cash => 'Cash at the door',
          PayMethod.upi => 'UPI at the door',
          PayMethod.card => 'Card at the door',
          PayMethod.wallet => 'Wallet',
        };

  static String _payWords(Cart cart, CartView view) {
    final Bill(:payable, :walletUsed) = view.bill;
    if (payable.isZero) return 'Leaves you ${view.wallet - walletUsed}';
    final door = switch (cart.payMethod) {
      PayMethod.cash => 'Keep $payable ready',
      PayMethod.upi => 'The rider shows a QR code for $payable',
      PayMethod.card => 'The rider brings the card machine',
      PayMethod.wallet => 'Your wallet is $payable short',
    };
    return walletUsed.isPositive && cart.payMethod != PayMethod.wallet
        ? '$door, after $walletUsed from your wallet'
        : door;
  }

  /// The one thing to do next. When everything is right, that is to swipe.
  Widget _bottom({
    required Cart cart,
    required CartView view,
    required Prescription? rx,
    required bool frozen,
    required Map<String, Trouble> trouble,
    required bool tooFar,
  }) {
    final missing = ref.watch(shopProvider.select((s) => s.minOrder)) - view.bill.subtotal;
    final (String, VoidCallback)? fix = frozen
        ? null
        : trouble.isNotEmpty
        ? ('Update the basket', () => ref.read(cartProvider.notifier).fixAll(trouble))
        : missing.isPositive
        ? ('Add $missing more to order', () => context.push<void>(Paths.search).ignore())
        : view.address == null
        ? ('Add your address', () => context.push<void>(Paths.newAddress).ignore())
        : tooFar
        ? ('Choose another address', () => pickAddress(context).ignore())
        : view.needsRx && rx == null
        ? ('Add a prescription', () => _addRx().ignore())
        : cart.payMethod == PayMethod.wallet && view.bill.payable.isPositive
        ? (
            'Pay the other ${view.bill.payable} in cash',
            () => _change((c) => c.copyWith(payMethod: PayMethod.cash, useWallet: true)),
          )
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Unfold(
          child: _answerLost
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'We did not hear back from the shop. Swipe again: '
                    'if your order got through, it will not be placed twice.',
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall!.copyWith(color: context.pal.ink),
                  ),
                )
              : null,
        ),
        // Very large words do not fit on the track, so the amount moves above it.
        if (fix == null && !isRoomy(context))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Total ${view.bill.total}', style: context.text.titleMedium),
          ),
        Swap(
          child: fix == null
              ? SwipeToConfirm(
                  key: _track,
                  label: isRoomy(context) ? 'Swipe to order, ${view.bill.total}' : 'Order',
                  done: 'Order placed',
                  onConfirmed: () => _order(cart, view, rx),
                )
              : CapsuleButton(key: ValueKey(fix.$1), label: fix.$1, onPressed: fix.$2),
        ),
      ],
    );
  }
}

/// The delivery at a glance: the road from the shop to the door, and below it where, when
/// and how it is paid.
class _Plan extends StatelessWidget {
  const _Plan({
    required this.shop,
    required this.address,
    required this.tooFar,
    required this.children,
  });

  final ShopSettings shop;
  final Address? address;
  final bool tooFar;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final address = this.address;
    return ClipRRect(
      borderRadius: Corner.large,
      child: Panel(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          children: [
            if (address != null)
              SizedBox(
                height: 136,
                child: Swap(
                  child: LiveMap(
                    key: ValueKey(address.id),
                    shop: shop.at,
                    home: address.at,
                    interactive: false,
                  ),
                ),
              ),
            if (address == null)
              PanelRow(
                icon: Icons.add_location_alt_outlined,
                title: 'Where should it go?',
                subtitle: 'Add your address to order',
                onTap: () => context.push<void>(Paths.newAddress).ignore(),
              )
            else
              AddressRow(address: address, onTap: () => pickAddress(context).ignore()),
            Unfold(
              child: tooFar
                  ? Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.small),
                      child: Text(
                        'This is ${distanceLabel(shop.at.kmTo(address!.at))} away. '
                        'We deliver up to ${distanceLabel(shop.radiusKm)} from the shop.',
                        style: context.text.labelMedium!.copyWith(color: pal.warn),
                      ),
                    )
                  : null,
            ),
            for (final child in children) ...[const Divider(indent: 18, endIndent: 18), child],
          ],
        ),
      ),
    );
  }
}

/// A choice that is already made. A tap opens it, right where it is.
class _FoldRow extends StatelessWidget {
  const _FoldRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.open,
    required this.onTap,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(
        expanded: open,
        child: PanelRow(
          icon: icon,
          title: title,
          subtitle: subtitle,
          onTap: onTap,
          trailing: AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: Motion.base,
            curve: Motion.out,
            child: Icon(Icons.expand_more_rounded, size: 24, color: context.pal.muted),
          ),
        ),
      ),
      Unfold(child: open ? child : null),
    ],
  );
}

/// What it comes to, in one line. A tap shows how it adds up.
class _ShortBill extends StatelessWidget {
  const _ShortBill({required this.view, required this.onTap});

  final CartView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Bill(:total, :saved) = view.bill;
    return Panel(
      onTap: onTap,
      label: 'Total $total. Show the bill',
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Total', style: context.text.titleMedium),
              Text(
                saved.isPositive ? 'You save $saved' : count(view.units, 'item'),
                style: context.text.bodySmall,
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RollingMoney(
                value: total,
                style: numberStyle(22, color: context.pal.ink),
              ),
              const SizedBox(width: 6),
              Icon(Icons.expand_more_rounded, size: 24, color: context.pal.muted),
            ],
          ),
        ],
      ),
    );
  }
}

class _PayChoice extends StatelessWidget {
  const _PayChoice({required this.cart, required this.view, required this.onChanged});

  final Cart cart;
  final CartView view;
  final void Function(Cart Function(Cart) edit) onChanged;

  @override
  Widget build(BuildContext context) {
    final covers = view.wallet >= view.bill.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: ChoiceChips<PayMethod>(
            wraps: true,
            options: [
              for (final m in PayMethod.values)
                if (m != PayMethod.wallet || covers || cart.payMethod == m)
                  Choice(m, m.label, icon: m.icon),
            ],
            value: cart.payMethod,
            onChanged: (m) => onChanged((c) => c.copyWith(payMethod: m, useWallet: false)),
          ),
        ),
        if (view.wallet.isPositive && !covers && cart.payMethod != PayMethod.wallet)
          SwitchRow(
            title: 'Use your wallet first',
            subtitle: 'You have ${view.wallet}',
            value: cart.useWallet,
            onChanged: (on) => onChanged((c) => c.copyWith(useWallet: on)),
          ),
      ],
    );
  }
}

/// Something that changed and is worth knowing before ordering.
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      color: pal.warnSoft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: pal.warn),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: context.text.bodySmall!.copyWith(color: pal.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Checkout',
    children: [
      EmptyState(
        art: const Spot(SpotKind.basket),
        title: 'Nothing to order yet',
        body: 'Put something in your basket first.',
        action: 'Browse the shop',
        onAction: () => context.go(Paths.customerHome),
      ),
    ],
  );
}
