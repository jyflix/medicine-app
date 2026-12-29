// The parts of the page of an order. The page of a live order and the one of a finished order are
// both put together from them.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/help_sheet.dart';
import '../../common/layout.dart' show EvenText;
import '../../common/order_parts.dart';
import '../../common/order_words.dart';
import 'rate_sheet.dart';
import 'review_sheet.dart';
import 'rx_block.dart';

/// A part of the page under its own title. Leaves room below itself.
class OrderPart extends StatelessWidget {
  const OrderPart(this.title, {super.key, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.l),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [SectionTitle(title), child],
    ),
  );
}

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
      done: 'Prescription sent',
    );
  }

  /// What the pharmacist wrote about the whole of [rx], or else what is wrong with it for this
  /// order.
  String _why(Prescription? rx, FindProduct find) => switch (rx) {
    Prescription(status: RxStatus.rejected, :final reviewNote) when reviewNote.isNotEmpty =>
      reviewNote,
    Prescription(status: RxStatus.approved) =>
      rx.whyNotFor(order.onRx, find, now: order.createdAt, order: order.number) ?? '',
    _ => 'Upload a clear photo of a valid prescription.',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    final pal = context.pal;
    return Panel(
      color: pal.warnSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text("Pharmacist's note", style: context.text.labelMedium!.copyWith(color: pal.warn)),
          const SizedBox(height: Gap.xs),
          EvenText(_why(rx, ref.watch(findProductProvider)), style: context.text.bodyLarge!),
          const SizedBox(height: Gap.l),
          CapsuleButton(
            label: 'Upload prescription',
            icon: Icons.upload_file_rounded,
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

  (IconData, String, String?) get _pay {
    final Order(:payMethod, :payStatus, :bill) = order;
    if (payStatus == PayStatus.paid || bill.payable.isZero) {
      final byWallet = bill.walletUsed.isPositive;
      return (
        Icons.check_circle_rounded,
        'Nothing to pay',
        byWallet ? 'Paid from your wallet' : null,
      );
    }
    final amount = bill.payable, change = order.changeToBring;
    final (title, subtitle) = switch (payMethod) {
      PayMethod.cash when change.isPositive => (
        'Pay ${order.payWith} in cash',
        'You get $change change',
      ),
      PayMethod.upi => ('Pay $amount by UPI', "Scan the rider's QR code"),
      PayMethod.card => ('Pay $amount by card', 'The rider has the card machine'),
      _ => ('Pay $amount in cash', 'When it arrives'),
    };
    return (payMethod.icon, title, subtitle);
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
        ? ''
        : rider.detail.isEmpty
        ? 'Your rider'
        // The plate is what to look for at the door. Its last two parts stay in one line.
        : rider.detail.split(' · ').last.replaceAll(RegExp(r' (?=\S+$)'), '\u00a0');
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
            title: 'Pharmacy note',
            subtitle: order.shopNote,
          ),
      ],
    );
  }
}

/// What was ordered. A tap leads to the product.
class OrderItems extends StatelessWidget {
  const OrderItems(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => OrderPart(
    'Items',
    child: OrderLinesPanel(
      lines: order.lines,
      onTap: (line) => context.push<void>(Paths.product(line.productId)).ignore(),
    ),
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
    if (order.checkedBy.isNotEmpty) 'Reviewed by ${order.checkedBy}',
  ];
  final rows = [
    if (address != null) AddressRow(address: address, brief: true),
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
    return OrderPart(
      'Bill',
      child: BillPanel(
        bill: order.bill,
        method: over ? order.payMethod : null,
        status: over ? order.payStatus : null,
        refunded: order.refunded,
        atCounter: order.isCounter,
        // Something in the bag can still be left out, or be something else.
        live: !over,
        brief: true,
      ),
    );
  }
}

/// What went back of a finished order, and why it did not happen if it did not: [story] says
/// that, for pages that do not have it as their headline. Null when all is well.
Widget? orderEnding(BuildContext context, Order order, {required DateTime now, Story? story}) {
  final money = moneyWords(order), points = order.bill.pointsUsed;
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
        subtitle: !order.refunded.isPositive
            ? null
            : points > 0
            ? 'To your wallet with ${count(points, 'point')}'
            : 'To your wallet',
        onTap: order.refunded.isPositive ? wallet : null,
      ),
    if (!order.status.isFailed)
      for (final back in order.refunds.reversed)
        PanelRow(
          icon: back.how == RefundWay.wallet
              ? Icons.account_balance_wallet_outlined
              : Icons.currency_rupee_rounded,
          title: backWords(back),
          subtitle: backDetail(back, now),
          onTap: back.how == RefundWay.wallet && back.amount.isPositive ? wallet : null,
        ),
  ];
  return rows.isEmpty ? null : PanelGroup(children: rows);
}

/// Stars for an order that has arrived: to give, or as they were given. Whoever is not happy
/// finds the way to help right below them.
class OrderStars extends StatefulWidget {
  const OrderStars(this.order, {super.key, this.arrives = false});

  final Order order;

  /// Whether the bag has landed this very moment. Then the stars come up one after another.
  final bool arrives;

  @override
  State<OrderStars> createState() => _OrderStarsState();
}

class _OrderStarsState extends State<OrderStars> {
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
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        Unfold(
          child: widget.order.rating == null
              ? Padding(
                  key: const ValueKey('ask'),
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
                  child: _asking(context),
                )
              : Padding(
                  key: const ValueKey('given'),
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                  child: _given(context, widget.order.rating!),
                ),
        ),
        const Divider(indent: 18, endIndent: 18),
        PanelRow(
          icon: Icons.flag_outlined,
          title: 'Report a problem',
          onTap: () => askForHelp(context, order: widget.order).ignore(),
        ),
        const SizedBox(height: 6),
      ],
    ),
  );

  Widget _asking(BuildContext context) => Column(
    children: [
      // As wide as the panel, so the stars stand in its middle.
      const SizedBox(width: double.infinity),
      Text('Rate your order', style: context.text.titleLarge),
      const SizedBox(height: Gap.s),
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
    ],
  );

  Widget _given(BuildContext context, OrderRating rating) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Your rating', style: context.text.titleMedium),
      const SizedBox(height: Gap.s),
      _line(context, 'Pharmacy', rating.shopStars),
      if (widget.order.rider case final rider?)
        _line(context, givenNameOf(rider.name), rating.riderStars),
      if (rating.comment.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Gap.s),
          child: Text(rating.comment, style: context.text.bodyMedium),
        ),
    ],
  );

  Widget _line(BuildContext context, String who, int stars) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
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
    final shop = ref.watch(shopProvider), isOpen = order.status.isOpen;
    final arrived = order.status == OrderStatus.delivered;
    final rated = ratable(order, ref.watch(findProductProvider));
    return PanelGroup(
      children: [
        if (arrived) ...[
          if (rated.isNotEmpty)
            PanelRow(
              icon: Icons.star_outline_rounded,
              title: 'Rate items',
              onTap: () => reviewProducts(context, rated).ignore(),
            ),
          PanelRow(
            icon: Icons.receipt_long_outlined,
            title: 'Invoice',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: Gap.xs,
              children: [
                Builder(
                  builder: (context) => RoundButton(
                    icon: Icons.ios_share_rounded,
                    label: 'Share invoice',
                    color: context.pal.soft,
                    ink: context.pal.onSoft,
                    onTap: () =>
                        attempt(context, () => InvoiceActions.share(context, order, shop)).ignore(),
                  ),
                ),
                RoundButton(
                  icon: Icons.print_rounded,
                  label: 'Print invoice',
                  color: context.pal.soft,
                  ink: context.pal.onSoft,
                  onTap: () =>
                      attempt(context, () => InvoiceActions.print(context, order, shop)).ignore(),
                ),
              ],
            ),
          ),
        ],
        if (isOpen)
          Builder(
            builder: (context) => PanelRow(
              icon: Icons.ios_share_rounded,
              title: 'Share details',
              onTap: () => Share.door(context, order, shop).ignore(),
            ),
          ),
        if (order.isCounter)
          // Whatever is wrong with it is put right where it was bought.
          PanelRow(
            icon: Icons.flag_outlined,
            title: 'Report a problem',
            subtitle: shop.phone.isEmpty ? 'Bring it back to the shop' : 'Call us or bring it back',
            onTap: shop.phone.isEmpty ? null : () => Launch.call(context, shop.phone),
          )
        else if (!arrived)
          PanelRow(
            icon: Icons.support_agent_rounded,
            title: 'Get help',
            onTap: () => askForHelp(context, order: order).ignore(),
          ),
        if (order.customerCanCancel)
          PanelRow(
            icon: Icons.close_rounded,
            title: 'Cancel order',
            tone: Tone.bad,
            onTap: () => askToCancel(context, ref, order).ignore(),
          ),
      ],
    );
  }
}
