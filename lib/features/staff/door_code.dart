import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// Whether somebody who ordered by phone may still ring up for [order]'s code. They have no
/// other way to see it, so the shop tells them until the rider is at the door.
bool asksForCode(Order order) =>
    order.byPhone &&
    order.deliveryCode != null &&
    order.status.isOpen &&
    order.status != OrderStatus.arrived;

/// The code for the door of an order by phone, and a button that sends it to them in writing.
class DoorCodeRow extends ConsumerWidget {
  const DoorCodeRow(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelRow(
    icon: Icons.password_rounded,
    title: order.deliveryCode!,
    subtitle: 'Delivery code',
    trailing: RoundButton(
      icon: Icons.send_rounded,
      label: 'Send code on WhatsApp',
      color: context.pal.soft,
      ink: context.pal.onSoft,
      onTap: () => sendDoorCode(context, order, ref.read(shopProvider)),
    ),
  );
}

/// Opens a message to the customer with the code in it.
Future<void> sendDoorCode(BuildContext context, Order order, ShopSettings shop) =>
    Launch.whatsapp(context, order.customer.phone, text: codeText(order, shop));

/// What somebody who ordered by phone needs in writing: when it comes, what it costs and the
/// code. Not what is in the bag, because others may read it.
String codeText(Order order, ShopSettings shop) {
  final Order(:slot, :eta, :deliveryCode, :payWith) = order;
  final when = order.isScheduled && slot != null
      ? ' on ${dateLabel(slot.start, order.createdAt)}, between ${clockLabel(slot.start)} and '
            '${clockLabel(slot.end)}'
      : eta == null
      ? ''
      : ' at about ${clockLabel(eta)}';
  return [
    '${shop.name} brings your order ${order.number}$when.',
    'It comes to ${order.bill.payable}, ${switch (order.payMethod) {
      PayMethod.upi => 'by UPI',
      PayMethod.card => 'by card',
      _ when payWith != null => 'and the rider brings change for $payWith',
      _ => 'in cash',
    }}.',
    if (deliveryCode != null) 'Give the rider this code at the door: $deliveryCode.',
  ].join(' ');
}
