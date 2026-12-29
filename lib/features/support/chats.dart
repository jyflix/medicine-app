import 'package:pharmacy_core/pharmacy_core.dart';

import '../common/help_bag.dart' show isAboutBag;
import '../staff/desk.dart' show TicketFacts;
import '../staff/order_steps.dart' show firstNameOf;
import '../staff/words.dart' show asLine;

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

  /// The first and the last of its group.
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

  /// What they do here, or what it is about while nobody has a name yet.
  String subtitle,

  /// Whoever the title names, and as what they work. Null when it names nobody.
  String? personId,
  Role role,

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
  Contact? reach(Contact c) => c.phone.isEmpty ? null : c;

  if (t.customerId == me.id) {
    if (t.kind == ThreadKind.support) {
      final helper = t.agentName, work = _workOf(t);
      return (
        title: helper ?? work,
        short: helper == null ? work : firstNameOf(helper),
        subtitle: helper == null ? asLine(t.subject) : work,
        personId: t.agentId,
        role: Role.support,
        call: reach(pharmacy),
      );
    }
    // Whoever has the bag knows more about it than the shop.
    if (riderWith(order) case final rider?) {
      return (
        title: rider.name,
        short: firstNameOf(rider.name),
        subtitle: 'Your rider',
        personId: rider.id,
        role: Role.rider,
        call: reach(rider) ?? reach(pharmacy),
      );
    }
    return (
      title: 'Pharmacy',
      short: 'Pharmacy',
      subtitle: 'Order ${t.orderNumber}',
      personId: null,
      role: Role.shopkeeper,
      call: reach(pharmacy),
    );
  }
  final phone = customer?.phone ?? order?.customer.phone ?? '';
  return (
    title: t.customerName,
    short: firstNameOf(t.customerName),
    // The strip below says which order it is, as long as the order is on this phone.
    subtitle: t.kind == ThreadKind.order && order == null
        ? 'Order ${t.orderNumber}'
        : (customer?.role ?? Role.customer).label,
    personId: t.customerId,
    role: Role.customer,
    call: reach(Contact(id: t.customerId, name: t.customerName, phone: phone)),
  );
}

/// The rider who is on the road with the bag of this [order]. Null before and after that.
Contact? riderWith(Order? order) => switch (order?.status) {
  OrderStatus.pickedUp || OrderStatus.arrived => order!.rider,
  _ => null,
};

/// What the top of the page says while somebody who works as a [writer] is busy with an answer.
/// Whoever the title of the page names, which is somebody who works as [named], needs no name.
String typingWords(ChatThread t, Role writer, {required Role named}) => switch (writer) {
  _ when t.kind == ThreadKind.support || writer == named => 'Typing…',
  Role.rider => 'Rider is typing…',
  Role.customer => '${firstNameOf(t.customerName)} is typing…',
  _ => 'Pharmacy is typing…',
};

/// What whoever answers a question does here. Behind the counter that is the pharmacist.
String _workOf(ChatThread t) =>
    switch (t.messages.where((m) => m.senderId == t.agentId).lastOrNull?.senderRole) {
      _ when t.isReport => 'Pharmacy',
      Role.admin => 'Pharmacy',
      Role.support => 'Support',
      Role.shopkeeper => 'Pharmacist',
      _ => t.isForPharmacist ? 'Pharmacist' : 'Support',
    };

/// Whether anybody else has seen what was written [at] that moment.
bool wasSeen(ChatThread t, String me, DateTime at) =>
    t.readAt.entries.any((e) => e.key != me && e.value >= at.millisecondsSinceEpoch);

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
      // Whatever they write opens it again, so there is nothing to say thank you with.
      if (t.status == TicketStatus.resolved) return const ['I still need help', 'Please call me'];
      return [
        if (answered) 'Thank you',
        if (isAboutBag(t)) ...['Please send the right one', 'I want a refund'],
        if (t.topic == 'Account') 'It works now',
        'Please call me',
      ];
    }
    final name = firstNameOf(t.customerName);
    if (t.isForPharmacist) {
      if (!t.isFor(me)) {
        return ['I have asked our pharmacist, $name.'];
      }
      return [
        // Somebody who asks about one of the products knows already that it is here.
        if (t.productId == null && !answered) 'I can get it for you',
        'May I call you?',
        answered ? 'Do you have another question?' : 'Hello $name, let me check that.',
      ];
    }
    if (t.isReport) {
      return [
        if (!answered) 'Thank you for telling us, $name.',
        // Only a review can be hidden.
        if (t.reportedIn == null) 'It is hidden now.',
        'I will talk to them.',
        'Could you tell me more?',
      ];
    }
    final aboutBag = t.topic == 'Order' || t.orderId != null;
    return [
      if (!answered) ...[
        'Hello $name, let me check that.',
        'Sorry about that.',
        if (aboutBag) ...['Which item was it?', 'Could you send a photo?'],
        'Could you tell me more?',
      ] else ...[
        'Anything else I can help with?',
        aboutBag ? 'Would a refund be fine?' : 'Is it working now?',
        'One moment, let me check.',
        'Sorry about that.',
        'Have a good day.',
      ],
    ];
  }
  final status = order?.status;
  return switch (me.role) {
    Role.customer => switch (status) {
      OrderStatus.pickedUp || OrderStatus.arrived => const [
        'Where are you?',
        'Please ring the bell',
        'Leave it with the guard',
        'I am coming down',
      ],
      final s? when s.isOpen => const [
        'When will it arrive?',
        'Please ring the bell',
        'Call me before you come',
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
        'A few minutes late, traffic',
      ],
      _ => const ['On my way to the shop', 'Is the order ready?'],
    },
    _ => switch (status) {
      OrderStatus.placed || OrderStatus.accepted => const [
        'We are packing it now',
        'One item is not available. Send the rest?',
        'Sorry for the delay',
      ],
      final s? when s.isOpen => const [
        'It is on the way',
        'Are you at home?',
        'Sorry for the delay',
      ],
      _ => const ['Thank you for your order', 'Sorry about that'],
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
