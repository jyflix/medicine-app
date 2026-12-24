import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';

/// What a conversation is made of from top to bottom, who is on the other side of it and
/// which words are usually needed. Nothing in here draws anything.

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

/// A message with the key it has on the screen.
typedef Say = ({String key, ChatMessage message});

/// The lines of a conversation, oldest first.
///
/// [newFrom] is the message that was the first new one, if there was any. [fixed] messages
/// were there from the start: what is added below them never changes how they look, so
/// nobody's reading place moves.
List<ChatLine> chatLines(
  List<Say> says, {
  required String me,
  String? newFrom,
  int howManyNew = 0,
  int fixed = 0,
  String? aboutWhom,
}) {
  final people = {me, for (final s in says) s.message.senderId};
  bool together(int a, int b) {
    if (a < 0 || b >= says.length || b == fixed) return false;
    final x = says[a].message, y = says[b].message;
    return x.senderId == y.senderId && y.id != newFrom && _minuteOf(x.at) == _minuteOf(y.at);
  }

  return [
    for (final (i, s) in says.indexed) ...[
      if (i == 0 || dayOf(says[i - 1].message.at) != dayOf(s.message.at)) DayLine(s.message.at),
      if (s.message.id == newFrom) NewLine(howManyNew),
      SaidLine(
        s.key,
        message: s.message,
        mine: s.message.senderId == me,
        first: !together(i - 1, i),
        last: !together(i, i + 1),
        named:
            s.message.senderId != me &&
            !together(i - 1, i) &&
            (people.length > 2 || s.message.senderId != aboutWhom),
      ),
    ],
  ];
}

int _minuteOf(DateTime t) => t.millisecondsSinceEpoch ~/ 60000;

// ── Who is who ──────────────────────────────────────────────────────────────

String firstNameOf(String name) => name.trim().split(RegExp(r'\s+')).first;

/// Who is on the other side, for the top of the page.
typedef ChatFace = ({
  String title,
  String subtitle,

  /// Whoever the title names. Null when it names nobody.
  String? personId,

  /// Who the phone button calls.
  Contact? call,
});

/// [customer] is the account of whoever the conversation is with, where staff can see it.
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
            title: t.agentName ?? 'Support',
            subtitle: t.subject,
            personId: t.agentId,
            call: reach(pharmacy),
          )
        : (
            title: 'Order ${t.orderNumber}',
            subtitle: joinWords([shop.name, if (rider != null) firstNameOf(rider.name)]),
            personId: null,
            // Whoever has the bag knows more about it than the shop.
            call: rider != null && rider.phone.isNotEmpty ? rider : reach(pharmacy),
          );
  }
  final phone = customer?.phone ?? order?.customer.phone ?? '';
  final helper = rider != null && rider.id != me.id ? ', with ${firstNameOf(rider.name)}' : '';
  return (
    title: t.customerName,
    subtitle: t.kind == ThreadKind.support ? t.subject : '${t.orderNumber}$helper',
    personId: t.customerId,
    call: reach(Contact(id: t.customerId, name: t.customerName, phone: phone)),
  );
}

/// Whether anybody else has seen what was written [at] that moment.
bool wasSeen(ChatThread t, String me, DateTime at) =>
    t.readAt.entries.any((e) => e.key != me && e.value >= at.millisecondsSinceEpoch);

// ── Writing back ────────────────────────────────────────────────────────────

/// When the people of the demo are busy writing, counted from the last message. They take
/// longer to answer support, who has a list of people to look after.
({Duration from, Duration to}) writingTime(Role reader) => reader == Role.support
    ? (from: const Duration(milliseconds: 3200), to: const Duration(milliseconds: 21500))
    : (from: const Duration(milliseconds: 1500), to: const Duration(milliseconds: 10500));

/// Whether the demo's people answer the last word in [t]: it is mine, and it is not the
/// goodbye on a ticket that is solved.
bool isAnswered(ChatThread t, String me) {
  final last = t.last;
  if (last == null || last.senderId != me) return false;
  return t.status != TicketStatus.resolved || t.customerId == me;
}

// ── Words to start from ─────────────────────────────────────────────────────

/// What people in this role usually write at this point. A tap puts it into the field.
List<String> quickReplies(ChatThread t, {required AppUser me, Order? order}) {
  final mine = t.customerId == me.id;
  if (t.kind == ThreadKind.support) {
    if (mine) return const ['Thank you', 'It works now', 'Please call me'];
    final name = firstNameOf(t.customerName);
    final answered = t.messages.any((m) => m.senderId != t.customerId);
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
      final s? when s.isOpen => const ['It is on its way', 'Are you at home?', 'Sorry for the delay'],
      _ => const ['Thank you for your order', 'I am sorry about that'],
    },
  };
}

// ── Links in a message ──────────────────────────────────────────────────────

enum PartKind { words, link, email, phone, order }

/// A piece of a message. Everything but plain words can be tapped.
typedef MessagePart = ({PartKind kind, String text});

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
