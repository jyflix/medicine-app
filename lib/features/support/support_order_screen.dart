import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../admin/widgets/older_orders.dart';
import '../admin/widgets/order_panels.dart';
import '../admin/widgets/pulse.dart';
import '../admin/widgets/refund_sheet.dart';
import '../admin/widgets/section.dart';
import '../common/order_parts.dart';
import '../counter/orders.dart' show customerOf;
import '../counter/widgets/order_facts.dart' show CustomerNote;
import 'tickets.dart';

/// Everything about one order that helps to answer a question about it: where it is, who has
/// it, what was in it and where the money went.
class SupportOrderScreen extends ConsumerStatefulWidget {
  const SupportOrderScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SupportOrderScreen> createState() => _SupportOrderScreenState();
}

class _SupportOrderScreenState extends ConsumerState<SupportOrderScreen> with EveryMinute {
  @override
  Widget build(BuildContext context) {
    final now = this.now, order = ref.watch(anyOrderProvider(widget.id));
    if (order == null) {
      return AppPage(
        children: [
          EmptyState(
            art: const Spot(SpotKind.orders),
            title: 'This order is not here',
            body: 'It may be older than what this phone carries.',
            action: 'See all orders',
            onAction: () => context.go(Paths.supportOrders),
          ),
        ],
      );
    }
    final onRoad = order.status == OrderStatus.pickedUp || order.status == OrderStatus.arrived;
    final tickets = [...ref.watch(deskProvider).where((t) => t.orderId == order.id)];
    return AppPage(
      title: order.number,
      subtitle:
          '${order.isCounter ? 'Sold' : 'Placed'} ${midSentence(dayTimeLabel(order.createdAt, now))}',
      hero: Unfold(child: onRoad && order.address != null ? _Road(order) : null),
      bottom: order.isCounter ? null : _Next(order),
      children: [
        if (order.status.isOpen) ProgressPanel(order, now: now) else EndPanel(order, now: now),
        if (tickets.isNotEmpty)
          PanelGroup(
            children: [
              for (final t in tickets)
                PanelRow(
                  key: ValueKey(t.id),
                  icon: Icons.forum_rounded,
                  title: t.subject,
                  subtitle: switch (t.status) {
                    TicketStatus.open => 'Waiting for an answer',
                    TicketStatus.waiting => 'Answered',
                    TicketStatus.resolved => 'Solved',
                  },
                  onTap: () => context.push<void>(Paths.supportTicket(t.id)).ignore(),
                ),
            ],
          ),
        _People(order),
        if (order.customerNote.isNotEmpty) CustomerNote(order),
        Section(count(order.units, 'item'), child: OrderLinesPanel(lines: order.lines)),
        BillPanel(bill: order.bill, refunded: order.refunded, atCounter: order.isCounter),
        Section(
          'What happened',
          child: Panel(
            child: OrderTimeline(order: order, me: ref.watch(sessionProvider)?.userId, now: now),
          ),
        ),
      ],
    );
  }
}

/// What support does with an order: write to whoever it is for, and give money back.
class _Next extends ConsumerWidget {
  const _Next(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final write = CapsuleButton(
      label: 'Write to ${customerOf(order)}',
      icon: Icons.chat_bubble_rounded,
      celebrate: false,
      onPressed: () async {
        final thread = await ref.read(apiProvider).orderChat(order.id);
        if (context.mounted) context.push<void>(Paths.chat(thread.id)).ignore();
      },
    );
    if (!refundLeft(order).isPositive) return write;
    final refund = CapsuleButton(
      label: 'Refund',
      icon: Icons.undo_rounded,
      tone: ButtonTone.soft,
      onPressed: () => showRefund(context, order),
    );
    // Side by side as long as the words fit.
    return MediaQuery.textScalerOf(context).scale(16) < 21 && MediaQuery.widthOf(context) > 350
        ? Row(
            spacing: Gap.m,
            children: [
              Expanded(flex: 2, child: refund),
              Expanded(flex: 3, child: write),
            ],
          )
        : Column(mainAxisSize: MainAxisSize.min, spacing: Gap.s, children: [refund, write]);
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
    final customer = order.customer, rider = order.rider;
    return PanelGroup(
      children: [
        if (order.isCounter && ref.row(Col.users, customer.id) == null)
          PanelRow(
            icon: Icons.person_rounded,
            title: customer.name.isEmpty ? 'Walk-in customer' : customer.name,
            subtitle: customer.phone.isEmpty ? 'Bought at the counter' : phoneLabel(customer.phone),
          )
        else
          _person(context, ref, customer, 'Customer'),
        if (rider != null)
          _person(context, ref, rider, 'Delivery partner')
        else if (order.status.isOpen)
          const PanelRow(icon: Icons.two_wheeler_rounded, title: 'No rider yet'),
        if (order.address case final address?) AddressRow(address: address),
      ],
    );
  }

  Widget _person(BuildContext context, WidgetRef ref, Contact who, String what) {
    final account = ref.row(Col.users, who.id);
    // The order keeps no phone numbers once it is over, but the account has them.
    final phone = who.phone.isEmpty ? account?.phone ?? '' : who.phone;
    return ContactRow(
      contact: Contact(id: who.id, name: who.name, phone: phone, detail: who.detail),
      what: what,
      onTap: account == null
          ? null
          : () => context.push<void>(Paths.supportPerson(who.id)).ignore(),
    );
  }
}
