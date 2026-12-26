import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../../staff/door_code.dart';
import '../../staff/order_steps.dart' show firstNameOf;

/// The order is taken. The one thing left to do on the phone is to say the code for the door,
/// so it pops open by itself and stays large.
class SentHomeScreen extends ConsumerStatefulWidget {
  const SentHomeScreen(this.order, {super.key});

  final Order order;

  @override
  ConsumerState<SentHomeScreen> createState() => _SentHomeScreenState();
}

class _SentHomeScreenState extends ConsumerState<SentHomeScreen> {
  bool _open = false;
  Timer? _opens;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _open = true;
    } else {
      // Once the page has come in, so that the eye sees the capsules pop.
      _opens ??= Timer(Motion.base, () => setState(() => _open = true));
    }
  }

  @override
  void dispose() {
    _opens?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.row(Col.orders, widget.order.id) ?? widget.order;
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final code = widget.order.deliveryCode, who = order.customer;
    return AppPage(
      title: 'Tell them this code',
      subtitle: '${order.number} for ${who.name}',
      bottom: CapsuleButton(
        label: 'Done',
        celebrate: false,
        onPressed: () => Navigator.pop(context),
      ),
      children: [
        if (code != null)
          Arrive(
            child: CodeBlister(code: code, caption: 'For the rider at the door', startOpen: _open),
          ),
        Arrive(
          index: 1,
          child: PanelGroup(
            children: [
              ContactRow(contact: who, what: phoneLabel(who.phone)),
              PanelRow(
                icon: Icons.sms_outlined,
                title: 'Send ${firstNameOf(who.name)} the code',
                subtitle: 'With what it comes to, on WhatsApp',
                onTap: () => sendDoorCode(context, order, shop),
              ),
            ],
          ),
        ),
        Arrive(
          index: 2,
          child: PanelGroup(
            children: [
              PanelRow(
                icon: Icons.schedule_rounded,
                title: slotLabel(order.slot, now),
                subtitle: switch (order.eta) {
                  final eta? when !order.isScheduled => 'There by about ${clockLabel(eta)}',
                  _ => null,
                },
              ),
              PanelRow(
                icon: order.payMethod.icon,
                title: switch (order.payMethod) {
                  PayMethod.cash => '${order.bill.payable} in cash',
                  final method => '${order.bill.payable} by ${method.phrase}',
                },
                subtitle: order.payWith == null
                    ? 'They pay at the door'
                    : 'They pay with ${order.payWith}. The rider brings '
                          '${order.changeToBring} change.',
              ),
              PanelRow(
                icon: Icons.receipt_long_rounded,
                title: 'See the order',
                subtitle: order.status == OrderStatus.packed
                    ? 'Packed, riders have heard of it'
                    : 'It is with the orders to pack',
                onTap: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
