import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import 'decisions.dart';
import 'quiet.dart';

// Which orders wait for a person, what has to be done with them next, and who can bring
// them. Everything here is worked out from the live records and kept away from the screens.

// ── Stages ──────────────────────────────────────────────────────────────────

/// Where an order stands, seen from behind the counter.
enum Stage {
  fresh('New'),
  packing('Packing'),
  road('On the way'),
  done('Done');

  const Stage(this.label);

  final String label;

  static Stage of(Order order) => switch (order.status) {
    OrderStatus.placed => fresh,
    OrderStatus.accepted || OrderStatus.packed => packing,
    OrderStatus.pickedUp || OrderStatus.arrived => road,
    _ => done,
  };
}

/// The tab of the orders screen that is open. Today's list opens the right one from outside.
final stageProvider = NotifierProvider<StageChoice, Stage>(StageChoice.new);

/// Remembers the open tab.
final class StageChoice extends Notifier<Stage> {
  @override
  Stage build() => Stage.fresh;

  void show(Stage stage) => state = stage;
}

/// How long a customer should wait for an answer. After this the shop is reminded.
const answerWithin = Duration(minutes: 5);

/// How long a packed bag may wait before the shop is asked to choose a rider itself.
const riderWithin = Duration(minutes: 10);

/// Packing for a later slot starts this long before the slot does.
const packAhead = Duration(hours: 1);

/// When packing has to start: straight away, or an hour before a later slot.
DateTime packingStarts(Order order) =>
    order.isScheduled ? order.slot!.start.subtract(packAhead) : order.createdAt;

/// The open orders of each stage, the most pressing one first.
final openByStageProvider = Provider<Map<Stage, List<Order>>>((ref) {
  final stages = {for (final s in Stage.values) s: <Order>[]};
  for (final order in ref.watch(openOrdersNowProvider)) {
    stages[Stage.of(order)]!.add(order);
  }
  // Whoever has waited longest is first, so that a new order never pushes the others away from
  // under a thumb. Last are those that wait for the customer: nobody here can do anything yet.
  final role = ref.watch(roleProvider), find = ref.watch(findProductProvider);
  final stuck = {
    for (final o in stages[Stage.fresh]!)
      if (_isStuck(o, ref.watch(prescriptionNowProvider(o.prescriptionId)), role, find)) o.id,
  };
  int later(Order o) => stuck.contains(o.id) ? 1 : 0;
  stages[Stage.fresh]!.sort((a, b) {
    final last = later(a) - later(b);
    return last != 0 ? last : a.createdAt.compareTo(b.createdAt);
  });
  int packed(Order o) => o.status == OrderStatus.packed ? 1 : 0;
  stages[Stage.packing]!.sort((a, b) {
    final step = packed(a) - packed(b);
    return step != 0 ? step : packingStarts(a).compareTo(packingStarts(b));
  });
  DateTime left(Order o) => o.timeOf(OrderStatus.pickedUp) ?? o.updatedAt;
  stages[Stage.road]!.sort((a, b) => left(a).compareTo(left(b)));
  return stages;
});

/// Orders that are over, newest first.
final doneOrdersProvider = Provider<List<Order>>(
  (ref) => [...ref.watch(ordersProvider).where((o) => !o.status.isOpen)],
);

/// Orders that match what was typed: a number, a name or a phone number.
List<Order> findOrders(Iterable<Order> orders, String typed) {
  final words = typed.trim().toLowerCase();
  final digits = words.replaceAll(RegExp(r'\D'), '');
  return [
    for (final o in orders)
      if (o.number.toLowerCase().contains(words) ||
          o.customer.name.toLowerCase().contains(words) ||
          // Three digits of a phone number are too common to mean anything on their own.
          (digits.length > 3 && o.customer.phone.replaceAll(RegExp(r'\D'), '').contains(digits)))
        o,
  ];
}

/// The first name, for the middle of a sentence. Accounts can be deleted while their orders
/// stay, and a sale over the counter may have no name at all.
String firstNameOf(String name, {String unknown = 'The customer'}) {
  final first = givenNameOf(name);
  return first.isEmpty || name.trim() == formerCustomer ? unknown : first;
}

/// The first name of whoever [order] is for.
String customerOf(Order order) => firstNameOf(order.customer.name);

// ── What comes next ─────────────────────────────────────────────────────────

/// What the prescription of an order means for packing it.
enum RxGate {
  /// Nothing in the order needs one, or a pharmacist has found all of it there.
  open,

  /// A pharmacist has to look at it: for the first time, or for something new on the order.
  pending,

  /// The customer has to choose another one.
  rejected,

  /// The record is gone, for example with the customer's account.
  missing,

  /// Admins do not see prescriptions. Whether it is approved shows when they go on.
  hidden,
}

/// Works out the gate from the prescription [rx] of [order]. The [role] counts because admins do
/// not get to see prescriptions: for them a missing one says nothing.
RxGate rxGateOf(Order order, Prescription? rx, Role? role, FindProduct find) =>
    switch (rxNeedOf(order, rx, find)) {
      RxNeed.nothing => RxGate.open,
      _ when rx == null => role == Role.admin ? RxGate.hidden : RxGate.missing,
      RxNeed.check => RxGate.pending,
      RxNeed.another => RxGate.rejected,
    };

/// The one thing the counter has to do next with an order.
enum NextStep {
  check('Check prescription'),
  accept('Accept'),
  pack('Pack'),

  /// Something in it was called back by its maker.
  swap('Swap packs'),

  /// Something in it is only handed over in the shop.
  takeOff('Take off'),
  give('Give to rider'),

  /// Somebody else is at work: the customer, or the rider.
  wait('');

  const NextStep(this.label);

  final String label;

  static NextStep of(Order order, RxGate gate, FindProduct find) => switch (order.status) {
    // Before everything else, or what the others lead to would be refused.
    OrderStatus.placed when counterOnlyIn(order, find) != null => takeOff,
    OrderStatus.placed => switch (gate) {
      RxGate.pending => check,
      RxGate.rejected || RxGate.missing => wait,
      RxGate.open || RxGate.hidden => accept,
    },
    OrderStatus.accepted || OrderStatus.packed when order.hasRecalled => swap,
    OrderStatus.accepted when counterOnlyIn(order, find) != null => takeOff,
    OrderStatus.accepted => pack,
    OrderStatus.packed when order.rider == null => give,
    _ => wait,
  };
}

/// Whether a new order needs another prescription from the customer before anybody at the
/// counter can go on with it.
bool _isStuck(Order order, Prescription? rx, Role? role, FindProduct find) =>
    order.status == OrderStatus.placed &&
    NextStep.of(order, rxGateOf(order, rx, role, find), find) == NextStep.wait;

/// What is in [order], but only goes over the counter by the list it is on today.
Set<String> staysInShop(Order order, FindProduct find) => {
  for (final l in order.lines)
    if (counterOnlyIn(order.copyWith(lines: [l]), find) != null) l.productId,
};

/// What the customer was asked to take for an item that is missing, and until when they can say
/// so. Null while there is no question.
({String productId, String words})? askedIn(Order order, FindProduct find) {
  final offer = order.offer, line = order.lineOf(offer?.productId ?? '');
  if (offer == null || line == null) return null;
  final other = find(offer.insteadId);
  return (
    productId: line.productId,
    words:
        'Asked for ${other == null ? 'another one' : nameBeside(other, line)}, until '
        '${clockLabel(offer.until)}',
  );
}

/// Since when a prescription waits for a pharmacist: since it was sent or, if it was good
/// already, since an order came with something new to look for on it. Null when it does not.
DateTime? rxWaitsSince(Prescription rx, Iterable<Order> orders, FindProduct find) {
  if (rx.status == RxStatus.pending) return rx.createdAt;
  if (rx.status == RxStatus.rejected) return null;
  final order = orderWaitingOn(rx, orders, find);
  return order != null && rxNeedOf(order, rx, find) == RxNeed.check ? order.createdAt : null;
}

/// The prescriptions that wait for a pharmacist, the longest wait first.
List<Prescription> rxToCheck(Iterable<Prescription> all, Iterable<Order> orders, FindProduct find) {
  final since = {for (final rx in all) rx: ?rxWaitsSince(rx, orders, find)};
  return since.keys.toList()..sort((a, b) => since[a]!.compareTo(since[b]!));
}

// ── What needs a person ─────────────────────────────────────────────────────

/// A rider and what is between them and the shop.
typedef RiderBook = ({AppUser rider, Money cash, Money owed, List<Order> carrying});

/// What a [RiderBook] says about its rider.
extension RiderBookReads on RiderBook {
  bool get onDuty => rider.rider?.online ?? false;

  /// With where they are this second, which [riderBooksProvider] does not follow.
  RiderBook live(WidgetRef ref) =>
      (rider: ref.row(Col.users, rider.id) ?? rider, cash: cash, owed: owed, carrying: carrying);
}

/// "5 min" until the rider of [order] is at the door, or null when they are nearly there. The
/// lists of orders keep still while somebody rides, so whatever says this looks it up itself.
String? watchTimeLeft(WidgetRef ref, Order order) {
  final clock = ref.watch(clockProvider);
  return ref.watch(
    orderNowProvider(order.id).select((o) {
      final now = clock();
      return switch (o?.arrivesAt(now)?.difference(now)) {
        final left? when left.inSeconds > 45 => spanLabel(left + const Duration(seconds: 30)),
        _ => null,
      };
    }),
  );
}

/// Everyone who delivers, those on duty first. Someone who left but still has the shop's
/// money stays on the list until that is settled.
final riderBooksProvider = Provider<List<RiderBook>>((ref) {
  final cash = <String, int>{}, owed = <String, int>{};
  for (final e in ref.rows(Col.ledger)) {
    final book = switch (e.kind) {
      LedgerKind.cash => cash,
      LedgerKind.earning => owed,
      _ => null,
    };
    book?.update(e.userId, (sum) => sum + e.amount, ifAbsent: () => e.amount);
  }
  final jobs = <String, List<Order>>{};
  for (final o in ref.watch(openOrdersNowProvider)) {
    if (o.rider case final rider?) (jobs[rider.id] ??= []).add(o);
  }
  final books = [
    for (final u in ref.watch(quietPeopleProvider))
      if (u.role == Role.rider && (u.isActive || (cash[u.id] ?? 0) != 0 || (owed[u.id] ?? 0) != 0))
        (
          rider: u,
          cash: Money(cash[u.id] ?? 0),
          owed: Money(owed[u.id] ?? 0),
          carrying: jobs[u.id] ?? const <Order>[],
        ),
  ];
  return books..sort((a, b) {
    if (a.onDuty != b.onDuty) return a.onDuty ? -1 : 1;
    return a.rider.name.compareTo(b.rider.name);
  });
});

/// Who should be asked to bring [order] first: on duty, with the fewest orders, nearest to
/// the shop. Those who passed on it come after the others.
List<RiderBook> ridersFor(Order order, Iterable<RiderBook> books, GeoPoint shop) {
  int rank(RiderBook b) =>
      (b.onDuty ? 0 : 1000) + (order.declinedBy.contains(b.rider.id) ? 100 : 0) + b.carrying.length;
  double far(RiderBook b) =>
      b.rider.rider?.at == null ? double.infinity : shop.kmTo(b.rider.rider!.at!);
  return books.where((b) => b.rider.isActive).toList()..sort((a, b) {
    final first = rank(a) - rank(b);
    return first != 0 ? first : far(a).compareTo(far(b));
  });
}

/// What waits for somebody at the counter. Each list has the longest wait first, only `cash` starts
/// with the rider who has the most.
typedef Waiting = ({
  List<Order> fresh,
  List<Prescription> rx,
  List<Order> pack,
  List<Order> bags,
  List<RiderBook> cash,
});

/// Works out what waits at [now]. New orders that need something from the customer first are left
/// out, and an order for a later slot counts once its packing has to start.
Waiting waitingAt(
  DateTime now, {
  required Iterable<Order> orders,
  required Iterable<Prescription> prescriptions,
  required Iterable<RiderBook> riders,
  required FindProduct find,
}) {
  List<Order> pick(bool Function(Order o) test, DateTime Function(Order o) since) =>
      [...orders.where(test)]..sort((a, b) => since(a).compareTo(since(b)));
  final papers = {for (final rx in prescriptions) rx.id: rx};
  return (
    fresh: pick(
      (o) =>
          o.status == OrderStatus.placed &&
          !_isStuck(o, papers[o.prescriptionId], Role.shopkeeper, find),
      (o) => o.createdAt,
    ),
    rx: rxToCheck(prescriptions, orders, find),
    pack: pick(
      (o) => o.status == OrderStatus.accepted && !now.isBefore(packingStarts(o)),
      packingStarts,
    ),
    bags: pick(
      (o) => o.status == OrderStatus.packed && o.rider == null,
      (o) => o.timeOf(OrderStatus.packed) ?? o.updatedAt,
    ),
    cash: [...riders.where((b) => b.cash.isPositive)]..sort((a, b) => b.cash.compareTo(a.cash)),
  );
}

/// How much there is to do.
extension WaitingReads on Waiting {
  /// How many kinds of work there are, each a row on Today.
  int get rows => [fresh, rx, pack, bags, cash].where((some) => some.isNotEmpty).length;
}

/// What waits for the counter at [now], for a widget that wants to hear of changes.
Waiting watchWaiting(WidgetRef ref, DateTime now) => waitingAt(
  now,
  orders: ref.watch(openOrdersNowProvider),
  prescriptions: ref.watch(prescriptionsNowProvider),
  riders: ref.watch(riderBooksProvider),
  find: ref.watch(findProductProvider),
);
