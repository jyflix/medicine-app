import 'package:pharmacy_core/pharmacy_core.dart';

import '../staff/desk.dart';

export '../staff/desk.dart';

// What only the pages of support do with the tickets of the desk: find them, and tell how
// the day went.

/// Tickets that match what was typed: a name, an order number, or words from it.
List<ChatThread> findTickets(Iterable<ChatThread> tickets, String typed) {
  final words = typed.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [
    for (final t in tickets)
      if ([
            t.customerName,
            t.subject,
            t.topic,
            t.orderNumber ?? '',
            for (final m in t.messages) m.text,
          ].join('\n').toLowerCase()
          case final all when words.every(all.contains))
        t,
  ];
}

/// What somebody in support has done today.
typedef SupportDay = ({
  /// Tickets they wrote in.
  int answered,
  int solved,

  /// How long people waited for the first answer, on average. Null before the first one.
  Duration? firstReply,
});

/// What [me] has done with the [tickets] today, which is the day of [now]. A solved ticket
/// counts for whoever has it.
SupportDay supportDayOf(Iterable<ChatThread> tickets, {required String me, required DateTime now}) {
  final today = dayOf(now), waits = <Duration>[];
  var answered = 0, solved = 0;
  for (final t in tickets) {
    if (t.messages.any((m) => m.senderId == me && dayOf(m.at) == today)) answered++;
    if (t.status == TicketStatus.resolved && t.agentId == me && dayOf(t.updatedAt) == today) {
      solved++;
    }
    if (t.firstAnswer case final first? when first.senderId == me && dayOf(first.at) == today) {
      waits.add(first.at.difference(t.createdAt));
    }
  }
  return (
    answered: answered,
    solved: solved,
    firstReply: waits.isEmpty ? null : waits.reduce((a, b) => a + b) ~/ waits.length,
  );
}
