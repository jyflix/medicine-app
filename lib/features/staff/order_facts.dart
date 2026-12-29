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

/// How [order] is paid for, in as few words as it takes: "Cash on delivery", "Paid by UPI".
String paymentWords(Order order) => switch (order.payStatus) {
  PayStatus.paid => 'Paid by ${order.payMethod.phrase}',
  PayStatus.refunded => 'Refunded',
  PayStatus.due when order.status.isFailed => 'Not paid',
  PayStatus.due => '${order.payMethod.label} on delivery',
};

/// What a customer wrote at the checkout, or with a prescription.
class CustomerNote extends StatelessWidget {
  CustomerNote(Order order, {super.key}) : from = customerOf(order), words = order.customerNote;

  const CustomerNote.of(this.from, this.words, {super.key});

  /// Their first name.
  final String from;
  final String words;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      color: pal.soft,
      padding: const EdgeInsets.fromLTRB(16, 14, 18, 16),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.sticky_note_2_outlined, size: 24, color: pal.onSoft),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    'Note from $from',
                    style: context.text.labelMedium!.copyWith(color: pal.onSoft),
                  ),
                  Text(words),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
          title: order.isScheduled
              ? slotLabel(order.slot, now)
              : order.status.isDone
              ? 'Ordered ${midSentence(dayTimeLabel(order.createdAt, now))}'
              : 'ASAP',
          subtitle: [?_deadline, '${distanceLabel(order.distanceKm)} away'].join(', '),
        ),
        if (order.address case final address?) AddressRow(address: address),
        if (asksForCode(order)) DoorCodeRow(order),
        // Once it is packed, or they are here, the rider is at the top of the page.
        if (order.status == OrderStatus.accepted && order.riderHereAt == null)
          RiderLine(order)
        else if (order.rider case final rider? when order.status.isDone)
          ContactRow(
            contact: rider.copyWith(detail: ''),
            what: 'Rider',
          ),
      ],
    );
  }

  /// Until when the shop or the rider has to be done with it. Null while nobody has said yes, and
  /// when it is over.
  String? get _deadline => switch (order.status) {
    _ when order.status.isDone => null,
    OrderStatus.packed when order.isScheduled => 'From ${clockLabel(order.slot!.start)}',
    _ when order.isScheduled => 'Pack by ${clockLabel(order.slot!.start)}',
    OrderStatus.placed => null,
    _ => order.eta == null ? null : 'By ${clockLabel(order.eta!)}',
  };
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
        // The shop knows its riders without their scooters.
        contact: rider.copyWith(detail: ''),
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
    final (title, more) = riders == 0
        ? ('No riders yet', null)
        : !order.isOpenJob
        ? ('No rider yet', 'Requested once packed')
        : onDuty == 0
        ? ('No rider online', null)
        : ('Finding a rider', 'Sent to ${count(onDuty, 'rider')}');
    return PanelRow(
      icon: Icons.two_wheeler_rounded,
      title: title,
      subtitle: more,
      onTap: () => giveToRider(context, order),
    );
  }

  bool get _hasLeft => order.status.index > OrderStatus.packed.index;

  String get _what =>
      switch ((order.timeOf(OrderStatus.pickedUp), order.timeOf(OrderStatus.arrived))) {
        _ when order.riderHereAt != null => 'Waiting since ${_clock(order.riderHereAt!)}',
        _ when !_hasLeft => 'Assigned rider',
        (_, final at?) => 'At the door since ${_clock(at)}',
        (final at?, _) => 'Picked up at ${_clock(at)}',
        _ => 'On the way',
      };

  /// "11:06 am", which no line breaks in two.
  static String _clock(DateTime at) => clockLabel(at).replaceAll(' ', '\u00a0');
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
    return switch (gate) {
      RxGate.open => const SizedBox.shrink(),
      RxGate.pending => _RxToCheck(
        rx!,
        isNew: rx!.createdAt.isAfter(order.createdAt),
        names: joinWords([
          for (final l in uncovered(order, rx, find))
            if (l.needsRx) l.name,
        ]),
      ),
      RxGate.rejected when rx?.status == RxStatus.approved => _another(context, rx!, find),
      RxGate.rejected => NoticePanel(
        icon: Icons.front_hand_rounded,
        tone: Tone.bad,
        title: 'Prescription rejected',
        text: rx?.reviewNote ?? '',
      ),
      RxGate.missing => NoticePanel(
        icon: Icons.front_hand_rounded,
        tone: Tone.bad,
        title: 'Prescription missing',
        text: 'Ask $who for a new one, or cancel the order.',
      ),
      RxGate.hidden => const NoticePanel(
        icon: Icons.lock_outline_rounded,
        tone: Tone.plain,
        title: 'Prescription needed',
        text: 'Only a shopkeeper can approve it.',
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
      final number? when number != order.number => 'The last one was used for $number.',
      _ when rx.expiredOn(order.createdAt) => 'The last one has expired.',
      _ =>
        '${joinWords([for (final l in missing) l.name])} '
            '${missing.length == 1 ? 'is' : 'are'} not on the last one.',
    };
    // Of all that is missing nothing would be left.
    final canLeave = missing.isNotEmpty && missing.length < order.lines.length;
    return NoticePanel(
      icon: Icons.front_hand_rounded,
      tone: Tone.bad,
      title: 'New prescription needed',
      text: why,
      action: canLeave ? 'Remove item' : null,
      onAction: () => takeOffOrder(
        context,
        order,
        productId: missing.first.productId,
        title: removeItem,
      ).ignore(),
    );
  }
}

/// The paper that has to be checked before anything is packed. One that was sent after the
/// first was turned down says so.
class _RxToCheck extends StatelessWidget {
  const _RxToCheck(this.rx, {required this.isNew, required this.names});

  final Prescription rx;
  final bool isNew;

  /// What to look for on it.
  final String names;

  @override
  Widget build(BuildContext context) => _RxPanel(
    rx,
    color: context.pal.warnSoft,
    title: isNew ? 'New prescription' : 'Prescription',
    child: Text(
      // "Azithromycin 500" stays together.
      'For ${names.replaceAll(RegExp(r' (?=\d)'), '\u00a0')}',
      style: context.text.bodySmall!.copyWith(color: context.pal.ink),
    ),
  );
}

/// The prescription an order was placed with.
class RxLine extends ConsumerWidget {
  const RxLine(this.rx, {super.key});

  final Prescription rx;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _RxPanel(
    rx,
    title: rx.patientName,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.s,
      children: [
        Text(rx.doctor, style: context.text.bodySmall),
        RxTag(rx, ref.watch(clockProvider)()),
      ],
    ),
  );
}

/// The picture of a prescription beside words about it. A tap opens it.
class _RxPanel extends StatelessWidget {
  const _RxPanel(this.rx, {required this.title, required this.child, this.color});

  final Prescription rx;
  final String title;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Panel(
      color: color,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      onTap: () => openPrescription(context, rx.id, fromOrder: true),
      child: Row(
        children: [
          if (!isLargeText(context)) ...[RxThumb(rx, width: 58), const SizedBox(width: 14)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                WholeWords(child: Text(title, style: context.text.titleMedium)),
                child,
              ],
            ),
          ),
          const SizedBox(width: Gap.s),
          Icon(Icons.chevron_right_rounded, color: context.pal.muted),
        ],
      ),
    ),
  );
}

/// The bill, how it is paid, and what can be done about it.
class BillBlock extends ConsumerWidget {
  const BillBlock(this.order, this.rx, {super.key});

  final Order order;
  final Prescription? rx;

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
                key: ValueKey(payStatus),
                icon: payMethod.icon,
                title: paymentWords(order),
                subtitle: due && status.isOpen && order.changeToBring.isPositive
                    ? 'Rider needs ${order.changeToBring} change'
                    : null,
              ),
            ),
            if (due)
              PanelRow(
                icon: Icons.check_circle_outline_rounded,
                title: 'Mark as paid',
                onTap: () => askHowPaid(context, ref, order),
              ),
            ..._invoiceRows(context, ref, order, rx),
          ],
        ),
      ],
    );
  }
}

/// The ways to give somebody the invoice of [order], and to give money back for it.
List<Widget> _invoiceRows(BuildContext context, WidgetRef ref, Order order, Prescription? rx) {
  final status = order.status, shop = ref.watch(shopProvider);
  final paper = PrintBill.paper(order, rx);
  return [
    if (status != OrderStatus.placed && !status.isFailed) ...[
      // While the bag waits for a rider, the printer is at the top of the page.
      if (status != OrderStatus.packed)
        PanelRow(
          icon: Icons.print_outlined,
          title: 'Print invoice',
          onTap: () => attempt(context, () => InvoiceActions.print(context, paper, shop)),
        ),
      PanelRow(
        icon: Icons.ios_share_rounded,
        title: 'Share invoice',
        onTap: () => attempt(context, () => InvoiceActions.share(context, paper, shop)),
      ),
    ],
    if (order.refundWays(ref.watch(roleProvider)!).isNotEmpty)
      PanelRow(
        icon: Icons.currency_exchange_rounded,
        title: 'Refund',
        onTap: () => showRefund(context, order).ignore(),
      ),
  ];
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
    title: 'Print bill',
    onTap: () => attempt(
      context,
      () => InvoiceActions.print(context, paper(order, rx), ref.read(shopProvider)),
    ),
  );
}

/// Opens a bag that is closed already, to look inside or to change something.
class ReopenBag extends ConsumerWidget {
  const ReopenBag(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelRow(
    icon: Icons.unarchive_outlined,
    title: 'Reopen bag',
    onTap: () => attempt(context, () async {
      await ref.read(decisionsProvider.notifier).send();
      await ref.read(apiProvider).reopenBag(order.id);
    }).ignore(),
  );
}

/// What else can be done with an order that is still open: tell the customer something, or end it.
class OrderActions extends ConsumerWidget {
  const OrderActions(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasNote = order.shopNote.isNotEmpty;
    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.sticky_note_2_outlined,
          title: hasNote ? 'Edit note' : 'Add note',
          subtitle: hasNote ? order.shopNote : null,
          onTap: () => writeShopNote(context, ref, order),
        ),
        if (order.status.index <= OrderStatus.packed.index)
          PanelRow(
            icon: Icons.close_rounded,
            tone: Tone.bad,
            title: 'Cancel order',
            onTap: () {
              // A yes of a moment ago arrives before the no.
              ref.read(decisionsProvider.notifier).send().ignore();
              askToCancel(context, ref, order).ignore();
            },
          )
        else
          PanelRow(
            icon: Icons.phonelink_erase_rounded,
            tone: Tone.bad,
            title: 'Close delivery',
            onTap: () => askToCloseDelivery(context, ref, order),
          ),
      ],
    );
  }
}

/// What can be done with a sale over the counter. For a while it can still be undone.
class SaleActions extends ConsumerWidget {
  const SaleActions(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)(), until = order.createdAt.add(undoSaleFor);
    final rows = [
      ..._invoiceRows(context, ref, order, null),
      if (!order.status.isFailed && now.isBefore(until))
        PanelRow(
          icon: Icons.undo_rounded,
          tone: Tone.bad,
          title: 'Undo sale',
          subtitle: 'Until ${midSentence(dayTimeLabel(until, now))}',
          onTap: () => askToUndoSale(context, ref, order),
        ),
    ];
    // Nothing is left to do with a sale that was undone.
    return rows.isEmpty ? const SizedBox.shrink() : PanelGroup(children: rows);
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
            ReceiptLine('GST included', '${bill.gstIncluded}'),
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
          'Sold on ${fullDateLabel(at)}, ${clockLabel(at)}',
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
    String known(String name) => name.isEmpty ? 'Not recorded' : name;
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
          subtitle: 'Reviewed by',
          icon: Icons.verified_rounded,
        ),
      ],
    );
  }
}
