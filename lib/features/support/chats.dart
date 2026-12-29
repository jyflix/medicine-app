import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../common/help_bag.dart' show isAboutBag;
import '../staff/desk.dart' show TicketFacts;
import '../staff/order_steps.dart' show firstNameOf;

export '../staff/order_steps.dart' show firstNameOf;

// What a conversation is made of from top to bottom, who is on the other side of it and
// which words are usually needed. Nothing in here draws anything.

// ── Lines ───────────────────────────────────────────────────────────────────

/// One thing in a conversation.
sealed class ChatLine {
  const ChatLine(this.key);

  /// Stays the same for as long as the line is there.
  final String key;
}

/// The day from here on.
final class DayLine extends ChatLine {
  DayLine(this.day) : super('day ${day.year}-${day.month}-${day.day}');

  final DateTime day;
}

/// Everything below was new when the conversation was opened.
final class NewLine extends ChatLine {
  const NewLine(this.howMany) : super('new');

  final int howMany;
}

/// A message and its place among those that one person wrote within one minute.
final class SaidLine extends ChatLine {
  const SaidLine(
    super.key, {
    required this.message,
    required this.mine,
    required this.first,
    required this.last,
    required this.named,
  });

  final ChatMessage message;
  final bool mine;

  /// The first and the last of its group. The last one tells the time.
  final bool first, last;

  /// Says who wrote it.
  final bool named;
}

/// Money that went back while people were writing. Only the team sees it.
final class RefundLine extends ChatLine {
  RefundLine(this.refund) : super('refund ${refund.at.microsecondsSinceEpoch}');

  final Refund refund;
}

/// A message with the key it has on the screen.
typedef Say = ({String key, ChatMessage message});

/// The lines of a conversation, oldest first: those that were there when it was opened and
/// those that came in below.
typedef ChatLines = ({List<ChatLine> older, List<ChatLine> newer});

/// Turns the messages into the lines of a conversation, with one more for every day, for the
/// first new message and for every refund.
///
/// [newFrom] is the message that was the first new one, if there was any. The first [fixed]
/// messages were there from the start: what is added below never changes how they look, so
/// nobody's reading place moves. The [refunds] stand where they happened. The title of the page
/// names [aboutWhom], so their messages carry no name while only the two of them write.
ChatLines chatLines(
  List<Say> says, {
  required String me,
  String? newFrom,
  int howManyNew = 0,
  int fixed = 0,
  String? aboutWhom,
  List<Refund> refunds = const [],
}) {
  Set<String> peopleIn(Iterable<Say> some) => {me, for (final s in some) s.message.senderId};
  final before = peopleIn(says.take(fixed)), people = peopleIn(says);
  bool together(int a, int b) {
    if (a < 0 || b >= says.length || b == fixed) return false;
    final x = says[a].message, y = says[b].message;
    return x.senderId == y.senderId &&
        y.id != newFrom &&
        _minuteOf(x.at) == _minuteOf(y.at) &&
        !refunds.any((r) => r.at.isAfter(x.at) && !r.at.isAfter(y.at));
  }

  final older = <ChatLine>[], newer = <ChatLine>[], back = [...refunds];
  DateTime? day;
  void add(List<ChatLine> to, DateTime at, List<ChatLine> lines) {
    to.addAll([if (day != dayOf(at)) DayLine(at), ...lines]);
    day = dayOf(at);
  }

  for (final (i, s) in says.indexed) {
    final m = s.message, first = !together(i - 1, i), to = i < fixed ? older : newer;
    // Names are only needed when it could be somebody else.
    final many = (i < fixed ? before : people).length > 2 || m.senderId != aboutWhom;
    while (back.isNotEmpty && !back.first.at.isAfter(m.at)) {
      final refund = back.removeAt(0);
      add(to, refund.at, [RefundLine(refund)]);
    }
    add(to, m.at, [
      if (m.id == newFrom) NewLine(howManyNew),
      SaidLine(
        s.key,
        message: m,
        mine: m.senderId == me,
        first: first,
        last: !together(i, i + 1),
        named: m.senderId != me && first && many,
      ),
    ]);
  }
  for (final refund in back) {
    add(newer, refund.at, [RefundLine(refund)]);
  }
  return (older: older, newer: newer);
}

int _minuteOf(DateTime t) => t.millisecondsSinceEpoch ~/ 60000;

// ── Who is who ──────────────────────────────────────────────────────────────

/// Who is on the other side, for the top of the page.
typedef ChatFace = ({
  String title,

  /// The title in one word.
  String short,
  String subtitle,

  /// Whoever the title names. Null when it names nobody.
  String? personId,

  /// Who the phone button calls.
  Contact? call,
});

/// Who [me] is talking to in [t]. [customer] is the account of whoever the conversation is
/// with, where staff can see it.
ChatFace faceOf(
  ChatThread t, {
  required AppUser me,
  required ShopSettings shop,
  Order? order,
  AppUser? customer,
}) {
  final pharmacy = Contact(id: '', name: shop.name, phone: shop.phone);
  final rider = order != null && order.status.isOpen ? order.rider : null;
  Contact? reach(Contact c) => c.phone.isEmpty ? null : c;

  if (t.customerId == me.id) {
    return t.kind == ThreadKind.support
        ? (
            title: _helperOf(t),
            short: firstNameOf(t.agentName ?? _helperOf(t)),
            subtitle: t.subject,
            personId: t.agentId,
            call: reach(pharmacy),
          )
        : (
            title: 'Order ${t.orderNumber}',
            short: t.orderNumber ?? 'Order',
            subtitle: rider == null ? shop.name : 'Pharmacy and ${firstNameOf(rider.name)}',
            personId: null,
            // Whoever has the bag knows more about it than the shop.
            call: rider != null && rider.phone.isNotEmpty ? rider : reach(pharmacy),
          );
  }
  final phone = customer?.phone ?? order?.customer.phone ?? '';
  return (
    title: t.customerName,
    short: firstNameOf(t.customerName),
    subtitle: t.kind == ThreadKind.support
        ? t.subject
        // The strip below says which order it is, as long as the order is on this phone.
        : order == null
        ? 'Order ${t.orderNumber}'
        : phone.isEmpty
        ? 'Customer'
        : phoneLabel(phone),
    personId: t.customerId,
    call: reach(Contact(id: t.customerId, name: t.customerName, phone: phone)),
  );
}

/// Who answers a question, by name once somebody has. Behind the counter that is the pharmacist.
String _helperOf(ChatThread t) => switch (t.agentName) {
  null when t.isReport => 'Pharmacy',
  null => t.isForPharmacist ? 'Pharmacist' : 'Support',
  final name when t.isForPharmacist && _roleOf(t, t.agentId) == Role.shopkeeper =>
    '${firstNameOf(name)}, pharmacist',
  final name => name,
};

Role? _roleOf(ChatThread t, String? person) =>
    t.messages.where((m) => m.senderId == person).lastOrNull?.senderRole;

/// Whether anybody else has seen what was written [at] that moment.
bool wasSeen(ChatThread t, String me, DateTime at) =>
    t.readAt.entries.any((e) => e.key != me && e.value >= at.millisecondsSinceEpoch);

// ── Writing back ────────────────────────────────────────────────────────────

/// Whether the people of the demo are busy with an answer [now], and how long until that
/// changes.
///
/// They answer when the last word in [t] is mine, except for the goodbye on a ticket that is
/// solved. Support looks after several people at once, so its customers take longer.
({bool writing, Duration? until}) writingAt(DateTime now, ChatThread t, {required AppUser me}) {
  final last = t.last;
  if (last == null ||
      last.senderId != me.id ||
      t.status == TicketStatus.resolved && t.customerId != me.id) {
    return (writing: false, until: null);
  }
  final (from, to) = me.role == Role.support
      ? (const Duration(milliseconds: 3200), const Duration(milliseconds: 21500))
      : (const Duration(milliseconds: 1500), const Duration(milliseconds: 10500));
  final gone = now.difference(last.at);
  return gone < from
      ? (writing: false, until: from - gone)
      : gone < to
      ? (writing: true, until: to - gone)
      : (writing: false, until: null);
}

/// The role of whoever is going to answer next. In the demo their capsule with the hopping
/// grains, and the bubble that comes out of it, have the colours of that role.
Role writerOf(ChatThread t, {required AppUser me, Order? order}) {
  if (t.kind == ThreadKind.support) {
    // A question about a medicine waits for the shop, also when support has written last.
    final open = t.agentId == null && t.status == TicketStatus.open;
    if (t.isForPharmacist && (t.customerId == me.id || me.role == Role.support && open)) {
      return Role.shopkeeper;
    }
    if (t.customerId == me.id) return t.isReport ? Role.admin : Role.support;
    return _roleOf(t, t.customerId) ?? Role.customer;
  }
  final onRoad = order?.status == OrderStatus.pickedUp || order?.status == OrderStatus.arrived;
  return switch (me.role) {
    Role.customer => onRoad && order?.rider != null ? Role.rider : Role.shopkeeper,
    Role.rider => onRoad ? Role.customer : Role.shopkeeper,
    _ => Role.customer,
  };
}

// ── Words to start from ─────────────────────────────────────────────────────

/// What people in this role usually write at this point. A tap puts it into the field.
List<String> quickReplies(ChatThread t, {required AppUser me, Order? order}) {
  final mine = t.customerId == me.id;
  if (t.kind == ThreadKind.support) {
    // Words of support are no answer to a question about a medicine.
    final answered = t.messages.any(
      (m) => m.senderId != t.customerId && !(t.isForPharmacist && m.senderRole == Role.support),
    );
    if (mine) {
      return [
        if (answered) 'Thank you',
        if (isAboutBag(t)) ...['Please send the right one', 'I would like my money back'],
        if (t.topic == 'Account') 'It works now',
        'Please call me',
      ];
    }
    final name = firstNameOf(t.customerName);
    if (t.isForPharmacist) {
      if (!t.isFor(me)) {
        return ['I have asked our pharmacist, $name. The answer comes right here.'];
      }
      return [
        // Somebody who asks about one of the products knows already that it is here.
        if (t.productId == null && !answered) 'I can get it for you',
        'May I call you?',
        answered
            ? 'Is there anything else you would like to know?'
            : 'Hello $name, let me check that for you.',
      ];
    }
    if (t.isReport) {
      return [
        if (!answered) 'Thank you for telling us, $name.',
        // Only a review can be hidden.
        if (t.reportedIn == null) 'It is hidden now.',
        'I will talk to whoever wrote it.',
        'Could you tell me a little more?',
      ];
    }
    final aboutBag = t.topic == 'Order' || t.orderId != null;
    return [
      if (!answered) ...[
        'Hello $name, let me check that for you.',
        'I am sorry about that.',
        if (aboutBag) ...['Which item was it?', 'Could you send a photo?'],
        'Could you tell me a little more?',
      ] else ...[
        'Is there anything else I can help with?',
        if (aboutBag) 'Would a refund be fine?',
        'Is it working now?',
        'One moment please, let me check.',
        'I am sorry about that.',
        'Thank you for writing. Have a good day.',
      ],
    ];
  }
  final status = order?.status;
  return switch (me.role) {
    Role.customer => switch (status) {
      OrderStatus.pickedUp || OrderStatus.arrived => const [
        'Where are you?',
        'Please ring the bell',
        'Please leave it with the guard',
        'I am coming down',
      ],
      final s? when s.isOpen => const [
        'When will it be here?',
        'Please ring the bell',
        'Please call me before you come',
      ],
      _ => const ['Thank you', 'Something is missing'],
    },
    Role.rider => switch (status) {
      OrderStatus.arrived => const [
        'I am outside',
        'I am at the gate',
        'Please have your code ready',
      ],
      OrderStatus.pickedUp => const [
        'Two minutes away',
        'I am outside',
        'I am at the gate',
        'Traffic is slow, a few minutes late',
      ],
      _ => const ['I am on my way to the shop', 'Is the bag ready?'],
    },
    _ => switch (status) {
      OrderStatus.placed || OrderStatus.accepted => const [
        'We are packing it now',
        'One item is not available. Shall we send the rest?',
        'Sorry for the delay',
      ],
      final s? when s.isOpen => const [
        'It is on its way',
        'Are you at home?',
        'Sorry for the delay',
      ],
      _ => const ['Thank you for your order', 'I am sorry about that'],
    },
  };
}

/// What the shop says about a [product] it shows to somebody who [asked] for something like it.
String wordsFor(Product product, {required bool asked}) => [
  if (!product.inStock)
    '${product.name} is not here right now. I can get it for you.'
  else
    asked ? 'Yes, we have ${product.name}.' : 'We have ${product.name}.',
  if (product.needsRx) 'It needs a prescription.',
].join(' ');

// ── Links in a message ──────────────────────────────────────────────────────

/// What a piece of a message is: plain words, or something that opens with a tap, such as a
/// web address, an email address, a phone number or the number of an order.
enum PartKind { words, link, email, phone, order }

/// A piece of a message. Everything but plain words can be tapped.
typedef MessagePart = ({PartKind kind, String text});

/// Finds what can be tapped in a message. Every kind has a group with its own name.
final _parts = RegExp(
  [
    r'(?<link>(?:https?://|www\.)[^\s<>]*[^\s<>.,;:!?)\]}’”"])',
    r'(?<email>[\w.+-]+@[\w-]+(?:\.[\w-]+)+)',
    // Ten digits and more, however they are spaced. Prices and order numbers are shorter.
    r'(?<phone>(?<![\w₹.,-])\+?\d(?:[ -]?\d){9,12}(?![\w-]))',
    r'(?<order>(?<![\w-])P-\d{3,}(?![\w-]))',
    // The pharmacist sends people there in an emergency.
    r'(?<sos>(?<=\bcall )112\b)',
  ].join('|'),
  caseSensitive: false,
);

/// Splits what somebody wrote into words and things to tap.
List<MessagePart> partsOf(String text) {
  final parts = <MessagePart>[];
  var at = 0;
  for (final m in _parts.allMatches(text)) {
    if (m.start > at) parts.add((kind: PartKind.words, text: text.substring(at, m.start)));
    final kind = switch (m) {
      _ when m.namedGroup('link') != null => PartKind.link,
      _ when m.namedGroup('email') != null => PartKind.email,
      _ when m.namedGroup('order') != null => PartKind.order,
      _ => PartKind.phone,
    };
    parts.add((kind: kind, text: m[0]!));
    at = m.end;
  }
  if (at < text.length) parts.add((kind: PartKind.words, text: text.substring(at)));
  return parts;
}
