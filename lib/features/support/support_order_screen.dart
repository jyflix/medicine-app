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
import '../staff/words.dart' show placedWords;
import 'tickets.dart';
import 'widgets/ticket_row.dart';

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
    final asked = ref.watch(askedAboutProvider)[order.id];
    final tickets = unsolvedFirst(ref.watch(deskProvider).where((t) => t.orderId == order.id));
    return AppPage(
      title: order.number,
      subtitle: placedWords(order, now),
      hero: Unfold(child: onRoad && order.address != null ? _Road(order) : null),
      bottom: _next(order, asked),
      children: [
        if (order.status.isOpen) ProgressPanel(order, now: now) else EndPanel(order, now: now),
        _People(order, asked: asked),
        if (order.customerNote.isNotEmpty) CustomerNote(order),
        if (tickets.isNotEmpty)
          Section(
            'Tickets',
            child: PanelGroup(
              children: [
                for (final t in tickets)
                  TicketRow(
                    t,
                    key: ValueKey(t.id),
                    now: now,
                    onTap: t.id == asked?.id ? () => _write(context, ref, order) : null,
                  ),
              ],
            ),
          ),
        Section('Items', child: OrderLinesPanel(lines: order.lines)),
        Section(
          'Bill',
          child: BillPanel(bill: order.bill, refunded: order.refunded),
        ),
        Section(
          'Order updates',
          child: Panel(
            child: OrderTimeline(order: order, me: ref.watch(sessionProvider)?.userId, now: now),
          ),
        ),
      ],
    );
  }

  /// What support does with an order: answer whoever waits for it, and give money back.
  Widget? _next(Order order, ChatThread? asked) {
    final refund = order.refundWays(ref.watch(roleProvider) ?? Role.support).isEmpty
        ? null
        : CapsuleButton(
            label: 'Refund',
            icon: Icons.undo_rounded,
            tone: ButtonTone.soft,
            onPressed: () => showRefund(context, order).ignore(),
          );
    if (asked?.waitingSince == null) return refund;
    final reply = WriteButton(order);
    return refund == null ? reply : ButtonRow(least: 240, buttons: [(1, refund), (1, reply)]);
  }
}

/// Opens what the customer of [order] asked about it, or the chat of the order.
void _write(BuildContext context, WidgetRef ref, Order order) =>
    attempt(context, () => openConversation(context, ref, order)).ignore();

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

/// Who is involved. A tap opens their page, and everybody can be called and written to from here.
class _People extends ConsumerWidget {
  const _People(this.order, {required this.asked});

  final Order order;

  /// The ticket about it that is not solved.
  final ChatThread? asked;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelGroup(
    children: [
      _person(
        context,
        ref,
        order.customer,
        'Customer',
        // Somebody without an account cannot read a message.
        onChat: order.hasAccount ? () => _write(context, ref, order) : null,
        waiting: asked?.waitingSince != null,
      ),
      if (order.rider case final rider?)
        _person(
          context,
          ref,
          rider,
          'Rider',
          // They read the chat of an order for as long as they have it.
          onChat: order.status.isOpen && order.hasAccount
              ? () => openOrderChat(context, ref, order.id).ignore()
              : null,
        )
      else if (order.status.isOpen)
        const PanelRow(icon: Icons.two_wheeler_rounded, title: 'No rider yet'),
      if (order.address case final address?) AddressRow(address: address),
    ],
  );

  Widget _person(
    BuildContext context,
    WidgetRef ref,
    Contact who,
    String what, {
    VoidCallback? onChat,
    bool waiting = false,
  }) {
    final account = ref.row(Col.users, who.id);
    // The number is on the order. If it is missing there, the account may have it.
    final phone = who.phone.isEmpty ? account?.phone ?? '' : who.phone;
    return ContactRow(
      contact: Contact(id: who.id, name: who.name, phone: phone),
      what: what,
      onChat: onChat,
      chatBadge: waiting ? 1 : 0,
      onTap: account == null
          ? null
          : () => context.push<void>(Paths.supportPerson(who.id)).ignore(),
    );
  }
}
