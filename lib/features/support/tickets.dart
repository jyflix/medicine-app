import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/order_steps.dart' show firstNameOf;

/// Which questions wait for an answer, in which order, and what became of the others.
/// Everything here is worked out from the live conversations.

// ── Changes that can be undone ──────────────────────────────────────────────

/// What support has just done with a ticket. It shows everywhere at once and goes out when
/// the chance to undo it has passed: a ticket cannot be given back, and the message that it
/// is solved cannot be taken back.
@immutable
final class HeldChange {
  const HeldChange({this.status, this.take = false, required this.after});

  final TicketStatus? status;

  /// Makes it mine.
  final bool take;

  /// The last message at that moment.
  final String? after;

  ChatThread on(ChatThread t, AppUser me) => t.copyWith(
    status: status,
    agentId: take ? () => me.id : null,
    agentName: take ? () => me.name : null,
  );
}

final heldChangesProvider = NotifierProvider<HeldChanges, Map<String, HeldChange>>(HeldChanges.new);

final class HeldChanges extends Notifier<Map<String, HeldChange>> {
  /// A little longer than the message with "Undo" in it stays.
  static const grace = Duration(milliseconds: 5600);

  final _waiting = <String, (Timer, OverlayState)>{};

  @override
  Map<String, HeldChange> build() {
    // Whoever signs in next has nothing to do with them.
    ref.watch(sessionProvider.select((s) => s?.userId));
    ref.listen(tickProvider(Col.threads), (_, _) => _look());
    // Nobody can undo in an app that is put away, and it may not come back.
    final life = AppLifecycleListener(onHide: finish);
    ref.onDispose(() {
      life.dispose();
      for (final (timer, _) in _waiting.values) {
        timer.cancel();
      }
      _waiting.clear();
    });
    return const {};
  }

  void _hold(String id, HeldChange change, OverlayState overlay) {
    // Something else was done with it a moment ago. Both count.
    final before = state[id];
    _waiting.remove(id)?.$1.cancel();
    _waiting[id] = (Timer(grace, () => _send(id)), overlay);
    state = {
      ...state,
      id: HeldChange(
        status: change.status ?? before?.status,
        take: change.take || (before?.take ?? false),
        after: change.after,
      ),
    };
  }

  void _undo(String id) {
    _waiting.remove(id)?.$1.cancel();
    state = {...state}..remove(id);
  }

  /// Sends everything that waits, for example before signing out.
  Future<void> finish() => Future.wait([..._waiting.keys].map(_send));

  Future<void> _send(String id) async {
    final change = state[id], waiting = _waiting.remove(id);
    if (change == null || waiting == null) return;
    final (timer, overlay) = waiting;
    timer.cancel();
    try {
      await ref.read(apiProvider).updateTicket(id, status: change.status, assignToMe: change.take);
    } on Object catch (error) {
      if (overlay.mounted) {
        Haptics.error();
        Toast.show(
          overlay.context,
          error is AppFault ? error.message : 'Something went wrong. Please try again.',
          tone: Tone.bad,
          on: overlay,
        );
      }
    }
    // Something new may have been done with it by now.
    if (ref.mounted && !_waiting.containsKey(id)) state = {...state}..remove(id);
  }

  /// Somebody who writes again has not been helped yet.
  void _look() {
    final db = ref.read(backendProvider).db;
    for (final MapEntry(key: id, value: change) in state.entries.toList()) {
      final thread = db.find(Col.threads, id), last = thread?.last;
      if (change.status != TicketStatus.resolved || !_waiting.containsKey(id)) continue;
      if (last == null || last.id == change.after || last.senderId != thread!.customerId) continue;
      final overlay = _waiting[id]!.$2;
      _undo(id);
      if (!overlay.mounted) continue;
      Toast.show(
        overlay.context,
        '${firstNameOf(thread.customerName)} wrote again, so it stays open',
        icon: Icons.chat_bubble_rounded,
        on: overlay,
      );
    }
  }
}

/// Does things with tickets, each with a way back. It can still finish what somebody began
/// when the widget it was made for has gone.
final class TicketHand {
  TicketHand.of(BuildContext context, WidgetRef ref)
    : _overlay = Overlay.of(context, rootOverlay: true),
      _held = ref.read(heldChangesProvider.notifier);

  final OverlayState _overlay;
  final HeldChanges _held;

  void _do(
    ChatThread ticket,
    String said,
    IconData icon, {
    TicketStatus? status,
    bool take = false,
  }) {
    if (!_overlay.mounted) return;
    _held._hold(
      ticket.id,
      HeldChange(status: status, take: take, after: ticket.last?.id),
      _overlay,
    );
    Toast.show(
      _overlay.context,
      said,
      on: _overlay,
      icon: icon,
      tone: status == TicketStatus.resolved ? Tone.good : Tone.plain,
      action: 'Undo',
      onAction: () => _held._undo(ticket.id),
      stay: const Duration(seconds: 5),
    );
  }

  /// Makes a ticket mine.
  void take(ChatThread ticket) => _do(
    ticket,
    'You help ${firstNameOf(ticket.customerName)} now',
    Icons.support_agent_rounded,
    take: true,
  );

  /// Marks a ticket as solved. The customer hears of it once it cannot be undone any more.
  void solve(ChatThread ticket) => _do(
    ticket,
    'Solved for ${firstNameOf(ticket.customerName)}',
    Icons.check_rounded,
    status: TicketStatus.resolved,
  );

  /// Puts a solved ticket back among those that wait for an answer.
  void reopen(ChatThread ticket) =>
      _do(ticket, 'Open again', Icons.replay_rounded, status: TicketStatus.open);
}

// ── The desk ────────────────────────────────────────────────────────────────

/// Every request for help, with what was done a moment ago already in it.
final deskProvider = Provider<List<ChatThread>>((ref) {
  final held = ref.watch(heldChangesProvider), me = ref.watch(meProvider);
  return [
    for (final t in ref.watch(threadsProvider))
      if (t.kind == ThreadKind.support)
        me == null || !held.containsKey(t.id) ? t : held[t.id]!.on(t, me),
  ];
});

/// One conversation, with what was done a moment ago already in it.
final threadProvider = Provider.autoDispose.family<ChatThread?, String>((ref, id) {
  final thread = ref.row(Col.threads, id), me = ref.watch(meProvider);
  final held = ref.watch(heldChangesProvider.select((all) => all[id]));
  return thread == null || held == null || me == null ? thread : held.on(thread, me);
});

/// The tickets of each kind, the most pressing one first.
final ticketsByStatusProvider = Provider<Map<TicketStatus, List<ChatThread>>>((ref) {
  final by = {for (final s in TicketStatus.values) s: <ChatThread>[]};
  for (final t in ref.watch(deskProvider)) {
    by[t.status]!.add(t);
  }
  by[TicketStatus.open]!.sort(_mostPressing);
  by[TicketStatus.waiting]!.sort((a, b) {
    final urgent = b.priority.index - a.priority.index;
    return urgent != 0 ? urgent : _lastAt(a).compareTo(_lastAt(b));
  });
  by[TicketStatus.resolved]!.sort((a, b) => _lastAt(b).compareTo(_lastAt(a)));
  return by;
});

DateTime _lastAt(ChatThread t) => t.last?.at ?? t.createdAt;

int _mostPressing(ChatThread a, ChatThread b) {
  final urgent = b.priority.index - a.priority.index;
  if (urgent != 0) return urgent;
  return (a.waitingSince ?? _lastAt(a)).compareTo(b.waitingSince ?? _lastAt(b));
}

/// The ticket to go on with after [id]: the most pressing one that nobody else has.
ChatThread? nextTicket(Iterable<ChatThread> open, {required String after, required String me}) =>
    open.where((t) => t.id != after && (t.agentId == null || t.agentId == me)).firstOrNull;

extension TicketFacts on ChatThread {
  /// When the first question that has no answer yet came in. Null when nobody waits.
  DateTime? get waitingSince {
    DateTime? since;
    for (final m in messages.reversed) {
      if (m.senderId != customerId) break;
      since = m.at;
    }
    return since;
  }

  /// The first answer they got, whoever gave it.
  ChatMessage? get firstAnswer => messages.where((m) => m.senderId != customerId).firstOrNull;
}

/// How somebody who waits for [span] probably feels about it.
Tone toneOfWaiting(Duration span) => switch (span.inMinutes) {
  < 10 => Tone.plain,
  < 30 => Tone.warn,
  _ => Tone.bad,
};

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

// ── The day ─────────────────────────────────────────────────────────────────

/// What somebody in support has done today.
typedef SupportDay = ({
  /// Tickets they wrote in.
  int answered,
  int solved,

  /// How long people waited for the first answer, on average. Null before the first one.
  Duration? firstReply,

  /// Messages sent in each hour of the day.
  List<int> byHour,
});

SupportDay supportDayOf(Iterable<ChatThread> tickets, {required String me, required DateTime now}) {
  final today = dayOf(now), byHour = List.filled(24, 0), waits = <Duration>[];
  var answered = 0, solved = 0;
  for (final t in tickets) {
    final mine = t.messages.where((m) => m.senderId == me && dayOf(m.at) == today);
    for (final m in mine) {
      byHour[m.at.hour]++;
    }
    if (mine.isNotEmpty) answered++;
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
    byHour: byHour,
  );
}

final supportDayProvider = Provider<SupportDay>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId)) ?? '';
  return supportDayOf(ref.watch(deskProvider), me: me, now: ref.watch(clockProvider)());
});
