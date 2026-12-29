// The pieces of an order that look the same for everyone: a row in a list, what is in the bag, the
// bill, and the people involved.

import 'dart:math' as math;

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
import '../../core/widgets/whole_words.dart';
import 'address_words.dart';
import 'layout.dart' show EvenText, rowWords, tied;

/// One order in a list of the people who work here.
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

  /// Whether the list has orders of many people. One of a single person says what is in them.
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
        ? walkInCustomer
        : order.customer.name;
    final status = showContents ? order.summary : order.status.labelFor(order, staff: showCustomer);
    final byPhone = showCustomer && order.byPhone;
    final aloud = [
      name,
      status,
      packs(order.units),
      order.number,
      if (byPhone) 'by phone',
      '${order.bill.total}',
    ].join(', ');
    final words = WholeWords(
      child: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.text.titleMedium,
      ),
    );
    final total = Text(
      '${order.bill.total}',
      style: numberStyle(16, weight: FontWeight.w700, color: context.pal.ink),
    );
    final facts = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (roomy) ...[PackStack(order.lines, most: 1), const SizedBox(width: 14)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (roomy)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Gap.m,
                  children: [
                    Expanded(child: words),
                    total,
                  ],
                )
              else ...[
                words,
                const SizedBox(height: 2),
                total,
              ],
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
                    TextSpan(
                      text: '${order.number}, ${midSentence(agoLabel(order.createdAt, now))}',
                    ),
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

/// A pack on the soft colour that it has in the shop. It is drawn from the order, so it looks the
/// way it did, even if the product has changed since.
class PackTile extends StatelessWidget {
  const PackTile(this.line, {super.key, this.size = 52, this.badge = true});

  final OrderLine line;
  final double size;

  /// Whether it wears the mark of what needs a prescription. Too small to read on a pack that
  /// peeks out from behind another one.
  final bool badge;

  static BorderRadius cornersOf(double size) =>
      BorderRadius.circular((size * 0.27).clamp(Corner.s, Corner.l));

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: MedicineTile.wellFor(Color(line.colorA), Color(line.colorB), context.pal.brightness),
        borderRadius: cornersOf(size),
      ),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          MedicineArt.line(line, size: size * 0.8, onWell: true),
          if (badge && line.needsRx)
            const Positioned(top: -4, left: -4, child: RxBadge(height: 17)),
        ],
      ),
    ),
  );
}

/// The packs of an order as pictures, each lying a little over the one before it. The last place
/// counts the ones that have none: "+2".
class PackStack extends StatelessWidget {
  const PackStack(this.lines, {super.key, this.size = 56, this.most = 3});

  final List<OrderLine> lines;
  final double size;

  /// The most places there are, the one for the count included. With a single one the count sits
  /// on the corner of the picture instead.
  final int most;

  /// How much of a picture the next one leaves free.
  static const _step = 0.76;

  /// How many places of [size] fit into [width], three at the most.
  static int placesIn(double width, {double size = 56}) =>
      (1 + (width - size) ~/ (size * _step)).clamp(1, 3);

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final shown = most == 1 || lines.length <= most ? math.min(lines.length, most) : most - 1;
    final more = lines.length - shown;
    final places = [
      for (final line in lines.take(shown)) PackTile(line, size: size, badge: false),
      if (more > 0 && most > 1)
        DecoratedBox(
          decoration: BoxDecoration(color: pal.sunken, borderRadius: PackTile.cornersOf(size)),
          child: Center(child: _count(context, more, size * 0.27)),
        ),
    ];
    return ExcludeSemantics(
      child: SizedBox(
        width: size * (1 + _step * (math.max(places.length, 1) - 1)),
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (i, place) in places.indexed)
              Positioned(
                left: i * size * _step,
                width: size,
                height: size,
                child: i == 0 ? place : _Lifted(size: size, child: place),
              ),
            if (more > 0 && most == 1)
              Positioned(
                right: -5,
                bottom: -5,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: pal.sunken,
                    shape: StadiumBorder(side: BorderSide(color: pal.surface, width: 2)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    child: _count(context, more, 11),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A part of the picture, so it stays as it is when words get larger.
  Widget _count(BuildContext context, int more, double size) => Text(
    '+$more',
    textScaler: TextScaler.noScaling,
    style: numberStyle(size, weight: FontWeight.w700, color: context.pal.muted).copyWith(height: 1),
  );
}

/// Sets a picture apart from the one it lies on, with a rim in the colour of the card.
class _Lifted extends StatelessWidget {
  const _Lifted({required this.size, required this.child});

  static const _rim = 2.5;

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: PackTile.cornersOf(size),
      boxShadow: [BoxShadow(color: context.pal.surface, spreadRadius: _rim)],
    ),
    child: child,
  );
}

/// What is in the bag.
class OrderLinesPanel extends StatelessWidget {
  const OrderLinesPanel({super.key, required this.lines, this.onTap});

  final List<OrderLine> lines;
  final void Function(OrderLine line)? onTap;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final line in lines) _LineRow(line, onTap: onTap == null ? null : () => onTap!(line)),
    ],
  );
}

/// One kind of pack in an order. Its name and its amount share the first line, and the words below
/// have the whole width, so the row looks the same at every text size.
class _LineRow extends StatelessWidget {
  const _LineRow(this.line, {this.onTap});

  final OrderLine line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pack = line.qty == 1 ? line.pack : packWords(line.qty, line.pack);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Expanded(child: EvenText(line.name, style: context.text.titleMedium!)),
            Text(
              '${line.total}',
              style: numberStyle(15, weight: FontWeight.w600, color: context.pal.ink),
            ),
          ],
        ),
        if (pack.isNotEmpty) ...[
          const SizedBox(height: 2),
          EvenText(pack, style: context.text.bodySmall!),
        ],
      ],
    );
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: Gap.m),
      child: Row(
        spacing: Gap.m,
        children: [
          if (context.roomy) PackTile(line, size: 48),
          Expanded(child: words),
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return Pressable(onTap: onTap, depth: 0.985, child: row);
  }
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

  /// "Express and packing".
  static String _inOne(List<(String, Money)> parts) => joinWords([
    for (final (i, (label, _)) in parts.indexed) i == 0 ? label : label.toLowerCase(),
  ]);

  /// What it costs to bring it, part by part.
  List<(String, Money)> get _bringing => [
    ('Delivery', bill.deliveryFee),
    if (bill.expressFee.isPositive) ('Express', bill.expressFee),
    if (bill.handlingFee.isPositive) ('Packing', bill.handlingFee),
  ];

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, settled = _settled;
    final wallet = bill.walletUsed.isPositive;
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Column(
        children: [
          _row(context, 'Item total', bill.subtotal),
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
          const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider()),
          _row(context, 'Total', bill.total, strong: !wallet),
          if (wallet) ...[
            _row(context, 'Wallet', -bill.walletUsed, ink: pal.good),
            _row(context, 'To pay', bill.payable, strong: true),
          ],
          if (refunded.isPositive) _row(context, 'Refunded', -refunded, ink: pal.good),
          if (settled != null || bill.saved.isPositive) ...[
            const SizedBox(height: Gap.m),
            _Ends([
              if (settled != null) Tag(settled, tone: Tone.good, icon: Icons.check_circle_rounded),
              if (bill.saved.isPositive)
                Text(
                  'You saved ${bill.saved}',
                  style: context.text.labelMedium!.copyWith(color: pal.good),
                ),
            ]),
          ],
        ],
      ),
    );
  }

  /// Where the money is. Null while there is none yet, or for a page that says so elsewhere.
  String? get _settled => switch (status) {
    PayStatus.paid when method == PayMethod.cash => 'Paid in cash',
    PayStatus.paid when method != null => 'Paid by ${method!.phrase}',
    PayStatus.refunded => 'Refunded',
    _ => null,
  };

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
      padding: const EdgeInsets.symmetric(vertical: 9),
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

  /// Who they are to the reader, such as "Your rider". Empty where that is clear.
  final String what;
  final VoidCallback? onChat;
  final VoidCallback? onTap;
  final int chatBadge;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, roomy = context.roomy;
    final reach = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: roomy ? Gap.xs : Gap.m,
      children: [
        if (onChat != null)
          RoundButton(
            icon: Icons.chat_rounded,
            label: 'Message ${contact.name}',
            color: pal.soft,
            ink: pal.onSoft,
            badge: chatBadge,
            onTap: onChat,
          ),
        if (contact.phone.isNotEmpty)
          RoundButton(
            icon: Icons.call_rounded,
            label: 'Call ${contact.name}',
            color: pal.soft,
            ink: pal.onSoft,
            onTap: () => Launch.call(context, contact.phone),
          ),
      ],
    );
    final facts = [
      if (what.isNotEmpty) what,
      if (contact.detail.isNotEmpty) contact.detail,
    ].join('\n');
    final person = PanelRow(
      leading: roomy
          ? ExcludeSemantics(
              // As large as the signs of the rows around it, so that all words begin in one line.
              child: Avatar(name: contact.name, tint: tintOf(contact.id), size: 42),
            )
          : null,
      title: contact.name,
      subtitle: facts.isEmpty ? null : facts,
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
  const AddressRow({
    super.key,
    required this.address,
    this.directions = false,
    this.brief = false,
    this.onTap,
  });

  final Address address;

  /// Shows a button that opens the phone's maps app.
  final bool directions;

  /// For customers, who know where they live: the first line tells their places apart.
  final bool brief;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: address.icon,
    title: address.label.isEmpty ? 'Delivery address' : address.label,
    subtitle: brief
        ? tied(context, address.line1, context.text.bodySmall!, rowWords(context))
        : address.oneLine,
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
    title: mine ? 'Cancel order' : 'Cancel order ${order.number}',
    body: order.payStatus == PayStatus.paid || order.bill.walletUsed.isPositive
        ? 'Instant refund to ${mine ? 'your' : 'their'} wallet'
        : '',
    hint: 'Reason',
    confirm: 'Cancel order',
    suggestions: mine
        ? const ['Ordered by mistake', 'Need to change items', 'Taking too long', 'Found it nearby']
        : const ['Out of stock', 'Customer asked', 'Address too far', 'Prescription not valid'],
    required: true,
    danger: true,
    maxLength: 200,
  );
  if (reason == null || !context.mounted) return false;
  return attempt(
    context,
    () => ref.read(apiProvider).cancelOrder(order.id, reason),
    // The page of the customer says so itself.
    done: mine ? null : 'Order ${order.number} cancelled',
  );
}
