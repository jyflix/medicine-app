// The parts of the page of an order. The page of a live order and the one of a finished order are
// both put together from them.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/help_sheet.dart';
import '../../common/order_parts.dart';
import '../../common/order_words.dart';
import 'rate_sheet.dart';
import 'review_sheet.dart';
import 'rx_block.dart';

/// The pharmacist could not use the prescription behind a waiting order: what they said, and
/// a way to send another one.
class AnotherRx extends ConsumerWidget {
  const AnotherRx(this.order, {super.key});

  final Order order;

  Future<void> _swap(BuildContext context, WidgetRef ref) async {
    final other = await pickRx(context, needing: order.onRx.keys);
    if (other == null || !context.mounted) return;
    await attempt(
      context,
      () => ref.read(apiProvider).swapPrescription(order.id, other.id),
      done: 'Sent to the pharmacist',
    );
  }

  /// What the pharmacist wrote about the whole of [rx], or else what is wrong with it for this
  /// order.
  String _why(Prescription? rx, FindProduct find) => switch (rx) {
    Prescription(status: RxStatus.rejected, :final reviewNote) when reviewNote.isNotEmpty =>
      reviewNote,
    Prescription(status: RxStatus.approved) =>
      rx.whyNotFor(order.onRx, find, now: order.createdAt, order: order.number) ?? '',
    _ => 'I cannot use this one. Please send one that is clear and still valid.',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    return Panel(
      color: context.pal.warnSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('The pharmacist says', style: context.text.titleMedium),
          const SizedBox(height: 4),
          Text(_why(rx, ref.watch(findProductProvider)), style: context.text.bodyMedium),
          const SizedBox(height: Gap.l),
          CapsuleButton(
            label: 'Choose another one',
            icon: Icons.description_rounded,
            onPressed: () {
              _swap(context, ref).ignore();
            },
          ),
        ],
      ),
    );
  }
}

/// Who to talk to while an order is on its way, and what to have ready at the door.
class AtTheDoor extends ConsumerWidget {
  const AtTheDoor(this.order, {super.key});

  final Order order;

  (IconData, String, String) get _pay {
    final Order(:payMethod, :payStatus, :bill) = order;
    if (payStatus == PayStatus.paid || bill.payable.isZero) {
      return (Icons.check_circle_outline_rounded, 'Paid', 'Nothing to pay at the door');
    }
    final amount = bill.payable, change = order.changeToBring;
    final rider = order.rider == null ? 'The rider' : firstNameOf(order.rider!.name);
    return switch (payMethod) {
      PayMethod.cash when change.isPositive => (
        payMethod.icon,
        'You pay with ${order.payWith}',
        'It comes to $amount. $rider brings $change change.',
      ),
      PayMethod.upi => (
        payMethod.icon,
        'Pay $amount by UPI',
        'The rider shows a QR code. Scan it with any UPI app.',
      ),
      PayMethod.card => (
        payMethod.icon,
        'Pay $amount by card',
        'The rider brings the card machine.',
      ),
      _ => (payMethod.icon, 'Keep $amount ready', 'You pay the rider in cash.'),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final shop = ref.watch(shopProvider);
    final unread = ref.watch(
      threadsProvider.select(
        (all) => all
            .where((t) => t.kind == ThreadKind.order && t.orderId == order.id)
            .fold(0, (n, t) => n + t.unreadFor(me)),
      ),
    );
    final rider = order.rider;
    final who = rider ?? Contact(id: shop.id, name: shop.name, phone: shop.phone);
    final what = rider == null
        ? 'Your pharmacy'
        : rider.detail.isEmpty
        ? 'Your rider'
        // The plate is what to look for at the door, so it gets a line to itself.
        : rider.detail.replaceAll(' · ', '\n');
    final (icon, title, subtitle) = _pay;
    final roomy = context.roomy;
    void chat() => openOrderChat(context, ref, order.id).ignore();
    return PanelGroup(
      children: [
        Swap(
          child: ContactRow(
            key: ValueKey(rider?.id),
            contact: who.copyWith(detail: '', phone: roomy ? null : ''),
            what: what,
            onChat: roomy ? chat : null,
            chatBadge: unread,
          ),
        ),
        // Beside very large words there is no room for buttons.
        if (!roomy) ...[
          PanelRow(
            title: 'Send a message',
            subtitle: unread == 0 ? null : '$unread new',
            onTap: chat,
          ),
          if (who.phone.isNotEmpty)
            PanelRow(title: 'Call', onTap: () => Launch.call(context, who.phone)),
        ],
        Swap(
          child: PanelRow(key: ValueKey(title), icon: icon, title: title, subtitle: subtitle),
        ),
        if (order.shopNote.isNotEmpty)
          PanelRow(
            icon: Icons.sticky_note_2_outlined,
            title: 'From the pharmacy',
            subtitle: order.shopNote,
          ),
      ],
    );
  }
}

/// What is in the bag.
class InTheBag extends StatelessWidget {
  const InTheBag(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionTitle(
        order.status.isFailed
            ? 'What you ordered'
            : order.isCounter
            ? 'What you bought'
            : 'In the bag',
      ),
      const SizedBox(height: Gap.m),
      OrderLinesPanel(
        lines: order.lines,
        onTap: (line) => context.push<void>(Paths.product(line.productId)).ignore(),
      ),
    ],
  );
}

/// Where it goes, what was said about it, and the prescription behind it. Null when there is
/// nothing to tell.
Widget? orderFacts(BuildContext context, WidgetRef ref, Order order) {
  final rx = ref.row(Col.prescriptions, order.prescriptionId);
  final Order(:address, :customerNote, :doctorName) = order;
  final patient = order.patientName.isEmpty ? rx?.patientName ?? '' : order.patientName;
  final checked = [
    if (doctorName.isNotEmpty) 'Prescribed by $doctorName',
    if (order.checkedBy.isNotEmpty) 'Checked by ${order.checkedBy}',
  ];
  final rows = [
    if (address != null) AddressRow(address: address),
    if (customerNote.isNotEmpty)
      PanelRow(icon: Icons.edit_note_rounded, title: 'Your note', subtitle: customerNote),
    if (order.needsRx && (rx != null || patient.isNotEmpty))
      PanelRow(
        icon: Icons.description_outlined,
        title: patient.isEmpty ? 'Prescription' : 'Prescription for $patient',
        subtitle: checked.isEmpty ? rx?.status.label : checked.join('\n'),
        onTap: rx == null
            ? null
            : () => context.push<void>(Paths.customerPrescription(rx.id)).ignore(),
      ),
  ];
  return rows.isEmpty ? null : PanelGroup(children: rows);
}

/// The bill of an order, and how it was paid.
class OrderBill extends StatelessWidget {
  const OrderBill(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    // While it is on its way the row beside the rider says how it is paid.
    final over = !order.status.isOpen;
    return BillPanel(
      bill: order.bill,
      method: over ? order.payMethod : null,
      status: over ? order.payStatus : null,
      refunded: order.refunded,
      atCounter: order.isCounter,
      // Something in the bag can still be left out, or be something else.
      live: !over,
      brief: true,
    );
  }
}

/// What went back of a finished order, and why it did not happen if it did not: [story] says
/// that, for pages that do not have it as their headline. Null when all is well.
Widget? orderEnding(BuildContext context, Order order, {required DateTime now, Story? story}) {
  final money = moneyWords(order);
  void wallet() => context.push<void>(Paths.customerWallet).ignore();
  final rows = [
    if (story != null && order.status.isFailed)
      PanelRow(
        icon: order.status.icon,
        title: story.headline,
        subtitle: story.detail.isEmpty ? null : story.detail,
      ),
    if (money.isNotEmpty)
      PanelRow(
        icon: Icons.account_balance_wallet_outlined,
        title: money,
        onTap: order.refunded.isPositive ? wallet : null,
      ),
    if (!order.status.isFailed)
      for (final back in order.refunds.reversed)
        PanelRow(
          icon: Icons.currency_exchange_rounded,
          title: backWords(back),
          subtitle: backDetail(order, back, now),
          onTap: back.how == RefundWay.wallet && back.amount.isPositive ? wallet : null,
        ),
  ];
  return rows.isEmpty ? null : PanelGroup(children: rows);
}

/// Stars for an order that has arrived: to give, or as they were given. Whoever is not happy
/// finds the way to help right here.
class HowWasIt extends StatefulWidget {
  const HowWasIt(this.order, {super.key, this.arrives = false});

  final Order order;

  /// Whether the bag has landed this very moment. Then the stars come up one after another.
  final bool arrives;

  @override
  State<HowWasIt> createState() => _HowWasItState();
}

class _HowWasItState extends State<HowWasIt> {
  int _stars = 0;

  /// While a finger runs across the stars it has not made up its mind.
  bool _held = false;
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  void _choose(int stars) {
    setState(() => _stars = stars);
    if (!_held) _askSoon();
  }

  void _letGo() {
    _held = false;
    if (_stars > 0) _askSoon();
  }

  /// Gives the stars the time to light up under the finger.
  void _askSoon() {
    _soon?.cancel();
    _soon = Timer(Motion.base, () => _ask().ignore());
  }

  Future<void> _ask() async {
    final sent = await rateOrder(context, widget.order, stars: _stars);
    if (mounted && !sent) setState(() => _stars = 0);
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order, rating = order.rating;
    return Panel(
      child: Unfold(
        child: rating == null
            ? Column(
                key: const ValueKey('ask'),
                children: [
                  // As wide as the panel, so the stars stand in its middle.
                  const SizedBox(width: double.infinity),
                  Text('How was it?', style: context.text.titleLarge),
                  const SizedBox(height: 6),
                  Listener(
                    onPointerDown: (_) {
                      _held = true;
                      _soon?.cancel();
                    },
                    onPointerUp: (_) => _letGo(),
                    onPointerCancel: (_) => _letGo(),
                    child: StarPicker(
                      value: _stars,
                      arrives: widget.arrives,
                      label: 'Rating for this order',
                      onChanged: _choose,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Pressable(
                    shape: const StadiumBorder(),
                    onTap: () => askForHelp(context, order: order).ignore(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                      child: Text(
                        'Something wrong with it?',
                        textAlign: TextAlign.center,
                        style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                key: const ValueKey('given'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Your rating', style: context.text.titleMedium),
                  const SizedBox(height: 8),
                  _given(context, 'The pharmacy', rating.shopStars),
                  if (order.rider case final rider?)
                    _given(context, firstNameOf(rider.name), rating.riderStars),
                  if (rating.comment.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(rating.comment, style: context.text.bodyMedium),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _given(BuildContext context, String who, int stars) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(who, style: context.text.bodyMedium)),
        StarRating(value: stars.toDouble(), size: 18),
      ],
    ),
  );
}

/// Everything else that can be done with an order.
class OrderActions extends ConsumerWidget {
  const OrderActions(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    final arrived = order.status == OrderStatus.delivered;
    final rated = ratable(order, ref.watch(findProductProvider));
    return PanelGroup(
      children: [
        if (arrived) ...[
          if (rated.isNotEmpty)
            PanelRow(
              icon: Icons.star_outline_rounded,
              title: 'Review what you bought',
              onTap: () => reviewProducts(context, rated).ignore(),
            ),
          Builder(
            builder: (context) => PanelRow(
              icon: Icons.ios_share_rounded,
              title: 'Share the invoice',
              onTap: () => attempt(context, () => InvoiceActions.share(context, order, shop)),
            ),
          ),
          PanelRow(
            icon: Icons.print_outlined,
            title: 'Print the invoice',
            onTap: () => attempt(context, () => InvoiceActions.print(context, order, shop)),
          ),
        ],
        if (order.status.isOpen)
          Builder(
            builder: (context) => PanelRow(
              icon: Icons.ios_share_rounded,
              title: 'Someone else takes it in',
              subtitle: 'Send them the code and who is coming',
              onTap: () => Share.door(context, order, shop).ignore(),
            ),
          ),
        if (order.isCounter)
          // Whatever is wrong with it is put right where it was bought.
          PanelRow(
            icon: Icons.storefront_rounded,
            title: 'Something wrong with it?',
            subtitle: shop.phone.isEmpty
                ? 'Bring it back to the counter.'
                : 'Bring it back to the counter, or call us.',
            onTap: shop.phone.isEmpty ? null : () => Launch.call(context, shop.phone),
          )
        else
          PanelRow(
            icon: Icons.help_outline_rounded,
            title: 'Get help with this order',
            onTap: () => askForHelp(context, order: order).ignore(),
          ),
        if (order.customerCanCancel)
          PanelRow(
            icon: Icons.close_rounded,
            title: 'Cancel this order',
            tone: Tone.bad,
            onTap: () => askToCancel(context, ref, order).ignore(),
          ),
      ],
    );
  }
}
