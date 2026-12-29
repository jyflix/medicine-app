import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/unsent.dart';
import 'order_steps.dart' show firstNameOf;

// The desk where requests for help are answered: by support, and by the admins of a small
// pharmacy that has nobody else for it. Everything here is worked out from the live
// conversations.

// ── Changes that can be undone ──────────────────────────────────────────────

/// What somebody did with a ticket a moment ago. It shows everywhere at once and goes out when the
/// chance to undo it has passed: nobody can take back the message that it is solved, or that
/// somebody else looks after it.
@immutable
final class HeldChange {
  const HeldChange({
    this.status,
    this.take = false,
    this.giveBack = false,
    this.topic,
    required this.after,
    required this.until,
  });

  /// How far it is after this. Null leaves that as it was, unless there is another [topic].
  final TicketStatus? status;

  /// Makes it mine, or gives it back to everybody at the desk.
  final bool take, giveBack;

  /// Another topic, for another team. It begins there as if it had just come in.
  final String? topic;

  /// The last message at that moment.
  final String? after;

  /// When it goes out.
  final DateTime until;

  /// How [t] looks once [me] has done this to it.
  ChatThread on(ChatThread t, AppUser me) {
    final frees = giveBack || topic != null;
    return t.copyWith(
      topic: topic,
      status: status ?? (topic == null ? null : TicketStatus.open),
      agentId: take || frees ? () => take ? me.id : null : null,
      agentName: take || frees ? () => take ? me.name : null : null,
    );
  }
}

/// What was done at the desk and can still be undone, by the id of the ticket.
final heldChangesProvider = NotifierProvider<HeldChanges, Map<String, HeldChange>>(HeldChanges.new);

/// Keeps every change until the time to undo it is over, and then sends it.
final class HeldChanges extends Notifier<Map<String, HeldChange>> {
  /// How long the way back is there, and a little more for a finger that is late.
  static Duration get undoFor => Toast.timeFor(const Duration(seconds: 5));
  static const spare = Duration(milliseconds: 600);
  static Duration get grace => undoFor + spare;

  final _waiting = <String, ({Timer timer, OverlayState overlay, Future<bool>? words})>{};

  @override
  Map<String, HeldChange> build() {
    // Whoever signs in next has nothing to do with them.
    ref.watch(sessionProvider.select((s) => s?.userId));
    ref.listen(tickProvider(Col.threads), (_, _) => _look());
    // Nobody can undo in an app that is put away, and it may not come back.
    final life = AppLifecycleListener(onHide: finish);
    ref.sendsBeforeLeaving(finish);
    ref.onDispose(() {
      life.dispose();
      for (final change in _waiting.values) {
        change.timer.cancel();
      }
      _waiting.clear();
    });
    return const {};
  }

  void _hold(
    ChatThread ticket,
    OverlayState overlay, {
    TicketStatus? status,
    bool take = false,
    bool giveBack = false,
    String? topic,
    Future<bool>? words,
  }) {
    // Something else was done with it a moment ago. Both count, unless one takes back the other.
    final id = ticket.id, before = state[id];
    _waiting.remove(id)?.timer.cancel();
    _waiting[id] = (timer: Timer(grace, () => _send(id)), overlay: overlay, words: words);
    state = {
      ...state,
      id: HeldChange(
        status: status ?? before?.status,
        take: take || !giveBack && topic == null && (before?.take ?? false),
        giveBack: giveBack || !take && (before?.giveBack ?? false),
        topic: topic ?? before?.topic,
        after: ticket.last?.id,
        until: ref.read(clockProvider)().add(grace),
      ),
    };
  }

  /// Takes back what was done with ticket [id], as long as nobody else has heard of it.
  void undo(String id) {
    if (_waiting.remove(id) case final change?) {
      change.timer.cancel();
      state = {...state}..remove(id);
    }
  }

  bool _justSolved(String id) =>
      _waiting.containsKey(id) && state[id]?.status == TicketStatus.resolved;

  bool _justTook(String id) => _waiting.containsKey(id) && (state[id]?.take ?? false);

  /// Sends everything that waits.
  Future<void> finish() => Future.wait([..._waiting.keys].map(_send));

  Future<void> _send(String id) async {
    final change = state[id], waiting = _waiting.remove(id);
    if (change == null || waiting == null) return;
    final (:timer, :overlay, :words) = waiting;
    timer.cancel();
    try {
      // Nothing is solved by words that never arrived. They say so themselves.
      if (await (words ?? Future.value(true))) {
        await ref
            .read(apiProvider)
            .updateTicket(
              id,
              status: change.status,
              topic: change.topic,
              assignToMe: change.take,
              release: change.giveBack,
            );
      }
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
      final overlay = _waiting[id]!.overlay;
      undo(id);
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
    bool giveBack = false,
    String? topic,
    bool quiet = false,
    Future<bool>? words,
  }) {
    if (!_overlay.mounted) return;
    _held._hold(
      ticket,
      _overlay,
      status: status,
      take: take,
      giveBack: giveBack,
      topic: topic,
      words: words,
    );
    if (quiet) return;
    Toast.show(
      _overlay.context,
      said,
      on: _overlay,
      icon: icon,
      tone: status == TicketStatus.resolved ? Tone.good : Tone.plain,
      action: 'Undo',
      onAction: () => _held.undo(ticket.id),
      stay: HeldChanges.undoFor,
    );
  }

  /// Makes a ticket mine, [quiet] when that goes without saying.
  void take(ChatThread ticket, {bool quiet = false}) => _do(
    ticket,
    'You help ${firstNameOf(ticket.customerName)} now',
    Icons.support_agent_rounded,
    take: true,
    quiet: quiet,
  );

  /// Lets go of a ticket, for whoever has time first.
  void giveBack(ChatThread ticket) {
    // Nobody has heard yet that it was taken.
    if (_held._justTook(ticket.id)) return _held.undo(ticket.id);
    _do(ticket, 'Given back', Icons.move_to_inbox_rounded, giveBack: true);
  }

  /// Hands a ticket to the shop, because only a pharmacist can say something about a medicine.
  void toPharmacist(ChatThread ticket) =>
      _do(ticket, 'Passed on', Icons.medication_rounded, topic: pharmacistTopic);

  /// Marks a ticket as solved. The customer hears of it once it cannot be undone any more.
  /// A page that shows it, with the way back, does it [quiet]. When it is solved with [words]
  /// that are still on their way, it stays open if they do not get through.
  void solve(ChatThread ticket, {bool quiet = false, Future<bool>? words}) => _do(
    ticket,
    'Solved for ${firstNameOf(ticket.customerName)}',
    Icons.check_rounded,
    status: TicketStatus.resolved,
    quiet: quiet,
    words: words,
  );

  /// Puts a solved ticket back among those that wait for an answer.
  void reopen(ChatThread ticket, {bool quiet = false}) {
    // As long as nobody has heard that it was solved, nobody has to hear of this either.
    if (_held._justSolved(ticket.id)) return _held.undo(ticket.id);
    _do(ticket, 'Open again', Icons.replay_rounded, status: TicketStatus.open, quiet: quiet);
  }
}

// ── The desk ────────────────────────────────────────────────────────────────

/// Every request for help, with what was done a moment ago already in it. What support reports is
/// for the owner to answer, and no work of theirs.
final deskProvider = Provider<List<ChatThread>>((ref) {
  final held = ref.watch(heldChangesProvider), me = ref.watch(meProvider);
  return [
    for (final t in ref.watch(threadsProvider))
      if (t.kind == ThreadKind.support && !(t.isReport && t.customerId == me?.id))
        me == null || !held.containsKey(t.id) ? t : held[t.id]!.on(t, me),
  ];
});

/// One conversation, with what was done a moment ago already in it.
final threadProvider = Provider.autoDispose.family<ChatThread?, String>((ref, id) {
  final thread = ref.row(Col.threads, id), me = ref.watch(meProvider);
  final held = ref.watch(heldChangesProvider.select((all) => all[id]));
  return thread == null || held == null || me == null ? thread : held.on(thread, me);
});

/// The tickets of each kind, the most pressing one first. The open ones are those that
/// whoever is signed in can answer.
final ticketsByStatusProvider = Provider<Map<TicketStatus, List<ChatThread>>>((ref) {
  final by = {for (final s in TicketStatus.values) s: <ChatThread>[]}, me = ref.watch(meProvider);
  for (final t in ref.watch(deskProvider)) {
    if (t.status != TicketStatus.open || me != null && t.isFor(me)) by[t.status]!.add(t);
  }
  by[TicketStatus.open]!.sort(mostPressing);
  by[TicketStatus.waiting]!.sort((a, b) {
    final urgent = b.priority.index - a.priority.index;
    return urgent != 0 ? urgent : _lastAt(a).compareTo(_lastAt(b));
  });
  by[TicketStatus.resolved]!.sort((a, b) => _lastAt(b).compareTo(_lastAt(a)));
  return by;
});

/// The questions about medicines that wait for an answer of the shop. Support sees them, so that
/// nobody has to ask twice.
final atThePharmacistProvider = Provider<List<ChatThread>>(
  (ref) => [
    for (final t in ref.watch(deskProvider))
      if (t.isForPharmacist && t.status == TicketStatus.open) t,
  ]..sort(mostPressing),
);

DateTime _lastAt(ChatThread t) => t.last?.at ?? t.createdAt;

/// Urgent tickets first, then whoever has waited longest.
int mostPressing(ChatThread a, ChatThread b) {
  final urgent = b.priority.index - a.priority.index;
  if (urgent != 0) return urgent;
  return (a.waitingSince ?? _lastAt(a)).compareTo(b.waitingSince ?? _lastAt(b));
}

/// The ticket to go on with after the one with the id [after]: the most pressing one that nobody
/// else has. [open] has to come in that order.
ChatThread? nextTicket(Iterable<ChatThread> open, {required String after, required String me}) =>
    open.where((t) => t.id != after && (t.agentId == null || t.agentId == me)).firstOrNull;

/// How far a ticket is, in the words of the desk.
extension TicketStatusWords on TicketStatus {
  /// What it means for whoever sits at the desk. The customer sees the other side of it.
  String get atDesk => switch (this) {
    TicketStatus.open => 'To answer',
    TicketStatus.waiting => 'Answered',
    TicketStatus.resolved => 'Solved',
  };
}

/// Who answers a ticket, and how long its customer has been waiting.
extension TicketFacts on ChatThread {
  /// Whether [who] is one of those who answer it: the shop when it is about a medicine, support
  /// everything else but reports, and an admin all of them.
  bool isFor(AppUser who) =>
      customerId != who.id &&
      switch (who.role) {
        Role.admin => true,
        Role.support => !isForPharmacist && !isReport,
        Role.shopkeeper => isForPharmacist,
        Role.customer || Role.rider => false,
      };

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

// ── One matter, one conversation ────────────────────────────────────────────

/// Where somebody at the desk opens a ticket. Support has its own pages for it.
String ticketPath(Role role, String id) =>
    role == Role.support ? Paths.supportTicket(id) : Paths.chat(id);

/// Where they read about a person.
String personPath(Role role, String id) =>
    role == Role.support ? Paths.supportPerson(id) : Paths.adminPerson(id);

/// The ticket about each order that is not solved, by the order. With several of them it is
/// the most pressing one.
final askedAboutProvider = Provider<Map<String, ChatThread>>((ref) {
  final by = ref.watch(ticketsByStatusProvider), asked = <String, ChatThread>{};
  for (final t in [...by[TicketStatus.open]!, ...by[TicketStatus.waiting]!]) {
    if (t.orderId case final order?) asked.putIfAbsent(order, () => t);
  }
  return asked;
});

/// Opens the conversation about [order]. A question of the customer that is not solved is
/// where they look for an answer, so it is the one to write in. Often that is the page below
/// this one. Without a question it is the chat of the order, which begins now if nobody has
/// written yet.
Future<void> openConversation(BuildContext context, WidgetRef ref, Order order) async {
  final role = ref.read(roleProvider);
  if (role == null) return;
  final asked = ref.read(askedAboutProvider)[order.id];
  if (asked == null) {
    final chat = await ref.read(apiProvider).orderChat(order.id);
    if (context.mounted) context.push<void>(Paths.chat(chat.id)).ignore();
    return;
  }
  final way = ticketPath(role, asked.id);
  final open = GoRouter.of(context).routerDelegate.currentConfiguration.matches;
  final below = open.length < 2 ? null : open[open.length - 2].matchedLocation;
  below == way ? context.pop() : context.push<void>(way).ignore();
}
