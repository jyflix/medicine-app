import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../counter/orders.dart' show customerOf, undoWithin;
import '../counter/widgets/order_facts.dart' show CustomerNote, RiderLine;
import '../counter/widgets/order_sheets.dart';
import 'widgets/activity.dart';
import 'widgets/older_orders.dart';
import 'widgets/order_panels.dart';
import 'widgets/pulse.dart';
import 'widgets/refund_sheet.dart';
import 'widgets/section.dart';
import 'widgets/words.dart';

/// Everything about one order: who is involved and how to reach them, what happened and who
/// did it, the money, and everything an admin can do about it.
class AdminOrderScreen extends ConsumerStatefulWidget {
  const AdminOrderScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<AdminOrderScreen> createState() => _AdminOrderScreenState();
}

class _AdminOrderScreenState extends ConsumerState<AdminOrderScreen> with EveryMinute {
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
            onAction: () => context.go(Paths.adminOrders),
          ),
        ],
      );
    }
    final onRoad = order.status == OrderStatus.pickedUp || order.status == OrderStatus.arrived;
    final log = activityOn(order, ref.rows(Col.audit));
    return AppPage(
      title: order.number,
      subtitle:
          '${order.isCounter ? 'Sold' : 'Placed'} ${inside(dayTimeLabel(order.createdAt, now))}',
      actions: [
        if (!order.isCounter)
          RoundButton(
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Messages about this order',
            onTap: () => openOrderChat(context, ref, order.id),
          ),
      ],
      hero: Unfold(child: onRoad && order.address != null ? _Road(order) : null),
      bottom: _next(order),
      children: [
        if (order.status.isOpen) ProgressPanel(order, now: now) else EndPanel(order, now: now),
        _People(order),
        if (order.customerNote.isNotEmpty) CustomerNote(order),
        Section(
          count(order.units, 'item'),
          child: OrderLinesPanel(
            lines: order.lines,
            onTap: (line) => context.push<void>(Paths.shopProduct(line.productId)).ignore(),
          ),
        ),
        BillPanel(
          bill: order.bill,
          method: order.payMethod,
          status: order.payStatus,
          refunded: order.refunded,
        ),
        Section(
          'What happened',
          child: Column(
            spacing: Gap.m,
            children: [
              Panel(
                child: OrderTimeline(
                  order: _named(order),
                  me: ref.watch(sessionProvider)?.userId,
                  now: now,
                ),
              ),
              if (log.isNotEmpty) ActivityPanel(entries: log, now: now),
            ],
          ),
        ),
        _More(order, now: now),
      ],
    );
  }

  /// The timeline speaks of "The pharmacy". Here it matters who that was.
  Order _named(Order order) => order.copyWith(
    events: [
      for (final e in order.events)
        if (ref.row(Col.users, e.byUserId) case final person?
            when person.role != Role.customer && person.role != Role.rider)
          e.copyWith(note: e.note.isEmpty ? person.name : '${person.name}. ${e.note}')
        else
          e,
    ],
  );

  /// What there is to do about this order right now.
  Widget? _next(Order order) {
    final rider = order.rider;
    return switch (order.status) {
      OrderStatus.accepted || OrderStatus.packed when rider == null => CapsuleButton(
        label: 'Choose a rider',
        icon: Icons.two_wheeler_rounded,
        onPressed: () => giveToRider(context, order),
      ),
      OrderStatus.placed || OrderStatus.accepted || OrderStatus.packed => CapsuleButton(
        label: 'Open at the counter',
        icon: Icons.storefront_rounded,
        onPressed: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
      ),
      OrderStatus.pickedUp || OrderStatus.arrived when rider != null => CapsuleButton(
        label: 'Call ${rider.name.split(' ').first}',
        icon: Icons.call_rounded,
        onPressed: () async => Launch.call(context, _phoneOf(rider)),
      ),
      OrderStatus.delivered when refundLeft(order).isPositive => CapsuleButton(
        label: 'Refund',
        icon: Icons.undo_rounded,
        tone: ButtonTone.soft,
        onPressed: () => showRefund(context, order),
      ),
      _ => null,
    };
  }

  String _phoneOf(Contact contact) => contact.phone.isNotEmpty
      ? contact.phone
      : ref.read(backendProvider).db.find(Col.users, contact.id)?.phone ?? '';
}

/// Where the rider is.
class _Road extends ConsumerWidget {
  const _Road(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    height: 250,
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
    final inShop = order.status == OrderStatus.accepted || order.status == OrderStatus.packed;
    return PanelGroup(
      children: [
        if (order.isCounter && ref.row(Col.users, customer.id) == null)
          PanelRow(
            icon: Icons.person_rounded,
            title: customer.name.isEmpty ? 'Walk-in customer' : customer.name,
            subtitle: customer.phone.isEmpty ? 'Bought at the counter' : phoneLabel(customer.phone),
            trailing: customer.phone.isEmpty ? null : _call(context, customer),
          )
        else
          _person(context, ref, customer, 'Customer'),
        if (rider != null)
          _person(context, ref, rider, _riderSince(order))
        else if (inShop)
          RiderLine(order),
        if (order.address case final address?) AddressRow(address: address),
      ],
    );
  }

  Widget _person(BuildContext context, WidgetRef ref, Contact contact, String what) {
    // The order keeps no phone numbers once it is over, but the account has them.
    final account = ref.row(Col.users, contact.id);
    return ContactRow(
      contact: contact.phone.isEmpty && account != null
          ? contact.copyWith(phone: account.phone)
          : contact,
      what: what,
      onTap: account == null
          ? null
          : () => context.push<void>(Paths.adminPerson(contact.id)).ignore(),
    );
  }

  static Widget _call(BuildContext context, Contact contact) => RoundButton(
    icon: Icons.call_outlined,
    label: 'Call ${contact.name}',
    onTap: () => Launch.call(context, contact.phone),
  );

  static String _riderSince(Order order) => switch (order.status) {
    OrderStatus.accepted || OrderStatus.packed => 'Collects it from the counter',
    OrderStatus.pickedUp => switch (order.timeOf(OrderStatus.pickedUp)) {
      final left? => 'Left the shop at ${clockLabel(left)}',
      null => 'On the way',
    },
    OrderStatus.arrived => 'At the door',
    _ => 'Rider',
  };
}

/// Everything else that can be done about an order. What cannot be undone comes last.
class _More extends ConsumerWidget {
  const _More(this.order, {required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = order.status, shop = ref.watch(shopProvider);
    final inShop = status.index <= OrderStatus.packed.index;
    final undoUntil = order.createdAt.add(undoWithin);
    final rows = [
      if (inShop && status != OrderStatus.placed && order.rider == null)
        PanelRow(
          icon: Icons.storefront_rounded,
          title: 'Open at the counter',
          subtitle: 'To pack it or hand it over',
          onTap: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
        ),
      if (inShop && status != OrderStatus.placed && order.rider != null)
        PanelRow(
          icon: Icons.two_wheeler_rounded,
          title: 'Choose another rider',
          onTap: () => giveToRider(context, order),
        ),
      if (status.isOpen)
        PanelRow(
          icon: Icons.sticky_note_2_outlined,
          title: 'Note to ${customerOf(order)}',
          subtitle: order.shopNote.isEmpty ? 'Shows on their order page' : order.shopNote,
          onTap: () => writeShopNote(context, ref, order),
        ),
      if (status != OrderStatus.placed && !status.isFailed) ...[
        PanelRow(
          icon: Icons.ios_share_rounded,
          title: 'Share invoice',
          onTap: () => attempt(context, () => InvoiceActions.share(context, order, shop)),
        ),
        PanelRow(
          icon: Icons.print_outlined,
          title: 'Print invoice',
          onTap: () => attempt(context, () => InvoiceActions.print(context, order, shop)),
        ),
      ],
      if (order.isCounter && !status.isFailed && now.isBefore(undoUntil))
        PanelRow(
          icon: Icons.undo_rounded,
          tone: Tone.bad,
          title: 'Undo this sale',
          subtitle: 'Until ${inside(dayTimeLabel(undoUntil, now))}',
          onTap: () => askToUndoSale(context, ref, order),
        ),
      if (inShop)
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
    ];
    return rows.isEmpty ? const SizedBox() : PanelGroup(children: rows);
  }
}
