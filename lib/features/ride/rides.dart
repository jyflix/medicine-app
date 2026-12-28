import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../../core/widgets/toast.dart' show Toast;

// What a rider sees of the pharmacy's orders: the jobs on offer, the ones they took, the
// trips they finished and the money that came of them.

// ── Jobs under way ──────────────────────────────────────────────────────────

/// The rider's own open deliveries, the one to work on first. Bags on the scooter come in the
/// order of their doors, before anything that is still on the counter.
final jobsProvider = Provider<List<Order>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  final mine = [
    for (final o in ref.watch(openOrdersProvider))
      if (o.rider != null && o.rider!.id == me) o,
  ];
  return [
    ...stopsOf(mine),
    ...mine.where((o) => !o.isCollected).toList()
      ..sort((a, b) => a._startsAt.compareTo(b._startsAt)),
  ];
});

/// Bags that nobody took, until the shop has unpacked them. They are no job any more, but the
/// rider still has them in the box.
final bagsBackProvider = Provider<List<Order>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  return [
    for (final o in ref.watch(ordersProvider))
      if (o.comingBack && o.rider?.id == me) o,
  ];
});

/// What goes along on one trip: the `bags` on the scooter in the order of their doors, and the
/// ones the rider stands `waiting` for at the counter, those that are packed first.
typedef Load = ({List<Order> bags, List<Order> waiting});

/// Picks the [Load] out of the open [jobs] of one rider. A job is in neither list before the rider
/// has come to the counter for it, and neither is one for a later slot.
Load loadOf(List<Order> jobs, DateTime now) {
  final waiting = [
    for (final o in jobs)
      if (!o.isCollected && o.riderHereAt != null && !o.isForLater(now)) o,
  ];
  bool ready(Order o) => o.status == OrderStatus.packed && !o.hasRecalled;
  return (
    bags: stopsOf(jobs),
    waiting: [...waiting.where(ready), ...waiting.where((o) => !ready(o))],
  );
}

/// What an open job means for the rider who has it: how far it has come, what it pays and what
/// still lies ahead.
extension JobRules on Order {
  /// Whether the rider has collected the bag. Meant for open jobs only: an order that was cancelled
  /// in the shop would count as collected too.
  bool get isCollected => status.index >= OrderStatus.pickedUp.index;

  /// What jobs at the counter are sorted by: the start of the slot, or when it was ordered.
  DateTime get _startsAt => isScheduled ? slot!.start : createdAt;

  /// Taken, but for a slot that is still a while off. It keeps nobody at work, just as the
  /// engine lets people go offline with it.
  bool isForLater(DateTime now) =>
      isScheduled && !isCollected && slot!.start.isAfter(now.add(const Duration(hours: 1)));

  /// What the rider gets for bringing it.
  Money get pay => riderPay + bill.tip;

  /// Still to be paid at the door, however the customer pays.
  Money get dueAtDoor => status.isOpen && payStatus == PayStatus.due && bill.payable.isPositive
      ? bill.payable
      : Money.zero;

  /// What the customer most likely holds out: the note they told the shop about, as long as it
  /// is more than they owe, or else exactly that.
  Money get likelyGiven => changeToBring.isPositive ? payWith! : dueAtDoor;

  /// Road still ahead of the rider, in kilometres.
  double get kmLeft => riderAt == null ? distanceKm : kmFrom(riderAt!);

  /// Minutes to the door, at least 1, however late it is.
  int minutesLeft(DateTime now) =>
      math.max(1, ((arrivesAt(now) ?? now).difference(now).inSeconds / 60).round());

  /// Close enough to the door to ask whether they have arrived.
  bool get isNearDoor => switch ((riderAt, address?.at)) {
    (final at?, final door?) => at.kmTo(door) <= 0.08,
    _ => false,
  };
}

// ── Jobs on offer ───────────────────────────────────────────────────────────

/// Jobs this rider could take, the longest waiting first. None while they are offline: the
/// engine would refuse them anyway.
final offersProvider = Provider<List<Order>>((ref) {
  if (!ref.watch(onlineProvider)) return const [];
  return [...ref.watch(openOrdersProvider).where((o) => o.isOpenJob)]
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
});

/// Whether the rider is at work. Only then does the pharmacy offer them jobs.
final onlineProvider = Provider<bool>(
  (ref) => ref.watch(meProvider.select((me) => me?.rider?.online ?? false)),
);

/// On the road: a moment after going online, so that the street comes to life first and the
/// offers come riding in after it.
final onRoadProvider = NotifierProvider<OnRoad, bool>(OnRoad.new);

/// Follows [onlineProvider], 1.2 seconds behind when the rider goes online. Going offline counts at
/// once, and whoever is online already when the app opens does not wait either.
final class OnRoad extends Notifier<bool> {
  @override
  bool build() {
    final online = ref.watch(onlineProvider), before = stateOrNull ?? online;
    if (!online || before) return online;
    final wake = Timer(const Duration(milliseconds: 1200), () => state = true);
    ref.onDispose(wake.cancel);
    return false;
  }
}

/// Where an offer is: on the screen, put aside because its time ran out, or passed on and
/// about to be gone for good.
enum OfferPlace { shown, aside, passed }

/// The place of one offer. `until` is when it leaves the screen by itself, which only counts while
/// it is [OfferPlace.shown].
typedef OfferSpot = ({OfferPlace place, DateTime until});

/// The offers by the id of their order.
///
/// An offer that runs out is only put aside here. Telling the engine would hide the job from
/// this rider for good, and they may just have been waiting at a traffic light.
final offerBoardProvider = NotifierProvider<OfferBoard, Map<String, OfferSpot>>(OfferBoard.new);

/// Moves the offers from one [OfferPlace] to another. An offer that somebody else takes, or that
/// the shop withdraws, drops out by itself.
final class OfferBoard extends Notifier<Map<String, OfferSpot>> {
  /// How long an offer stays on the screen.
  static const stay = Duration(seconds: 60);

  /// How long passing on a job can be taken back.
  static Duration get regret => Toast.timeFor(const Duration(seconds: 5));

  /// On the screen, with the whole time to decide.
  OfferSpot get _fresh => (place: OfferPlace.shown, until: ref.read(clockProvider)().add(stay));

  @override
  Map<String, OfferSpot> build() {
    final before = stateOrNull ?? const {};
    return {for (final o in ref.watch(offersProvider)) o.id: before[o.id] ?? _fresh};
  }

  void _move(String id, OfferPlace place) {
    final spot = state[id];
    if (spot == null) return;
    state = {...state, id: place == OfferPlace.shown ? _fresh : (place: place, until: spot.until)};
  }

  /// Puts an offer aside whose time is up. One that the rider has passed on stays where it is.
  void ranOut(String id) {
    if (state[id]?.place == OfferPlace.shown) _move(id, OfferPlace.aside);
  }

  /// Puts everything that ran out back on the screen, with new time to decide.
  void bringBack() => state = {
    for (final MapEntry(:key, :value) in state.entries)
      key: value.place == OfferPlace.aside ? _fresh : value,
  };

  /// Takes the job off the screen at once, and tells the pharmacy when it is too late for
  /// [keep].
  void pass(String id) {
    final me = ref.read(sessionProvider)?.userId;
    _move(id, OfferPlace.passed);
    Timer(regret, () async {
      if (!ref.mounted || state[id]?.place != OfferPlace.passed) return;
      if (ref.read(sessionProvider)?.userId != me) return;
      try {
        await ref.read(apiProvider).passJob(id);
      } on Object {
        // Without an answer the job is still on offer, so it goes back to the others.
        if (ref.mounted) _move(id, OfferPlace.aside);
      }
    });
  }

  /// Takes [pass] back. Does nothing once the pharmacy has been told.
  void keep(String id) {
    if (state[id]?.place == OfferPlace.passed) _move(id, OfferPlace.shown);
  }
}

/// A job on offer, and when it goes away by itself.
typedef ShownOffer = ({Order order, DateTime until});

/// The offers on the screen in the order they came up. A new one goes to the end, so that a
/// card never moves away from under somebody's thumb.
final shownOffersProvider = Provider<List<ShownOffer>>((ref) {
  if (!ref.watch(onRoadProvider)) return const [];
  final board = ref.watch(offerBoardProvider);
  return [
    for (final o in ref.watch(offersProvider))
      if (board[o.id] case (place: OfferPlace.shown, :final until)) (order: o, until: until),
  ]..sort(byArrival);
});

/// Sorts offers by when they came up. Each of them stays for the same time, so the one that runs
/// out first came first.
int byArrival(ShownOffer a, ShownOffer b) {
  final first = a.until.compareTo(b.until);
  return first != 0 ? first : a.order.createdAt.compareTo(b.order.createdAt);
}

/// How many offers ran out and are still there to be taken.
final asideOffersProvider = Provider<int>(
  (ref) => ref.watch(offerBoardProvider).values.where((s) => s.place == OfferPlace.aside).length,
);

// ── Trips and money ─────────────────────────────────────────────────────────

/// Finished trips, the latest first. A job that was cancelled before it was collected is
/// not a trip.
final tripsProvider = Provider<List<Order>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  return [
    for (final o in ref.watch(ordersProvider))
      if (o.rider != null && o.rider!.id == me && o.isTrip) o,
  ]..sort((a, b) => b.endedAt.compareTo(a.endedAt));
});

/// What a finished job was worth to the rider. One that ended with the bag back at the shop is a
/// trip as well, because the road was the same.
extension TripRules on Order {
  bool get isTrip => status == OrderStatus.delivered || status == OrderStatus.returned;

  /// When the customer got the bag, or when the delivery was given up.
  DateTime get endedAt => timeOf(status) ?? updatedAt;

  /// The tip was for bringing it, so there is none when it went back.
  Money get earned => status == OrderStatus.returned ? riderPay : pay;

  Money get tipEarned => status == OrderStatus.returned ? Money.zero : bill.tip;
}

/// One day at work. `earned` is the whole pay, with the `tips` in it.
typedef RiderDay = ({DateTime day, Money earned, Money tips, List<Order> trips});

/// What the rider made on each day they worked, by the start of the day.
final daysProvider = Provider<Map<DateTime, RiderDay>>((ref) {
  final trips = <DateTime, List<Order>>{};
  for (final o in ref.watch(tripsProvider)) {
    (trips[dayOf(o.endedAt)] ??= []).add(o);
  }
  return {
    for (final MapEntry(key: day, value: all) in trips.entries)
      day: (
        day: day,
        earned: Money.sum(all.map((o) => o.earned)),
        tips: Money.sum(all.map((o) => o.tipEarned)),
        trips: all,
      ),
  };
});

/// What was made on one day, by the start of that day. Days off are zero.
final dayProvider = Provider.family<RiderDay, DateTime>(
  (ref, day) =>
      ref.watch(daysProvider)[day] ??
      (day: day, earned: Money.zero, tips: Money.zero, trips: const []),
);

/// The Monday of the week [day] is in.
DateTime mondayOf(DateTime day) => DateTime(day.year, day.month, day.day - (day.weekday - 1));

/// Monday to Sunday, days off included, by the Monday it starts with.
final weekProvider = Provider.family<List<RiderDay>, DateTime>(
  (ref, monday) => [
    for (var i = 0; i < 7; i++)
      ref.watch(dayProvider(DateTime(monday.year, monday.month, monday.day + i))),
  ],
);

/// How many weeks before the one of [now] there is something to look at.
int weeksBack(Iterable<DateTime> days, DateTime now) {
  if (days.isEmpty) return 0;
  final first = days.reduce((a, b) => a.isBefore(b) ? a : b);
  // Half a day more, as a night in between may be an hour short.
  final gone = mondayOf(now).difference(mondayOf(first)) + const Duration(hours: 12);
  return math.max(0, gone.inDays ~/ 7);
}

/// Money that changed hands with the pharmacy: pay that was paid out and cash that was
/// handed in, the latest first.
final settlementsProvider = Provider<List<LedgerEntry>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  return [
    for (final e in ref.rows(Col.ledger))
      // Phones carry a hundred days. One entry stands for everything before, and is no payment.
      if (e.userId == me && e.orderId == null && !e.id.startsWith('led_before')) e,
  ]..sort((a, b) => b.at.compareTo(a.at));
});

// ── Messages ────────────────────────────────────────────────────────────────

/// A code somebody sent in the chat of an order.
typedef SentCode = ({String messageId, String from, String text, String code});

final _digits = RegExp(r'(?<!\d)\d{4}(?!\d)');

/// The newest message from someone in [from] with a code in it. A message that says it is a
/// code goes before one that merely has four digits, such as the number of a flat.
SentCode? sentCode(ChatThread? chat, Set<Role> from) {
  SentCode? maybe;
  for (final m in (chat?.messages ?? const <ChatMessage>[]).reversed) {
    if (!from.contains(m.senderRole)) continue;
    final code = _digits.firstMatch(m.text)?[0];
    if (code == null) continue;
    final found = (messageId: m.id, from: m.senderName, text: m.text, code: code);
    if (m.text.trim() == code || m.text.toLowerCase().contains('code')) return found;
    maybe ??= found;
  }
  return maybe;
}

/// The conversation about an order. Null until somebody wrote.
final jobChatProvider = Provider.family<ChatThread?, String>(
  (ref, orderId) => ref
      .watch(threadsProvider)
      .where((t) => t.kind == ThreadKind.order && t.orderId == orderId)
      .firstOrNull,
);
