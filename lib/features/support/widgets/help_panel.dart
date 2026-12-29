import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/credit_sheet.dart';
import '../../staff/refund_sheet.dart';
import '../../staff/row_face.dart';
import '../../staff/words.dart';
import '../chats.dart';
import '../tickets.dart';
import 'order_strip.dart';
import 'product_card.dart';
import 'reported.dart';
import 'saved_replies.dart';

/// A strip above a conversation that can be pulled down. Below it is everything needed to
/// help somebody without leaving: their orders, the money, and what to do with the ticket. For a
/// report it is what was reported.
class HelpPanel extends ConsumerStatefulWidget {
  const HelpPanel(this.ticket, {super.key, required this.suggest});

  final ChatThread ticket;

  /// Puts words into the field below the conversation.
  final ValueChanged<String> suggest;

  @override
  ConsumerState<HelpPanel> createState() => _HelpPanelState();
}

class _HelpPanelState extends ConsumerState<HelpPanel> with SingleTickerProviderStateMixin {
  /// 0 is closed, 1 open.
  late final _open = AnimationController.unbounded(vsync: this, value: _isOpen ? 1 : 0);
  final _inside = GlobalKey();

  /// Nobody understands a report before they have seen what it is about.
  late bool _isOpen = widget.ticket.isReport && widget.ticket.status != TicketStatus.resolved;

  /// The item of the order that is being given back.
  int? _item;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Whoever starts writing needs the room for the conversation.
    final writes = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (writes && _isOpen) _go(false);
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  void _go(bool open, [double speed = 0]) {
    if (open != _isOpen) {
      Haptics.tick();
      setState(() => _isOpen = open);
    }
    final to = open ? 1.0 : 0.0;
    if (Motion.reduced(context)) {
      _open.value = to;
      return;
    }
    _open
        .animateWith(
          SpringSimulation(Motion.snappy, _open.value, to, speed.clamp(-4, 4), snapToEnd: true),
        )
        .ignore();
  }

  /// Gives money back, and leaves the words that go with it in the field.
  Future<void> _refund(Order order, [int? item]) async {
    final ticket = widget.ticket, hand = TicketHand.of(context, ref);
    setState(() => _item = item);
    final back = await showRefund(context, order, item: item);
    if (!mounted) return;
    setState(() => _item = null);
    if (back == null) return;
    final me = ref.read(meProvider);
    if (ticket.agentId == null && me != null && ticket.isFor(me)) hand.take(ticket, quiet: true);
    _go(false);
    widget.suggest(sorryFor(back, name: firstNameOf(ticket.customerName)));
  }

  double get _height => math.max(1, _inside.currentContext?.size?.height ?? 320);

  void _drag(DragUpdateDetails d) =>
      _open.value = (_open.value + d.delta.dy / _height).clamp(0.0, 1.0);

  void _release(DragEndDetails d) {
    final speed = d.velocity.pixelsPerSecond.dy / _height;
    _go(speed.abs() > 0.8 ? speed > 0 : _open.value > 0.5, speed);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket, pal = context.pal;
    return LayoutBuilder(
      builder: (context, box) {
        final side = pageInset(box.maxWidth);
        return GestureDetector(
          onVerticalDragUpdate: _drag,
          onVerticalDragEnd: _release,
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // What is behind the strip slides out from under it, and scrolls when a small
              // phone has no room for all of it.
              Flexible(
                child: AnimatedBuilder(
                  animation: _open,
                  builder: (context, child) => _open.value <= 0
                      ? const SizedBox(width: double.infinity)
                      : ClipRect(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: math.min(1, _open.value),
                            child: child,
                          ),
                        ),
                  child: SingleChildScrollView(
                    key: _inside,
                    padding: EdgeInsets.fromLTRB(side, Gap.xs, side, Gap.s),
                    child: t.isReport ? Reported(t) : _Inside(t, item: _item, onRefund: _refund),
                  ),
                ),
              ),
              Pressable(
                onTap: () => _go(!_isOpen),
                depth: 0.99,
                haptic: false,
                label: _isOpen
                    ? 'Close the details'
                    : 'Details: ${[for (final (words, _) in _summary(ref)) words].join(', ')}',
                shape: const RoundedRectangleBorder(),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 2, side, 6),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final (words, tone) in _summary(ref)) Tag(words, tone: tone),
                              ],
                            ),
                          ),
                          Springy(
                            target: _isOpen ? 1 : 0,
                            builder: (context, t, child) =>
                                Transform.rotate(angle: math.pi * t, child: child),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(Icons.expand_more_rounded, color: pal.primaryText),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      DecoratedBox(
                        decoration: ShapeDecoration(color: pal.line, shape: const StadiumBorder()),
                        child: const SizedBox(width: 40, height: 5),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// What is worth knowing before anything is opened.
  List<(String, Tone?)> _summary(WidgetRef ref) {
    final t = widget.ticket, me = ref.watch(sessionProvider.select((s) => s?.userId));
    final order = ref.row(Col.orders, t.orderId);
    return [
      (order == null ? t.orderNumber ?? t.topic : '${order.number}, ${whereabouts(order)}', null),
      if (t.priority == TicketPriority.high) ('High priority', Tone.bad),
      if (t.priority == TicketPriority.low) ('Low priority', Tone.plain),
      // Two people answering the same question looks careless.
      if (t.agentId != null && t.agentId != me)
        ('With ${firstNameOf(t.agentName ?? '')}', t.isForPharmacist ? null : Tone.warn)
      else if (t.agentId == null && t.isForPharmacist && t.status == TicketStatus.open)
        ('With the pharmacist', null),
    ];
  }
}

class _Inside extends ConsumerWidget {
  const _Inside(this.ticket, {required this.item, required this.onRefund});

  final ChatThread ticket;
  final int? item;
  final void Function(Order order, [int? item]) onRefund;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asker = ref.row(Col.users, ticket.customerId);
    final about = ref.row(Col.orders, ticket.orderId);
    final delivers = asker?.role == Role.rider;
    final orders = [
      for (final o in ref.watch(ordersProvider))
        if ((delivers ? o.rider?.id : o.customer.id) == ticket.customerId && o.id != about?.id) o,
    ];
    // Whatever is on its way right now is usually what it is about.
    final open = about?.status.isOpen ?? false
        ? null
        : orders.where((o) => o.status.isOpen).firstOrNull;
    final last = orders.where((o) => o.id != open?.id).take(3).toList();
    final me = ref.watch(meProvider), role = me?.role ?? Role.support;
    final product = ref.row(Col.products, ticket.productId);
    final canRefund = about != null && about.refundWays(role).isNotEmpty;
    final hand = TicketHand.of(context, ref), solved = ticket.status == TicketStatus.resolved;
    final answers = me != null && ticket.isFor(me) && !solved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        if (about != null)
          OrderStrip(
            about,
            role: role,
            item: item,
            onItem: canRefund && about.refundLeft.isPositive && about.itemsLeft.isNotEmpty
                ? (item) => onRefund(about, item)
                : null,
          ),
        if (open != null) OrderStrip(open, role: role),
        if (product != null) ProductStrip(product),
        PanelGroup(
          children: [
            if (canRefund)
              PanelRow(
                icon: Icons.undo_rounded,
                title: 'Refund ${about.number}',
                subtitle: about.refundLeft.isZero
                    ? 'Paid with ${count(about.refundPoints, 'point')}'
                    : about.refunded.isPositive
                    ? '${about.refunded} refunded, up to ${about.refundLeft} more'
                    : 'Up to ${about.refundLeft}',
                onTap: () => onRefund(about),
              ),
            if (asker?.role == Role.customer) _Wallet(asker!),
            if (answers && ticket.agentId != me.id)
              PanelRow(
                icon: Icons.support_agent_rounded,
                title: 'Take it',
                subtitle: ticket.agentId == null
                    ? 'Nobody has it yet'
                    : 'From ${firstNameOf(ticket.agentName ?? '')}',
                onTap: () => hand.take(ticket),
              )
            else if (answers)
              PanelRow(
                icon: Icons.move_to_inbox_rounded,
                title: 'Give it back',
                subtitle: 'For whoever has time first',
                onTap: () => hand.giveBack(ticket),
              ),
            if (!ticket.isForPharmacist && !solved)
              PanelRow(
                icon: Icons.medication_rounded,
                title: 'Hand to the pharmacist',
                subtitle: 'A question about a medicine',
                onTap: () => hand.toPharmacist(ticket),
              ),
            if (asker != null)
              PanelRow(
                leading: rowFace(context, name: asker.name, tint: asker.tint, size: 42),
                title: asker.name,
                subtitle: asker.role == Role.customer ? phoneLabel(asker.phone) : asker.role.label,
                onTap: () => context.push<void>(personPath(role, asker.id)).ignore(),
              ),
          ],
        ),
        CapsuleTabs<TicketPriority>(
          options: const [
            Choice(TicketPriority.low, 'Low'),
            Choice(TicketPriority.normal, 'Normal'),
            Choice(TicketPriority.high, 'High priority'),
          ],
          value: ticket.priority,
          onChanged: (priority) => attempt(
            context,
            () => ref.read(apiProvider).updateTicket(ticket.id, priority: priority),
          ).ignore(),
        ),
        if (last.isNotEmpty) ...[
          SectionTitle(delivers ? 'Earlier deliveries' : 'Earlier orders'),
          _Earlier(last, role: role),
        ],
      ],
    );
  }
}

/// What is in the wallet, and the way to put something in.
class _Wallet extends ConsumerWidget {
  const _Wallet(this.customer);

  final AppUser customer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = Money(ref.watch(balanceOfProvider((customer.id, LedgerKind.wallet))));
    final points = ref.watch(balanceOfProvider((customer.id, LedgerKind.points)));
    return PanelRow(
      icon: Icons.account_balance_wallet_rounded,
      title: 'Credit the wallet',
      subtitle: '$wallet and ${count(points, 'point')} in it now',
      onTap: () => showCredit(context, customer),
    );
  }
}

class _Earlier extends ConsumerWidget {
  const _Earlier(this.orders, {required this.role});

  final List<Order> orders;
  final Role role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    return PanelGroup(
      children: [
        for (final o in orders)
          PanelRow(
            key: ValueKey(o.id),
            title: o.number,
            subtitle:
                '${dayLabel(o.createdAt, now)}, ${o.status.labelFor(o, staff: true).toLowerCase()}',
            value: '${o.bill.total}',
            onTap: () => context.push<void>(Paths.orderFor(role, o.id)).ignore(),
          ),
      ],
    );
  }
}
