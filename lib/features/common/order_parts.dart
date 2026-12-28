// The pieces of an order that look the same for everyone: a row in a list, what is in the bag, the
// bill, and the people involved.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/art/medicine_art.dart';
import '../../core/format.dart';
import '../../core/services/launch.dart';
import '../../core/state/reads.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/numbers.dart';
import '../../core/widgets/page.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/sheet.dart';
import '../../core/widgets/toast.dart';
import 'layout.dart';

/// One order in a list.
class OrderTile extends StatelessWidget {
  const OrderTile({
    super.key,
    required this.order,
    required this.now,
    this.onTap,
    this.showCustomer = false,
    this.showContents = false,
    this.footer,
  });

  final Order order;
  final DateTime now;
  final VoidCallback? onTap;

  /// Staff know orders by who they are for; customers by what is in them.
  final bool showCustomer;

  /// Says what is in it instead of how far it is, for a list in which all are equally far.
  final bool showContents;

  /// The next thing to do with this order, such as an "Accept" button.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final roomy = context.roomy;
    final name = !showCustomer
        ? order.summary
        : order.customer.name.isEmpty
        ? 'Walk-in customer'
        : order.customer.name;
    final what = '${packs(order.units)}, ${order.number}';
    final status = showContents ? order.summary : order.status.labelFor(order, staff: showCustomer);
    final byPhone = showCustomer && order.byPhone;
    final aloud = '$name, $status, $what${byPhone ? ', by phone' : ''}, ${order.bill.total}';
    final total = Text(
      '${order.bill.total}',
      style: numberStyle(16, weight: FontWeight.w700, color: context.pal.ink),
    );
    final facts = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (roomy) ...[_Contents(order.lines), const SizedBox(width: 14)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final words = Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium,
                  );
                  final scaler = MediaQuery.textScalerOf(context);
                  // Below the name where a word of it would be torn beside the amount.
                  final beside =
                      roomy &&
                      longestWord(name, words.style!, scaler) + 10 <
                          box.maxWidth - lineWidth(total.data!, total.style!, scaler);
                  return beside
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [
                            Expanded(child: words),
                            total,
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [words, const SizedBox(height: 2), total],
                        );
                },
              ),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(
                  children: [
                    if (byPhone)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Icon(
                            Icons.phone_in_talk_outlined,
                            size: 15,
                            color: context.pal.primaryText,
                          ),
                        ),
                      ),
                    TextSpan(text: '$what, ${midSentence(agoLabel(order.createdAt, now))}'),
                  ],
                ),
                style: context.text.bodySmall,
              ),
              SizedBox(height: showContents ? 6 : 10),
              if (showContents)
                Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyMedium,
                )
              else
                StatusTag(order, staff: showCustomer),
            ],
          ),
        ),
      ],
    );
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      label: aloud,
      nested: footer != null,
      child: footer == null
          ? facts
          : Column(
              children: [
                ExcludeSemantics(excluding: onTap != null, child: facts),
                const SizedBox(height: 14),
                footer!,
              ],
            ),
    );
  }
}

/// Up to two packs peeking out from behind each other.
class _Contents extends StatelessWidget {
  const _Contents(this.lines);

  final List<OrderLine> lines;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 56,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: context.pal.sunken, shape: const CircleBorder()),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (lines.length > 1)
            Transform.translate(
              offset: const Offset(9, -5),
              child: MedicineArt.line(lines[1], size: 32, onWell: true),
            ),
          if (lines.isNotEmpty)
            Transform.translate(
              offset: lines.length > 1 ? const Offset(-6, 4) : Offset.zero,
              child: MedicineArt.line(lines.first, size: lines.length > 1 ? 38 : 44, onWell: true),
            ),
        ],
      ),
    ),
  );
}

/// What is in the bag.
class OrderLinesPanel extends StatelessWidget {
  const OrderLinesPanel({super.key, required this.lines, this.trailing, this.onTap});

  final List<OrderLine> lines;

  /// Replaces the price, for example with a tick box while packing.
  final Widget Function(OrderLine line)? trailing;
  final void Function(OrderLine line)? onTap;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final line in lines)
        PanelRow(
          leading: MedicineArt.line(line, size: 48),
          title: line.name,
          subtitle: '${packWords(line.qty, line.pack)}${line.needsRx ? '\nPrescription item' : ''}',
          value: trailing == null ? '${line.total}' : null,
          trailing: trailing?.call(line),
          onTap: onTap == null ? null : () => onTap!(line),
        ),
    ],
  );
}

/// The bill, line by line. Leaves out everything that is zero.
class BillPanel extends StatelessWidget {
  const BillPanel({
    super.key,
    required this.bill,
    this.method,
    this.status,
    this.refunded = Money.zero,
    this.atCounter = false,
    this.live = false,
    this.brief = false,
  });

  final Bill bill;
  final PayMethod? method;
  final PayStatus? status;
  final Money refunded;

  /// Whether it was sold over the counter, where nothing is delivered.
  final bool atCounter;

  /// Amounts roll when they change, for the basket and checkout.
  final bool live;

  /// For customers: bringing it is one amount, and a tap says what it is made of.
  final bool brief;

  /// "Right away and packing".
  static String _inOne(List<(String, Money)> parts) => joinWords([
    for (final (i, (label, _)) in parts.indexed) i == 0 ? label : label.toLowerCase(),
  ]);

  /// What it costs to bring it, part by part.
  List<(String, Money)> get _bringing => [
    ('Delivery', bill.deliveryFee),
    if (bill.expressFee.isPositive) (brief ? 'Right away' : 'Express', bill.expressFee),
    if (bill.handlingFee.isPositive) ('Packing', bill.handlingFee),
  ];

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final wallet = bill.walletUsed.isPositive;
    return Panel(
      child: Column(
        children: [
          _row(context, 'Items', bill.subtotal),
          if (bill.couponOff.isPositive)
            _row(context, 'Coupon ${bill.couponCode ?? ''}'.trim(), -bill.couponOff, ink: pal.good),
          if (bill.pointsOff.isPositive)
            _row(context, count(bill.pointsUsed, 'point'), -bill.pointsOff, ink: pal.good),
          if (brief && !atCounter && bill.deliveryFee.isPositive)
            _Bringing(
              _bringing,
              line: (total, arrow) => _row(context, 'Delivery', total, beside: arrow),
            )
          else if (brief && !atCounter) ...[
            _row(context, 'Delivery', Money.zero, free: true),
            // Whoever was promised free delivery does not find an amount under that name.
            if (_bringing.skip(1).toList() case final others when others.isNotEmpty)
              _row(context, _inOne(others), Money.sum(others.map((p) => p.$2))),
          ] else
            for (final (label, amount) in _bringing.skip(atCounter ? 1 : 0))
              _row(context, label, amount, free: label == 'Delivery'),
          if (bill.tip.isPositive) _row(context, 'Rider tip', bill.tip),
          if (!bill.roundOff.isZero) _row(context, 'Round off', bill.roundOff, signed: true),
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider()),
          _row(context, 'Total', bill.total, strong: !wallet),
          if (wallet) ...[
            _row(context, 'From your wallet', -bill.walletUsed, ink: pal.good),
            _row(context, 'Left to pay', bill.payable, strong: true),
          ],
          if (refunded.isPositive) _row(context, 'Refunded', -refunded, ink: pal.good),
          if (method != null || bill.saved.isPositive) ...[
            const SizedBox(height: 10),
            _Ends([
              if (method != null && status != null)
                Tag(
                  status == PayStatus.paid ? 'Paid by ${method!.phrase}' : _due(method!, status!),
                  tone: status == PayStatus.due ? Tone.warn : Tone.good,
                ),
              if (bill.saved.isPositive)
                Text(
                  'Saved ${bill.saved}',
                  style: context.text.labelMedium!.copyWith(color: pal.good),
                ),
            ]),
          ],
        ],
      ),
    );
  }

  static String _due(PayMethod method, PayStatus status) =>
      status == PayStatus.refunded ? 'Refunded' : 'Pay by ${method.phrase} at the door';

  Widget _row(
    BuildContext context,
    String label,
    Money amount, {
    bool strong = false,
    bool free = false,
    bool signed = false,
    Color? ink,
    Widget? beside,
  }) {
    final color = ink ?? (strong ? context.pal.ink : null);
    final words = strong
        ? context.text.titleMedium!
        : context.text.bodyMedium!.copyWith(color: ink ?? context.pal.muted);
    final figures = numberStyle(
      strong ? 20 : 15,
      weight: strong ? FontWeight.w700 : FontWeight.w500,
      color: free && amount.isZero ? context.pal.good : color ?? context.pal.ink,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _Ends([
        if (beside == null)
          Text(label, style: words)
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label, style: words)),
              beside,
            ],
          ),
        if (free && amount.isZero)
          Text('Free', style: figures)
        else if (live && !signed)
          RollingMoney(value: amount, style: figures)
        else
          Text(amount.format(plus: signed), style: figures),
      ]),
    );
  }
}

/// What it costs to bring an order in one line. When that is more than one thing, a tap says
/// which.
class _Bringing extends StatefulWidget {
  const _Bringing(this.parts, {required this.line});

  final List<(String, Money)> parts;

  /// The line itself, with an arrow beside the word when there is more to it.
  final Widget Function(Money total, Widget? arrow) line;

  @override
  State<_Bringing> createState() => _BringingState();
}

class _BringingState extends State<_Bringing> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final total = Money.sum(widget.parts.map((p) => p.$2));
    if (widget.parts.length == 1) return widget.line(total, null);
    final words = [
      for (final (i, (label, amount)) in widget.parts.indexed)
        '${i == 0 ? label : label.toLowerCase()} $amount',
    ].join(', ');
    return Semantics(
      expanded: _open,
      child: Pressable(
        onTap: () => setState(() => _open = !_open),
        depth: 0.99,
        label: _open ? 'Delivery, $total. $words' : 'Delivery, $total',
        shape: const RoundedRectangleBorder(borderRadius: Corner.small),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              widget.line(total, FoldArrow(open: _open, size: 20)),
              Unfold(
                child: _open
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(words, style: context.text.bodySmall),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two things at the two ends of a line. When they do not fit beside each other, the second
/// goes below the first.
class _Ends extends StatelessWidget {
  const _Ends(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: children,
    ),
  );
}

/// What a way to pay is called inside a sentence, and its sign.
extension PayMethodWords on PayMethod {
  /// For the middle of a sentence: "Paid by cash".
  String get phrase => this == PayMethod.upi ? label : label.toLowerCase();

  IconData get icon => switch (this) {
    PayMethod.cash => Icons.payments_rounded,
    PayMethod.upi => Icons.qr_code_rounded,
    PayMethod.card => Icons.credit_card_rounded,
    PayMethod.wallet => Icons.account_balance_wallet_rounded,
  };
}

/// Someone involved in an order, with ways to reach them.
class ContactRow extends StatelessWidget {
  const ContactRow({
    super.key,
    required this.contact,
    required this.what,
    this.onChat,
    this.onTap,
    this.chatBadge = 0,
  });

  final Contact contact;

  /// Who they are to the reader, such as "Your rider".
  final String what;
  final VoidCallback? onChat;
  final VoidCallback? onTap;
  final int chatBadge;

  @override
  Widget build(BuildContext context) {
    final roomy = context.roomy;
    final reach = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: roomy ? 4 : 12,
      children: [
        if (onChat != null)
          RoundButton(
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Message ${contact.name}',
            badge: chatBadge,
            onTap: onChat,
          ),
        if (contact.phone.isNotEmpty)
          RoundButton(
            icon: Icons.call_outlined,
            label: 'Call ${contact.name}',
            onTap: () => Launch.call(context, contact.phone),
          ),
      ],
    );
    final person = PanelRow(
      leading: roomy
          ? ExcludeSemantics(
              child: Avatar(name: contact.name, tint: tintOf(contact.id)),
            )
          : null,
      title: contact.name,
      subtitle: contact.detail.isEmpty ? what : '$what\n${contact.detail}',
      onTap: onTap,
      trailing: roomy ? reach : null,
    );
    if (roomy || reach.children.isEmpty) return person;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        person,
        Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 12), child: reach),
      ],
    );
  }
}

/// An address with a way to get there.
class AddressRow extends StatelessWidget {
  const AddressRow({super.key, required this.address, this.directions = false, this.onTap});

  final Address address;

  /// Shows a button that opens the phone's maps app.
  final bool directions;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: switch (address.label.toLowerCase()) {
      'home' => Icons.home_rounded,
      'work' || 'office' => Icons.work_rounded,
      _ => Icons.place_rounded,
    },
    title: address.label.isEmpty ? 'Delivery address' : address.label,
    subtitle: address.oneLine,
    onTap: onTap,
    trailing: directions
        ? RoundButton(
            icon: Icons.near_me_outlined,
            label: 'Directions',
            onTap: () => Launch.directions(context, address.at),
          )
        : null,
  );
}

/// Opens the conversation about an order, starting it if nobody has written yet.
Future<void> openOrderChat(BuildContext context, WidgetRef ref, String orderId) =>
    attempt(context, () async {
      final thread = await ref.read(apiProvider).orderChat(orderId);
      if (context.mounted) await context.push<void>(Paths.chat(thread.id));
    });

/// Asks why, then cancels. Returns whether it was cancelled.
Future<bool> askToCancel(BuildContext context, WidgetRef ref, Order order) async {
  final mine = ref.read(roleProvider) == Role.customer;
  final reason = await askText(
    context,
    title: 'Cancel order ${order.number}',
    body: order.payStatus == PayStatus.paid || order.bill.walletUsed.isPositive
        ? 'What has been paid goes back to the wallet straight away.'
        : 'Nothing has been charged.',
    hint: 'Reason',
    confirm: 'Cancel order',
    suggestions: mine
        ? const ['Ordered by mistake', 'Need to change items', 'Taking too long', 'Found it nearby']
        : const ['Out of stock', 'Customer asked', 'Address too far', 'Prescription not valid'],
    required: true,
    maxLength: 200,
  );
  if (reason == null || !context.mounted) return false;
  return attempt(
    context,
    () => ref.read(apiProvider).cancelOrder(order.id, reason),
    done: 'Order ${order.number} is cancelled.',
  );
}
