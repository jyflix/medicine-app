import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import 'help_sheet.dart';
import 'layout.dart';
import 'order_words.dart';
import 'rate_sheet.dart';
import 'review_sheet.dart';
import 'rx_block.dart';

/// The pharmacist could not use the prescription behind a waiting order: what they said, and
/// a way to send another one.
class AnotherRx extends ConsumerWidget {
  const AnotherRx({super.key, required this.order, required this.rx});

  final Order order;
  final Prescription rx;

  Future<void> _swap(BuildContext context, WidgetRef ref) async {
    final other = await pickRx(context);
    if (other == null || !context.mounted) return;
    await attempt(
      context,
      () => ref.read(apiProvider).swapPrescription(order.id, other.id),
      done: 'Sent to the pharmacist',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
    color: context.pal.warnSoft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('The pharmacist says', style: context.text.titleMedium),
        const SizedBox(height: 4),
        Text(
          rx.reviewNote.isEmpty
              ? 'I cannot use this one. Please send one that is clear and still valid.'
              : rx.reviewNote,
          style: context.text.bodyMedium,
        ),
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

/// Who to talk to while an order is on its way, and what to have ready at the door.
class AtTheDoor extends ConsumerWidget {
  const AtTheDoor(this.order, {super.key});

  final Order order;

  (IconData, String, String) get _pay {
    final Order(:payMethod, :payStatus, :bill) = order;
    if (payStatus == PayStatus.paid || bill.payable.isZero) {
      return (Icons.check_circle_outline_rounded, 'Paid', 'Nothing to pay at the door');
    }
    final amount = bill.payable;
    return switch (payMethod) {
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
    final roomy = isRoomy(context);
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
  Widget build(BuildContext context) {
    void open(OrderLine line) => context.push<void>(Paths.product(line.productId)).ignore();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(order.status.isFailed ? 'What you ordered' : 'In the bag'),
        const SizedBox(height: Gap.m),
        if (isRoomy(context))
          OrderLinesPanel(lines: order.lines, onTap: open)
        else
          // Between a picture and a price there is no room for very large names.
          PanelGroup(
            children: [
              for (final line in order.lines)
                PanelRow(
                  title: line.name,
                  subtitle: '${line.qty} x ${line.pack}\n${line.total}',
                  onTap: () => open(line),
                ),
            ],
          ),
      ],
    );
  }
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
    final Order(:bill, :payMethod, :payStatus, :refunded, :status) = order;
    // While it is on its way the row beside the rider says how it is paid, and very large
    // words need a row of their own for it.
    final onBill = !status.isOpen && isRoomy(context);
    final paid = payStatus == PayStatus.paid && !status.isOpen;
    return Column(
      children: [
        AmountTable(
          child: BillPanel(
            bill: bill,
            method: onBill ? payMethod : null,
            status: onBill ? payStatus : null,
            refunded: refunded,
          ),
        ),
        if (paid && !onBill) ...[
          const SizedBox(height: Gap.l),
          PanelGroup(children: [PanelRow(title: 'Paid by ${payMethod.phrase}')]),
        ],
      ],
    );
  }
}

/// Where the money of a finished order is, and why it did not happen if it did not: [story]
/// says that, for pages that do not have it as their headline. Null when all is well.
Widget? orderEnding(BuildContext context, Order order, {Story? story}) {
  final money = moneyWords(order);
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
        onTap: order.refunded.isPositive
            ? () => context.push<void>(Paths.customerWallet).ignore()
            : null,
      ),
  ];
  return rows.isEmpty ? null : PanelGroup(children: rows);
}

/// Stars for an order that has arrived: to give, or as they were given.
class HowWasIt extends StatelessWidget {
  const HowWasIt(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final rating = order.rating;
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
                  StarPicker(
                    value: 0,
                    label: 'Rating for this order',
                    onChanged: (stars) => rateOrder(context, order, stars: stars).ignore(),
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
    return PanelGroup(
      children: [
        if (arrived) ...[
          PanelRow(
            icon: Icons.star_outline_rounded,
            title: 'Review what you bought',
            onTap: () => reviewProducts(context, order).ignore(),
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
              title: 'Share this order',
              subtitle: 'With whoever will take it in',
              onTap: () => Share.order(context, order, shop).ignore(),
            ),
          ),
        PanelRow(
          icon: Icons.help_outline_rounded,
          title: 'Get help with this order',
          onTap: () => askForHelp(context, order).ignore(),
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
