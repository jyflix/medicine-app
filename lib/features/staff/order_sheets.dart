import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'decisions.dart';
import 'large_text.dart';
import 'offer_sheet.dart';
import 'order_steps.dart';
import 'row_face.dart';

export 'order_steps.dart' show customerOf;

// ── An item that is not on the shelf ────────────────────────────────────────

/// What a button or a sheet is called that takes an item off an order.
const removeItem = 'Remove item';

/// Takes an item off the order after showing what that does to the bill. [productId] is
/// the one that was held, if any. The [title] is for when it is there, but has to come off.
Future<void> takeOffOrder(
  BuildContext context,
  Order order, {
  String? productId,
  String title = 'Item not available',
}) => showAppSheet<void>(
  context,
  title: title,
  builder: (context) => _TakeOff(orderId: order.id, start: productId),
);

class _TakeOff extends ConsumerStatefulWidget {
  const _TakeOff({required this.orderId, required this.start});

  final String orderId;
  final String? start;

  @override
  ConsumerState<_TakeOff> createState() => _TakeOffState();
}

class _TakeOffState extends ConsumerState<_TakeOff> {
  late String? _chosen = widget.start;

  Future<void> _take(Order order, OrderLine line) async {
    await ref.read(decisionsProvider.notifier).send();
    await ref.read(apiProvider).dropLine(order.id, line.productId);
    if (!mounted) return;
    popIfOnTop(context);
    Toast.show(context, '${line.name} removed', tone: Tone.good);
  }

  /// From here on it is for the customer to say what happens with the item.
  void _asked(BuildContext context) {
    if (context.mounted) popIfOnTop(context);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(orderNowProvider(widget.orderId));
    if (order == null) return const MovedOn('This order was removed.');
    // Recalled packs come out of a bag that is closed already.
    final open =
        order.status == OrderStatus.placed ||
        order.status == OrderStatus.accepted ||
        order.status == OrderStatus.packed && order.hasRecalled;
    if (!open) return const MovedOn('This order is already packed.');
    if (order.lines.length < 2) {
      return _OnlyItem(
        order,
        onCancel: () => askToCancel(context, ref, order),
        onAsked: () => _asked(context),
      );
    }
    final line = order.lines.where((l) => l.productId == _chosen).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelGroup(
          children: [
            for (final l in order.lines)
              Semantics(
                inMutuallyExclusiveGroup: true,
                selected: l == line,
                child: PanelRow(
                  leading: isLargeText(context) ? null : MedicineArt.line(l, size: 48),
                  title: l.name,
                  subtitle: '${packs(l.qty)}, ${l.total}',
                  trailing: _Choice(on: l == line),
                  onTap: () => setState(() => _chosen = l.productId),
                ),
              ),
          ],
        ),
        Unfold(
          child: line == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: NewBill(
                    order: order,
                    after: billWithout(order, line.productId, shop: ref.watch(shopProvider)),
                  ),
                ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: removeItem,
          celebrate: false,
          onPressed: line == null ? null : () => _take(order, line),
        ),
        Unfold(
          child: line == null
              ? null
              : OfferAnother(order: order, line: line, onAsked: () => _asked(context)),
        ),
      ],
    );
  }
}

/// The bill as it will be, and where the difference goes.
class NewBill extends StatelessWidget {
  const NewBill({super.key, required this.order, required this.after, this.title = 'New total'});

  final Order order;
  final Rebilled after;
  final String title;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final due = order.payStatus == PayStatus.due;
    final words = [
      if (after.back.isPositive) '${after.back} back to wallet',
      if (after.points > 0) '${count(after.points, 'point')} returned',
      if (due && after.bill.payable != after.bill.total)
        after.bill.payable.isZero
            ? 'Nothing left to pay'
            : '${after.bill.payable} to pay on delivery',
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.text.labelMedium!.copyWith(color: pal.muted)),
          const SizedBox(height: 2),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RollingMoney(
                value: after.bill.total,
                style: numberStyle(28, color: pal.ink),
              ),
              Text(
                'was ${order.bill.total}',
                style: context.text.bodySmall!.copyWith(decoration: TextDecoration.lineThrough),
              ),
            ],
          ),
          Unfold(
            alignment: Alignment.topLeft,
            child: words.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: Wrap(
                      spacing: Gap.s,
                      runSpacing: Gap.s,
                      children: [for (final each in words) Tag(each, tone: Tone.good)],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// What to do about an order with a single item: without it there is nothing to send.
class _OnlyItem extends ConsumerWidget {
  const _OnlyItem(this.order, {required this.onCancel, required this.onAsked});

  final Order order;
  final Future<bool> Function() onCancel;
  final VoidCallback onAsked;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('${order.lines.first.name} is the only item in this order.'),
      const SizedBox(height: Gap.l),
      OfferAnother(
        order: order,
        line: order.lines.first,
        tone: ButtonTone.primary,
        onAsked: onAsked,
      ),
      const SizedBox(height: Gap.s),
      CapsuleButton(
        label: 'Cancel order',
        tone: ButtonTone.danger,
        celebrate: false,
        onPressed: () async {
          if (await onCancel() && context.mounted) popIfOnTop(context);
        },
      ),
    ],
  );
}

/// What a sheet says when its order has moved on in the meantime.
class MovedOn extends StatelessWidget {
  const MovedOn(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(words),
      const SizedBox(height: Gap.xl),
      CapsuleButton(label: 'Close', tone: ButtonTone.soft, onPressed: () => Navigator.pop(context)),
    ],
  );
}

/// A round mark that fills when its row is chosen.
class _Choice extends StatelessWidget {
  const _Choice({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => Swap(
    duration: Motion.quick,
    child: Icon(
      on ? Icons.check_circle_rounded : Icons.circle_outlined,
      key: ValueKey(on),
      size: 28,
      color: on ? context.pal.primary : context.pal.muted,
    ),
  );
}

// ── Riders ──────────────────────────────────────────────────────────────────

/// Lets the shopkeeper hand an order to a rider, or leave it for the first who takes it.
Future<void> giveToRider(BuildContext context, Order order) => showAppSheet<void>(
  context,
  title: order.rider == null ? 'Assign rider' : 'Change rider',
  builder: (context) => _Riders(orderId: order.id),
);

/// What a rider is doing, seen from the shop: "Available, 400 m away".
String riderWords(RiderBook book, ShopSettings shop) {
  final jobs = book.carrying.length;
  return [
    if (!book.onDuty) 'Offline',
    if (jobs > 0) count(jobs, 'order') else if (book.onDuty) 'Available',
    if (book.rider.rider?.at case final at? when book.onDuty)
      '${distanceLabel(shop.at.kmTo(at))} away',
  ].join(', ');
}

class _Riders extends ConsumerWidget {
  const _Riders({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderNowProvider(orderId));
    if (order == null) return const MovedOn('This order was removed.');
    if (order.status != OrderStatus.accepted && order.status != OrderStatus.packed) {
      return const MovedOn('This order has already left the shop.');
    }
    final shop = ref.watch(shopProvider);
    final books = ref.watch(riderBooksProvider).map((b) => b.live(ref));
    final riders = ridersFor(order, books, shop.at);
    final onDuty = riders.where((b) => b.onDuty).toList();
    if (riders.isEmpty) {
      return const EmptyState(
        art: Spot(SpotKind.team, size: 140),
        title: 'No riders yet',
        body: 'An admin has to approve them first',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (order.rider == null) ...[
          Text(_offered(order, onDuty.length), style: context.text.bodySmall),
          const SizedBox(height: Gap.m),
        ],
        PanelGroup(
          children: [
            for (final book in riders)
              _RiderRow(
                book: book,
                words: riderWords(book, shop),
                has: book.rider.id == order.rider?.id,
                passed: order.declinedBy.contains(book.rider.id),
                onTap: () => _give(context, ref, order, book.rider),
              ),
          ],
        ),
      ],
    );
  }

  /// What happens without a choice.
  static String _offered(Order order, int onDuty) => !order.isOpenJob
      ? 'Riders are asked once it is packed'
      : onDuty == 0
      ? 'No rider is online right now'
      : 'Sent to ${count(onDuty, 'rider')}, or choose one';

  Future<void> _give(BuildContext context, WidgetRef ref, Order order, AppUser rider) async {
    final done = await attempt(context, () async {
      await ref.read(decisionsProvider.notifier).send();
      await ref.read(apiProvider).assignRider(order.id, rider.id);
    }, done: 'Assigned to ${rider.firstName}');
    if (done && context.mounted) popIfOnTop(context);
  }
}

class _RiderRow extends StatelessWidget {
  const _RiderRow({
    required this.book,
    required this.words,
    required this.has,
    required this.passed,
    required this.onTap,
  });

  final RiderBook book;
  final String words;

  /// This one has the order already.
  final bool has;

  /// They were offered this order and said no.
  final bool passed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rider = book.rider;
    final full = book.carrying.length >= maxJobs && !has;
    return PanelRow(
      leading: rowFace(context, name: rider.name, tint: rider.tint, online: book.onDuty),
      title: rider.name,
      subtitle: [words, if (full) 'full' else if (passed && !has) 'declined'].join(', '),
      enabled: !full && !has,
      trailing: has ? Icon(Icons.check_circle_rounded, color: context.pal.primary) : null,
      onTap: onTap,
    );
  }
}

// ── Money and words ─────────────────────────────────────────────────────────

/// Asks how the customer paid and marks the order as paid.
Future<void> askHowPaid(BuildContext context, WidgetRef ref, Order order) async {
  final method = await _howPaid(context, order);
  if (method == null || !context.mounted) return;
  await attempt(
    context,
    () => ref.read(apiProvider).markPaid(order.id, method),
    done: 'Marked as paid',
  );
}

Future<PayMethod?> _howPaid(BuildContext context, Order order, {String body = ''}) =>
    showAppSheet<PayMethod>(
      context,
      title: '${order.bill.payable} paid by',
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (body.isNotEmpty) ...[Text(body), const SizedBox(height: Gap.l)],
          PanelGroup(
            children: [
              for (final method in const [PayMethod.cash, PayMethod.upi, PayMethod.card])
                PanelRow(
                  icon: method.icon,
                  title: method.label,
                  onTap: () => Navigator.pop(context, method),
                ),
            ],
          ),
        ],
      ),
    );

/// Ends the delivery of a bag that the customer took just when something in it was recalled. The
/// rider cannot, because their page only tells them to bring it back.
Future<void> askWhetherHandedOver(BuildContext context, WidgetRef ref, Order order) async {
  final who = customerOf(order);
  final what = shortList([
    for (final l in order.lines)
      if (l.hasRecalled) l.name,
  ]);
  final next = 'Call $who and ask for the recalled $what back.';
  PayMethod? paidBy;
  if (order.payStatus == PayStatus.due && order.bill.payable.isPositive) {
    paidBy = await _howPaid(context, order, body: next);
    if (paidBy == null) return;
  } else if (!await askFirst(
    context,
    title: 'Already delivered',
    body: next,
    confirm: 'Mark as delivered',
  )) {
    return;
  }
  if (!context.mounted) return;
  await attempt(
    context,
    () => ref.read(apiProvider).deliver(order.id, '', paidBy: paidBy),
    done: 'Marked as delivered',
  );
}

/// Writes to the customer. The note stays on their order page.
Future<void> writeShopNote(BuildContext context, WidgetRef ref, Order order) async {
  final note = await askText(
    context,
    title: 'Note for ${customerOf(order)}',
    hint: 'Message',
    confirm: order.shopNote.isEmpty ? 'Send' : 'Save',
    initial: order.shopNote,
    required: false,
    maxLength: 300,
  );
  if (note == null || note == order.shopNote || !context.mounted) return;
  await attempt(
    context,
    () => ref.read(apiProvider).setShopNote(order.id, note),
    done: note.isEmpty ? 'Note removed' : 'Note sent',
  );
}

/// Takes back a sale over the counter. The money has to be handed back by a person.
Future<void> askToUndoSale(BuildContext context, WidgetRef ref, Order order) async {
  final reason = await askText(
    context,
    title: 'Undo sale',
    body: 'Return ${order.bill.total} to the customer.',
    hint: 'Reason',
    confirm: 'Undo sale',
    suggestions: const ['Wrong item', 'Wrong quantity', 'Customer changed their mind'],
    danger: true,
  );
  if (reason == null || !context.mounted) return;
  await attempt(
    context,
    () => ref.read(apiProvider).cancelOrder(order.id, reason),
    done: 'Sale undone. Return ${order.bill.total}.',
  );
}

/// Closes a delivery whose rider cannot be reached.
Future<void> askToCloseDelivery(
  BuildContext context,
  WidgetRef ref,
  Order order, {
  bool isRecalled = false,
}) async {
  final rider = firstNameOf(order.rider?.name ?? '', unknown: 'The rider');
  final paid = order.payStatus == PayStatus.paid ? order.bill.total : order.bill.walletUsed;
  final reason = await askText(
    context,
    title: 'Close delivery',
    body: [
      if (paid.isPositive) '${customerOf(order)} gets $paid back in the wallet.',
      '$rider brings the bag back and is still paid.',
    ].join(' '),
    hint: 'Reason',
    confirm: 'Close delivery',
    suggestions: [
      if (isRecalled) 'A pack in it was recalled',
      'Rider cannot be reached',
      'Customer not at home',
      'Scooter broke down',
    ],
    danger: true,
  );
  if (reason == null || !context.mounted) return;
  await attempt(
    context,
    () => ref.read(apiProvider).failDelivery(order.id, reason),
    done: 'Delivery closed',
  );
}
