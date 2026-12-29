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
import '../../staff/section.dart';
import '../../staff/words.dart';
import '../chats.dart';
import '../tickets.dart';
import 'order_strip.dart';
import 'product_card.dart';
import 'reported.dart';
import 'saved_replies.dart';

/// What a ticket is about, above the conversation. Pulled down it has everything needed to help
/// somebody without leaving: their orders, the money, and what to do with the ticket. For a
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
    final t = widget.ticket;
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
              _strip(side),
            ],
          ),
        );
      },
    );
  }

  /// What is in sight all the time. All of it can be tapped.
  Widget _strip(double side) {
    final summary = _summary(ref), subject = widget.ticket.subject;
    return Pressable(
      onTap: () => _go(!_isOpen),
      depth: 0.99,
      haptic: false,
      label: _isOpen
          ? 'Close the details'
          : 'Details: ${[subject, for (final (words, _) in summary) words].join(', ')}',
      shape: const RoundedRectangleBorder(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, Gap.s, side, Gap.m),
        child: Row(
          spacing: Gap.m,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 7,
                children: [
                  Text(
                    subject,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall,
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final (words, tone) in summary) Tag(words, tone: tone)],
                  ),
                ],
              ),
            ),
            _DetailsButton(open: _isOpen),
          ],
        ),
      ),
    );
  }

  /// What is worth knowing before anything is opened.
  List<(String, Tone?)> _summary(WidgetRef ref) {
    final t = widget.ticket, me = ref.watch(sessionProvider.select((s) => s?.userId));
    final order = ref.row(Col.orders, t.orderId);
    return [
      (order == null ? t.orderNumber ?? t.topic : '${order.number}, ${whereabouts(order)}', null),
      if (t.priority == TicketPriority.high) ('Urgent', Tone.bad),
      if (t.priority == TicketPriority.low) ('Low priority', Tone.plain),
      if (order != null && order.refunded.isPositive) ('${order.refunded} refunded', Tone.good),
      // Two people answering the same question looks careless.
      if (t.agentId != null && t.agentId != me)
        ('With ${firstNameOf(t.agentName ?? '')}', t.isForPharmacist ? null : Tone.warn)
      else if (t.agentId == null && t.isForPharmacist && t.status == TicketStatus.open)
        ('With pharmacist', null),
    ];
  }
}

/// Says that there is more, and points to where it is.
class _DetailsButton extends StatelessWidget {
  const _DetailsButton({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, roomy = context.roomy;
    return DecoratedBox(
      decoration: ShapeDecoration(color: pal.soft, shape: const StadiumBorder()),
      child: Padding(
        padding: EdgeInsets.fromLTRB(roomy ? 14 : 9, 9, 9, 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            if (roomy)
              Text('Details', style: context.text.labelMedium!.copyWith(color: pal.onSoft)),
            Springy(
              target: open ? 0.5 : 0,
              builder: (context, turn, arrow) =>
                  RotationTransition(turns: AlwaysStoppedAnimation(turn), child: arrow),
              child: Icon(Icons.expand_more_rounded, size: 20, color: pal.onSoft),
            ),
          ],
        ),
      ),
    );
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
        _Actions([
          if (canRefund)
            (
              icon: Icons.undo_rounded,
              label: 'Refund',
              sum: about.refundLeft.isZero
                  ? count(about.refundPoints, 'point')
                  : '${about.refundLeft}',
              onTap: () => onRefund(about),
            ),
          if (asker?.role == Role.customer)
            (
              icon: Icons.account_balance_wallet_rounded,
              label: 'Add credit',
              sum: '${Money(ref.watch(balanceOfProvider((asker!.id, LedgerKind.wallet))))}',
              onTap: () => showCredit(context, asker),
            ),
          if (answers && ticket.agentId != me.id)
            (
              icon: Icons.support_agent_rounded,
              label: 'Assign to me',
              sum: null,
              onTap: () => hand.take(ticket),
            )
          else if (answers)
            (
              icon: Icons.person_remove_rounded,
              label: 'Unassign',
              sum: null,
              onTap: () => hand.giveBack(ticket),
            ),
          if (!ticket.isForPharmacist && !solved)
            (
              icon: Icons.medication_rounded,
              label: 'Send to pharmacist',
              sum: null,
              onTap: () => hand.toPharmacist(ticket),
            ),
        ]),
        if (!solved) Section('Priority', child: _Priority(ticket)),
        if (asker != null)
          Section(
            asker.role.label,
            child: PanelGroup(
              children: [
                PanelRow(
                  leading: rowFace(context, name: asker.name, tint: asker.tint, size: 42),
                  title: asker.name,
                  onTap: () => context.push<void>(personPath(role, asker.id)).ignore(),
                ),
                for (final o in last)
                  _Earlier(o, role: role, now: ref.watch(clockProvider)(), key: ValueKey(o.id)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Something that can be done for whoever asked, and the sum it is about.
typedef _Action = ({IconData icon, String label, String? sum, VoidCallback onTap});

/// The buttons that do it, two beside each other. One that is left over gets the whole width, and
/// so do all of them when letters are very large.
class _Actions extends StatelessWidget {
  const _Actions(this.actions);

  final List<_Action> actions;

  @override
  Widget build(BuildContext context) {
    final beside = context.roomy ? 2 : 1;
    return Column(
      spacing: Gap.m,
      children: [
        for (var i = 0; i < actions.length; i += beside)
          if (beside == 1 || i + 1 == actions.length)
            _button(context, actions[i], wide: true)
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.m,
                children: [
                  for (final action in actions.sublist(i, i + 2))
                    Expanded(child: _button(context, action)),
                ],
              ),
            ),
      ],
    );
  }

  Widget _button(BuildContext context, _Action action, {bool wide = false}) {
    final (:icon, :label, :sum, :onTap) = action;
    final words = Text(label, style: context.text.titleSmall);
    final amount = sum == null
        ? null
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              sum,
              style: numberStyle(15, weight: FontWeight.w600, color: context.pal.muted),
            ),
          );
    return Panel(
      radius: Corner.m,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      label: [label, ?sum].join(', '),
      child: wide
          ? Row(
              spacing: Gap.m,
              children: [
                IconWell(icon, size: 38),
                Expanded(child: words),
                if (amount != null) Flexible(child: amount),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: Gap.s,
                  children: [
                    IconWell(icon, size: 38),
                    if (amount != null) Flexible(child: amount),
                  ],
                ),
                words,
              ],
            ),
    );
  }
}

/// How soon somebody should look at it.
class _Priority extends ConsumerWidget {
  const _Priority(this.ticket);

  final ChatThread ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CapsuleTabs<TicketPriority>(
    options: const [
      Choice(TicketPriority.low, 'Low'),
      Choice(TicketPriority.normal, 'Normal'),
      Choice(TicketPriority.high, 'Urgent'),
    ],
    value: ticket.priority,
    onChanged: (priority) => attempt(
      context,
      () => ref.read(apiProvider).updateTicket(ticket.id, priority: priority),
    ).ignore(),
  );
}

/// An order they had before.
class _Earlier extends StatelessWidget {
  const _Earlier(this.order, {super.key, required this.role, required this.now});

  final Order order;
  final Role role;
  final DateTime now;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.receipt_long_rounded,
    title: order.number,
    subtitle: [
      dayLabel(order.createdAt, now),
      // That it arrived goes without saying.
      if (order.status != OrderStatus.delivered)
        order.status.labelFor(order, staff: true).toLowerCase(),
    ].join(', '),
    value: '${order.bill.total}',
    onTap: () => context.push<void>(Paths.orderFor(role, order.id)).ignore(),
  );
}
