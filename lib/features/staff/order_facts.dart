import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'cautions.dart';
import 'decisions.dart';
import 'door_code.dart';
import 'large_text.dart';
import 'order_sheets.dart';
import 'order_steps.dart';
import 'prescriptions.dart';
import 'refund_sheet.dart';
import 'rx_look.dart';

// The blocks of an order's page that stay the same from start to finish: where it goes, the
// prescription, the money and everything that can be done besides the next step.

/// What the customer wrote at the checkout.
class CustomerNote extends StatelessWidget {
  const CustomerNote(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(16, 13, 18, 13),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.sticky_note_2_outlined, size: 22, color: context.pal.primaryText),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: '${customerOf(order)}: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
              children: [
                TextSpan(
                  text: order.customerNote,
                  style: const TextStyle(fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// When and where to, and who brings it.
class DeliveryGroup extends ConsumerWidget {
  const DeliveryGroup(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.schedule_rounded,
          title: order.status.isDone && !order.isScheduled
              ? 'Ordered ${midSentence(dayTimeLabel(order.createdAt, now))}'
              : slotLabel(order.slot, now),
          subtitle: _timing(now),
        ),
        if (order.address case final address?) AddressRow(address: address),
        if (asksForCode(order)) DoorCodeRow(order),
        // Once it is packed, or they are here, the rider is at the top of the page.
        if (order.status == OrderStatus.accepted && order.riderHereAt == null)
          RiderLine(order)
        else if (order.rider case final rider? when order.status.isDone)
          ContactRow(contact: rider, what: 'Rider'),
      ],
    );
  }

  String _timing(DateTime now) {
    final far = '${distanceLabel(order.distanceKm)} away';
    if (order.status.isDone) return far;
    if (order.isScheduled) {
      final by = clockLabel(order.slot!.start);
      return order.status == OrderStatus.packed
          ? '$far. It leaves from $by on.'
          : '$far. Have it packed by $by. Riders are offered it once it is packed.';
    }
    return switch (order.eta) {
      final eta? when order.status != OrderStatus.placed => '$far, due by ${clockLabel(eta)}',
      _ => far,
    };
  }
}

/// Who brings the order, or that nobody has said yes so far. Until the bag has left, a tap
/// chooses somebody.
class RiderLine extends ConsumerWidget {
  const RiderLine(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (order.rider case final rider?) {
      return ContactRow(
        contact: rider,
        what: _what,
        onTap: _hasLeft ? null : () => giveToRider(context, order),
      );
    }
    final (riders, onDuty) = ref.watch(
      riderBooksProvider.select(
        (all) => (
          all.where((b) => b.rider.isActive).length,
          all.where((b) => b.rider.isActive && b.onDuty).length,
        ),
      ),
    );
    return PanelRow(
      icon: Icons.two_wheeler_rounded,
      title: riders == 0 ? 'No riders yet' : 'No rider yet',
      subtitle: riders == 0
          ? 'They appear here once the admin has approved them'
          : !order.isOpenJob
          ? 'Offered to riders once it is packed'
          : onDuty == 0
          ? 'Nobody is on duty'
          : 'Offered to ${count(onDuty, 'rider')} on duty',
      onTap: () => giveToRider(context, order),
    );
  }

  bool get _hasLeft => order.status.index > OrderStatus.packed.index;

  String get _what =>
      switch ((order.timeOf(OrderStatus.pickedUp), order.timeOf(OrderStatus.arrived))) {
        _ when order.riderHereAt != null => 'Here since ${clockLabel(order.riderHereAt!)}',
        _ when !_hasLeft => 'Collects it from you',
        (_, final at?) => 'At the door since ${clockLabel(at)}',
        (final at?, _) => 'Left the shop at ${clockLabel(at)}',
        _ => 'On the way',
      };
}

/// Stops the packing until the prescription is approved, and says what has to happen first.
class RxStop extends ConsumerWidget {
  const RxStop({super.key, required this.order, required this.gate, required this.rx});

  final Order order;
  final RxGate gate;
  final Prescription? rx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = customerOf(order), find = ref.watch(findProductProvider);
    final names = joinWords([
      for (final l in gate == RxGate.pending ? uncovered(order, rx, find) : order.lines)
        if (l.needsRx) l.name,
    ]);
    return switch (gate) {
      RxGate.open => const SizedBox.shrink(),
      RxGate.pending => _RxToCheck(rx!, order: order, names: names),
      RxGate.rejected when rx?.status == RxStatus.approved => _another(context, rx!, find),
      RxGate.rejected => NoticePanel(
        icon: Icons.front_hand_rounded,
        tone: Tone.bad,
        title: 'The prescription was not accepted',
        text:
            '${rx?.reviewNote.isEmpty ?? true ? '' : '${rx!.reviewNote}\n'}'
            '$who can add another one. It shows here as soon as it is sent.',
      ),
      RxGate.missing => NoticePanel(
        icon: Icons.front_hand_rounded,
        tone: Tone.bad,
        title: 'The prescription is no longer here',
        text: '$names cannot leave the shop without it. Ask $who, or cancel the order.',
      ),
      RxGate.hidden => NoticePanel(
        icon: Icons.lock_outline_rounded,
        tone: Tone.plain,
        title: 'Needs a prescription',
        text: 'Only shopkeepers see it. $names can go once one of them has approved it.',
      ),
    };
  }

  /// Why this order cannot go on with a prescription that was approved, and the ways out.
  Widget _another(BuildContext context, Prescription rx, FindProduct find) {
    final missing = [
      for (final l in order.lines)
        if (l.needsRx && rx.misses(l.productId, find)) l,
    ];
    final why = switch (rx.usedOn) {
      final number? when number != order.number =>
        'This one was good for one order, and that was $number.',
      _ when rx.expiredOn(order.createdAt) => 'This one was too old on the day of the order.',
      _ =>
        '${joinWords([for (final l in missing) l.name])} '
            '${missing.length == 1 ? 'is' : 'are'} not on this one.',
    };
    // Of all that is missing nothing would be left.
    final canLeave = missing.isNotEmpty && missing.length < order.lines.length;
    return NoticePanel(
      icon: Icons.front_hand_rounded,
      tone: Tone.bad,
      title: 'It needs another prescription',
      text: '$why ${customerOf(order)} can add one. It shows here as soon as it is sent.',
      action: canLeave ? 'Take ${missing.length == 1 ? missing.single.name : 'it'} off' : null,
      onAction: () => takeOffOrder(context, order, productId: missing.first.productId).ignore(),
    );
  }
}

/// The paper that has to be checked before anything is packed. One that was sent after the
/// first was turned down says so.
class _RxToCheck extends StatelessWidget {
  const _RxToCheck(this.rx, {required this.order, required this.names});

  final Prescription rx;
  final Order order;
  final String names;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (title, text) = rx.status == RxStatus.approved
        ? ('New on this prescription', 'Look for $names on it, and the order can go on.')
        : rx.createdAt.isAfter(order.createdAt)
        ? ('New prescription from ${customerOf(order)}', 'Check this one and the order can go on.')
        : ('Check the prescription first', '$names cannot leave the shop without it.');
    return Panel(
      color: pal.warnSoft,
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      onTap: () => openPrescription(context, rx.id, fromOrder: true),
      label: '$title, $text',
      child: Row(
        children: [
          if (!isLargeText(context)) ...[RxThumb(rx, width: 62), const SizedBox(width: 14)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWords(child: Text(title, style: context.text.titleLarge)),
                const SizedBox(height: 2),
                Text(text, style: context.text.bodySmall!.copyWith(color: pal.ink)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: pal.warn),
        ],
      ),
    );
  }
}

/// The prescription an order was placed with.
class RxLine extends ConsumerWidget {
  const RxLine(this.rx, {super.key});

  final Prescription rx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    return PanelGroup(
      children: [
        PanelRow(
          leading: RxThumb(rx),
          title: rx.patientName,
          subtitle: '${rx.doctor}\n${rx.stateLabel(now)}. ${rx.story(now)}',
          onTap: () => openPrescription(context, rx.id, fromOrder: true),
        ),
      ],
    );
  }
}

/// The bill, and a way to say that it has been paid.
class PaymentBlock extends ConsumerWidget {
  const PaymentBlock(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Order(:bill, :payMethod, :payStatus, :refunded, :status) = order;
    final due = payStatus == PayStatus.due && !status.isFailed;
    return Column(
      spacing: Gap.m,
      children: [
        BillPanel(bill: bill, refunded: refunded, atCounter: order.isCounter, live: true),
        PanelGroup(
          children: [
            Swap(
              child: PanelRow(
                key: ValueKey((payStatus, due)),
                icon: payMethod.icon,
                title: switch (payStatus) {
                  _ when due => 'Mark as paid',
                  PayStatus.due => 'Nothing was paid',
                  PayStatus.paid => 'Paid by ${payMethod.phrase}',
                  PayStatus.refunded => 'Money went back',
                },
                subtitle: !due
                    ? null
                    : order.changeToBring.isPositive && status.isOpen
                    ? '${bill.payable} in cash. They pay with ${order.payWith}, so the rider '
                          'needs ${order.changeToBring} change.'
                    : '${bill.payable} by ${payMethod.phrase} at the door is still to come',
                onTap: due ? () => askHowPaid(context, ref, order) : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Prints what goes into the bag with the medicines.
class PrintBill extends ConsumerWidget {
  const PrintBill(this.order, this.rx, {super.key});

  final Order order;
  final Prescription? rx;

  /// The bill names the patient, the doctor and the pharmacist. The order itself only gets them
  /// when the bag is handed over, and by then the bill has to be inside.
  static Order paper(Order order, Prescription? rx) {
    if (rx == null || !order.needsRx) return order;
    String known(String here, String? there) => here.isEmpty ? there ?? '' : here;
    return order.copyWith(
      patientName: known(order.patientName, rx.patientName),
      doctorName: known(order.doctorName, rx.doctorName),
      doctorAddress: known(order.doctorAddress, rx.doctorAddress),
      checkedBy: known(order.checkedBy, rx.reviewedBy),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelRow(
    icon: Icons.print_outlined,
    title: 'Print the bill',
    subtitle: 'It goes into the bag',
    onTap: () => attempt(
      context,
      () => InvoiceActions.print(context, paper(order, rx), ref.read(shopProvider)),
    ),
  );
}

/// Everything else that can be done with an order.
class MoreActions extends ConsumerWidget {
  const MoreActions({super.key, required this.order, required this.rx, this.prints = true});

  final Order order;
  final Prescription? rx;

  /// Whether the invoice is printed from here, and not from [PrintBill] further up.
  final bool prints;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final status = order.status;
    final printed = PrintBill.paper(order, rx);
    final undoUntil = order.createdAt.add(undoSaleFor);
    return PanelGroup(
      children: [
        if (status == OrderStatus.packed)
          PanelRow(
            icon: Icons.unarchive_outlined,
            title: 'Open the bag again',
            subtitle: 'To look inside or change something',
            onTap: () => attempt(context, () async {
              await ref.read(decisionsProvider.notifier).send();
              await ref.read(apiProvider).reopenBag(order.id);
            }).ignore(),
          ),
        if (status.isOpen)
          PanelRow(
            icon: Icons.sticky_note_2_outlined,
            title: 'Note to ${customerOf(order)}',
            subtitle: order.shopNote.isEmpty ? 'Shows on their order page' : order.shopNote,
            onTap: () => writeShopNote(context, ref, order),
          ),
        if (status != OrderStatus.placed && !status.isFailed) ...[
          if (prints)
            PanelRow(
              icon: Icons.print_outlined,
              title: 'Print invoice',
              onTap: () => attempt(context, () => InvoiceActions.print(context, printed, shop)),
            ),
          PanelRow(
            icon: Icons.ios_share_rounded,
            title: 'Share invoice',
            onTap: () => attempt(context, () => InvoiceActions.share(context, printed, shop)),
          ),
        ],
        if (order.refundWays(ref.watch(roleProvider)!).isNotEmpty)
          PanelRow(
            icon: Icons.currency_exchange_rounded,
            title: 'Refund',
            subtitle: 'For some of the packs, or for all of them',
            onTap: () => showRefund(context, order).ignore(),
          ),
        if (order.isCounter && !status.isFailed && now.isBefore(undoUntil))
          PanelRow(
            icon: Icons.undo_rounded,
            tone: Tone.bad,
            title: 'Undo this sale',
            subtitle: 'Until ${midSentence(dayTimeLabel(undoUntil, now))}',
            onTap: () => askToUndoSale(context, ref, order),
          ),
        if (status.index <= OrderStatus.packed.index)
          PanelRow(
            icon: Icons.close_rounded,
            tone: Tone.bad,
            title: 'Cancel this order',
            onTap: () {
              // A yes of a moment ago arrives before the no.
              ref.read(decisionsProvider.notifier).send().ignore();
              askToCancel(context, ref, order).ignore();
            },
          ),
        if (status == OrderStatus.pickedUp || status == OrderStatus.arrived)
          PanelRow(
            icon: Icons.phonelink_erase_rounded,
            tone: Tone.bad,
            title: 'Close this delivery',
            subtitle: 'For when the rider cannot be reached',
            onTap: () => askToCloseDelivery(context, ref, order),
          ),
      ],
    );
  }
}

/// An order the way it was printed: what was bought, the total and how it was paid.
class SaleReceipt extends ConsumerWidget {
  const SaleReceipt(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bill = order.bill;
    final undone = order.status.isFailed;
    return ReceiptPaper(
      child: Column(
        children: [
          for (final line in order.lines)
            ReceiptLine('${line.qty} x ${line.name}', '${line.total}'),
          const ReceiptRule(),
          for (final (what, amount) in [
            ('Discount', -(bill.couponOff + bill.pointsOff)),
            ('Delivery', bill.deliveryFee + bill.expressFee),
            ('Packing', bill.handlingFee),
            ('Rider tip', bill.tip),
          ])
            if (!amount.isZero) ReceiptLine(what, '$amount'),
          if (!bill.roundOff.isZero) ReceiptLine('Round off', bill.roundOff.format(plus: true)),
          ReceiptLine('Total', '${bill.total}', strong: true),
          // Only a registered shop may collect GST.
          if (ref.watch(shopProvider).gstin.isNotEmpty)
            ReceiptLine('GST in these prices', '${bill.gstIncluded}'),
          ReceiptLine(undone ? 'Was paid by' : 'Paid by', order.payMethod.label),
        ],
      ),
    );
  }
}

/// An order that is too old to be on phones, told from the copy that the register has: enough to
/// answer a question about it, and to print its invoice again.
class PastSale extends ConsumerWidget {
  const PastSale(this.order, {super.key, required this.at});

  final Order order;

  /// When it was handed over.
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider), who = order.customer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.l,
      children: [
        Text(
          'Handed over ${fullDateLabel(at)}, ${clockLabel(at)}',
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        SaleReceipt(order),
        RegisterFacts(order),
        PanelGroup(
          children: [
            if (who.name.isNotEmpty || who.phone.isNotEmpty)
              ContactRow(contact: who, what: 'Customer'),
            PanelRow(
              icon: Icons.print_outlined,
              title: 'Print invoice',
              onTap: () => attempt(context, () => InvoiceActions.print(context, order, shop)),
            ),
            PanelRow(
              icon: Icons.ios_share_rounded,
              title: 'Share invoice',
              onTap: () => attempt(context, () => InvoiceActions.share(context, order, shop)),
            ),
          ],
        ),
      ],
    );
  }
}

/// What the register keeps about the prescription medicines in an order.
class RegisterFacts extends StatelessWidget {
  const RegisterFacts(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    String known(String name) => name.isEmpty ? 'Not written down' : name;
    return PanelGroup(
      children: [
        PanelRow(title: known(order.patientName), subtitle: 'Patient', icon: Icons.person_rounded),
        PanelRow(
          title: known(order.doctorName),
          subtitle: ['Doctor', if (order.doctorAddress.isNotEmpty) order.doctorAddress].join(', '),
          icon: Icons.medical_information_rounded,
        ),
        PanelRow(
          title: known(order.checkedBy),
          subtitle: 'Checked by',
          icon: Icons.verified_rounded,
        ),
      ],
    );
  }
}
