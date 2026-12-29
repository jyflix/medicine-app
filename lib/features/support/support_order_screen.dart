import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import '../common/order_parts.dart';
import '../staff/desk_views.dart';
import '../staff/older_orders.dart';
import '../staff/order_facts.dart' show CustomerNote;
import '../staff/order_panels.dart';
import '../staff/pulse.dart';
import '../staff/refund_sheet.dart';
import '../staff/section.dart';
import 'tickets.dart';

/// Everything about one order that helps to answer a question about it: where it is, who has
/// it, what was in it and where the money went.
class SupportOrderScreen extends ConsumerStatefulWidget {
  const SupportOrderScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SupportOrderScreen> createState() => _SupportOrderScreenState();
}

class _SupportOrderScreenState extends ConsumerState<SupportOrderScreen> with MinutePage {
  @override
  Widget build(BuildContext context) {
    final now = this.now, order = ref.watch(anyOrderProvider(widget.id));
    if (order == null) {
      return AppPage(
        children: [
          EmptyState(
            art: const Spot(SpotKind.orders),
            title: 'Order not found',
            action: 'All orders',
            onAction: () => context.go(Paths.supportOrders),
          ),
        ],
      );
    }
    final onRoad = order.status == OrderStatus.pickedUp || order.status == OrderStatus.arrived;
    final solved = [
      for (final t in ref.watch(ticketsByStatusProvider)[TicketStatus.resolved]!)
        if (t.orderId == order.id) t,
    ];
    return AppPage(
      title: order.number,
      hero: Unfold(child: onRoad && order.address != null ? _Road(order) : null),
      bottom: _Next(order),
      children: [
        if (order.status.isOpen) ProgressPanel(order, now: now) else EndPanel(order, now: now),
        // One that is not solved is behind the button below.
        if (solved.isNotEmpty)
          PanelGroup(
            children: [
              for (final t in solved)
                PanelRow(
                  key: ValueKey(t.id),
                  icon: Icons.forum_rounded,
                  title: t.subject,
                  trailing: const Tag('Solved', tone: Tone.good),
                  onTap: () => context.push<void>(Paths.supportTicket(t.id)).ignore(),
                ),
            ],
          ),
        _People(order),
        if (order.customerNote.isNotEmpty) CustomerNote(order),
        Section('Items', child: OrderLinesPanel(lines: order.lines)),
        BillPanel(bill: order.bill, refunded: order.refunded),
        Section(
          'Order updates',
          child: Panel(
            child: OrderTimeline(order: order, me: ref.watch(sessionProvider)?.userId, now: now),
          ),
        ),
      ],
    );
  }
}

/// What support does with an order: write to whoever it is for, and give money back. Somebody
/// without an account cannot read a message, so they get a call.
class _Next extends ConsumerWidget {
  const _Next(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = order.customer.phone;
    final write = order.hasAccount
        ? WriteButton(order)
        : phone.isEmpty
        ? null
        : CapsuleButton(
            label: 'Call',
            icon: Icons.call_rounded,
            celebrate: false,
            onPressed: () => Launch.call(context, phone),
          );
    if (order.refundWays(ref.watch(roleProvider) ?? Role.support).isEmpty) {
      return write ?? const SizedBox.shrink();
    }
    final refund = CapsuleButton(
      label: 'Refund',
      icon: Icons.undo_rounded,
      tone: ButtonTone.soft,
      onPressed: () => showRefund(context, order).ignore(),
    );
    return ButtonRow(least: 240, buttons: [(1, refund), if (write != null) (1, write)]);
  }
}

/// Where the rider is, which is what most people ask.
class _Road extends ConsumerWidget {
  const _Road(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    height: 230,
    child: LiveMap(
      shop: ref.watch(shopProvider.select((s) => s.at)),
      home: order.address!.at,
      path: order.path,
      rider: order.riderAt,
      heading: order.riderHeading,
      interactive: false,
    ),
  );
}

/// Who is involved. A tap opens their page, and everybody can be called from here.
class _People extends ConsumerWidget {
  const _People(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PanelGroup(
      children: [
        _person(context, ref, order.customer, 'Customer'),
        if (order.rider case final rider?)
          _person(context, ref, rider, 'Rider')
        else if (order.status.isOpen)
          const PanelRow(icon: Icons.two_wheeler_rounded, title: 'No rider yet'),
        if (order.address case final address?) AddressRow(address: address),
      ],
    );
  }

  Widget _person(BuildContext context, WidgetRef ref, Contact who, String what) {
    final account = ref.row(Col.users, who.id);
    // The number is on the order. If it is missing there, the account may have it.
    final phone = who.phone.isEmpty ? account?.phone ?? '' : who.phone;
    return ContactRow(
      contact: Contact(id: who.id, name: who.name, phone: phone),
      what: what,
      onTap: account == null
          ? null
          : () => context.push<void>(Paths.supportPerson(who.id)).ignore(),
    );
  }
}
