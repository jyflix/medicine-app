import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart' show rowWords, tied;
import '../../common/order_parts.dart';
import '../../staff/door_code.dart';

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
      title: 'Order placed',
      subtitle: order.number,
      bottom: CapsuleButton(
        label: 'Done',
        celebrate: false,
        onPressed: () => Navigator.pop(context),
      ),
      children: [
        if (code != null)
          Arrive(
            child: CodeBlister(
              code: code,
              title: 'Delivery code',
              caption: 'For the rider at the door',
              startOpen: _open,
            ),
          ),
        Arrive(
          index: 1,
          child: CapsuleButton(
            label: 'Share code',
            icon: Icons.ios_share_rounded,
            tone: ButtonTone.soft,
            celebrate: false,
            onPressed: () => sendDoorCode(context, order, shop),
          ),
        ),
        Arrive(
          index: 2,
          child: PanelGroup(
            children: [
              ContactRow(contact: who, what: phoneLabel(who.phone)),
              PanelRow(
                icon: Icons.schedule_rounded,
                // "8 am to 10 am" stays in one piece.
                title: tied(
                  context,
                  slotLabel(order.slot, now),
                  context.text.titleMedium!,
                  rowWords(context),
                ),
                subtitle: switch (order.eta) {
                  final eta? when !order.isScheduled => 'Arriving by ${clockLabel(eta)}',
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
                    ? null
                    : '${order.changeToBring} change for ${order.payWith}',
              ),
              PanelRow(
                icon: Icons.receipt_long_rounded,
                title: 'View order',
                onTap: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
