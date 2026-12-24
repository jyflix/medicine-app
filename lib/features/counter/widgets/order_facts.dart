import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../orders.dart';
import 'cautions.dart';
import 'order_sheets.dart';
import 'rx_look.dart';

/// The blocks of an order's page that stay the same from start to finish: where it goes, the
/// prescription, the money and everything that can be done besides the next step.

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
    // On the road the rider is at the top of the page already.
    final inShop = order.status == OrderStatus.accepted || order.status == OrderStatus.packed;
    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.schedule_rounded,
          title: slotLabel(order.slot, now),
          subtitle: _timing(now),
        ),
        if (order.address case final address?) AddressRow(address: address),
        if (inShop)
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

/// Who brings the order, or that nobody has said yes so far. A tap chooses somebody.
class RiderLine extends ConsumerWidget {
  const RiderLine(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (order.rider case final rider?) {
      return ContactRow(
        contact: rider,
        what: 'Collects it from you',
        onTap: () => giveToRider(context, order),
      );
    }
    final onDuty = ref.watch(riderBooksProvider.select((all) => all.where((b) => b.onDuty).length));
    return PanelRow(
      icon: Icons.two_wheeler_rounded,
      title: 'No rider yet',
      subtitle: !order.isOpenJob
          ? 'Offered to riders once it is packed'
          : onDuty == 0
          ? 'Nobody is on duty'
          : 'Offered to ${count(onDuty, 'rider')} on duty',
      onTap: () => giveToRider(context, order),
    );
  }
}

/// Stops the packing until the prescription is approved, and says what has to happen first.
class RxStop extends StatelessWidget {
  const RxStop({super.key, required this.order, required this.gate, required this.rx});

  final Order order;
  final RxGate gate;
  final Prescription? rx;

  @override
  Widget build(BuildContext context) {
    final who = customerOf(order);
    final names = joinWords([
      for (final l in order.lines)
        if (l.needsRx) l.name,
    ]);
    return switch (gate) {
      RxGate.open => const SizedBox.shrink(),
      RxGate.pending => NoticePanel(
        icon: Icons.front_hand_rounded,
        title: 'Check the prescription first',
        text: '$names cannot leave the shop without it.',
      ),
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
          onTap: () => context.push<void>(Paths.shopPrescription(rx.id)).ignore(),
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
    final due = order.payStatus == PayStatus.due && !order.status.isFailed;
    return Column(
      children: [
        BillPanel(
          bill: order.bill,
          method: order.payMethod,
          status: order.payStatus,
          refunded: order.refunded,
          live: true,
        ),
        Unfold(
          child: !due
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: PanelGroup(
                    children: [
                      PanelRow(
                        icon: Icons.payments_rounded,
                        title: 'Mark as paid',
                        subtitle: '${order.bill.payable} is still to pay',
                        onTap: () => askHowPaid(context, ref, order),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Everything else that can be done with an order.
class MoreActions extends ConsumerWidget {
  const MoreActions({super.key, required this.order, required this.rx});

  final Order order;
  final Prescription? rx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final status = order.status;
    // The bill in the bag names the doctor, who is only written down when the bag is handed
    // over.
    final printed = order.doctorName.isEmpty && rx != null
        ? order.copyWith(doctorName: rx!.doctorName)
        : order;
    final undoUntil = order.createdAt.add(undoWithin);
    return PanelGroup(
      children: [
        if (status.isOpen)
          PanelRow(
            icon: Icons.sticky_note_2_outlined,
            title: 'Note to ${customerOf(order)}',
            subtitle: order.shopNote.isEmpty ? 'Shows on their order page' : order.shopNote,
            onTap: () => writeShopNote(context, ref, order),
          ),
        if (status != OrderStatus.placed && !status.isFailed) ...[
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
        if (order.isCounter && !status.isFailed && now.isBefore(undoUntil))
          PanelRow(
            icon: Icons.undo_rounded,
            tone: Tone.bad,
            title: 'Undo this sale',
            subtitle: 'Until ${dayTimeLabel(undoUntil, now).toLowerCase()}',
            onTap: () => askToUndoSale(context, ref, order),
          ),
        if (status.index <= OrderStatus.packed.index)
          PanelRow(
            icon: Icons.close_rounded,
            tone: Tone.bad,
            title: 'Cancel this order',
            onTap: () => askToCancel(context, ref, order),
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

/// A sale over the counter, the way it was printed: what was bought, the total and how it
/// was paid.
class SaleReceipt extends StatelessWidget {
  const SaleReceipt(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final bill = order.bill;
    final undone = order.status.isFailed;
    return ReceiptPaper(
      child: Column(
        children: [
          for (final line in order.lines)
            ReceiptLine('${line.qty} x ${line.name}', '${line.total}'),
          const ReceiptRule(),
          if (bill.couponOff.isPositive) ReceiptLine('Discount', '${-bill.couponOff}'),
          ReceiptLine('Total', '${bill.total}', strong: true),
          ReceiptLine('GST in these prices', '${bill.gstIncluded}'),
          ReceiptLine(undone ? 'Was paid by' : 'Paid by', order.payMethod.label),
        ],
      ),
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
          subtitle: 'Doctor',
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
