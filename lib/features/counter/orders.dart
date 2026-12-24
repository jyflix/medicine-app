import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/state/reads.dart';

/// Which orders wait for a person, what has to be done with them next, and who can bring
/// them. Everything here is worked out from the live records and kept away from the screens.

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

/// How long a sale over the counter can be taken back.
const undoWithin = Duration(hours: 24);

/// When packing has to start: straight away, or an hour before a later slot.
DateTime packingStarts(Order order) =>
    order.isScheduled ? order.slot!.start.subtract(packAhead) : order.createdAt;

/// The open orders of each stage, the most pressing one first.
final openByStageProvider = Provider<Map<Stage, List<Order>>>((ref) {
  final stages = {for (final s in Stage.values) s: <Order>[]};
  for (final order in ref.watch(openOrdersProvider)) {
    stages[Stage.of(order)]!.add(order);
  }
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

/// "Today, 4 pm to 6 pm" for the middle of a sentence. Names of days keep their capital.
String midway(String when) => when.startsWith(RegExp('Today|Tomorrow|Yesterday|As soon|Just now'))
    ? when.replaceRange(0, 1, when[0].toLowerCase())
    : when;

/// The first name, for the middle of a sentence. Accounts can be deleted while their orders
/// stay, and a sale over the counter may have no name at all.
String firstNameOf(String name, {String unknown = 'The customer'}) {
  final whole = name.trim();
  return whole.isEmpty || whole == formerCustomer ? unknown : whole.split(RegExp(r'\s+')).first;
}

/// The first name of whoever [order] is for.
String customerOf(Order order) => firstNameOf(order.customer.name);

// ── What comes next ─────────────────────────────────────────────────────────

/// What the prescription of an order means for packing it.
enum RxGate {
  /// Nothing in the order needs one, or it is approved.
  open,
  pending,
  rejected,

  /// The record is gone, for example with the customer's account.
  missing,

  /// Admins do not see prescriptions. Whether it is approved shows when they go on.
  hidden,
}

RxGate rxGateOf(Order order, Prescription? rx, Role? role) => switch (rx?.status) {
  _ when !order.needsRx => RxGate.open,
  RxStatus.approved => RxGate.open,
  RxStatus.pending => RxGate.pending,
  RxStatus.rejected => RxGate.rejected,
  null => role == Role.admin ? RxGate.hidden : RxGate.missing,
};

/// The one thing the counter has to do next with an order.
enum NextStep {
  check('Check prescription'),
  accept('Accept'),
  pack('Pack'),
  give('Give to rider'),

  /// Somebody else is at work: the customer, or the rider.
  wait('');

  const NextStep(this.label);

  final String label;

  static NextStep of(Order order, RxGate gate) => switch (order.status) {
    OrderStatus.placed => switch (gate) {
      RxGate.pending => check,
      RxGate.rejected || RxGate.missing => wait,
      RxGate.open || RxGate.hidden => accept,
    },
    OrderStatus.accepted => pack,
    OrderStatus.packed when order.rider == null => give,
    _ => wait,
  };
}

// ── What needs a person ─────────────────────────────────────────────────────

/// A rider and what is between them and the shop.
typedef RiderBook = ({AppUser rider, Money cash, Money owed, List<Order> carrying});

extension RiderBookReads on RiderBook {
  bool get onDuty => rider.rider?.online ?? false;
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
  for (final o in ref.watch(openOrdersProvider)) {
    if (o.rider case final rider?) (jobs[rider.id] ??= []).add(o);
  }
  final books = [
    for (final u in ref.rows(Col.users))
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

/// What waits for somebody at the counter, each list with the longest wait first.
typedef Waiting = ({
  List<Order> fresh,
  List<Prescription> rx,
  List<Order> pack,
  List<Order> bags,
  List<RiderBook> cash,
});

Waiting waitingAt(
  DateTime now, {
  required Iterable<Order> orders,
  required Iterable<Prescription> prescriptions,
  required Iterable<RiderBook> riders,
}) {
  List<Order> pick(bool Function(Order o) test, DateTime Function(Order o) since) =>
      [...orders.where(test)]..sort((a, b) => since(a).compareTo(since(b)));
  return (
    fresh: pick((o) => o.status == OrderStatus.placed, (o) => o.createdAt),
    rx: [...prescriptions.where((p) => p.status == RxStatus.pending)]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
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

// ── An item that is not there ───────────────────────────────────────────────

/// What taking an item off an order does to the bill.
typedef DropResult = ({
  /// The new total.
  Money total,

  /// What is left to pay at the door.
  Money payable,

  /// Goes back to the customer's wallet.
  Money back,

  /// Points that go back to the customer.
  int points,
});

/// Works out the bill without [line], the way the shop's rules will when it is taken off.
DropResult dropPreview(Order order, OrderLine line) {
  final old = order.bill;
  final subtotal = Money.sum([
    for (final l in order.lines)
      if (l.productId != line.productId) l.total,
  ]);
  final couponOff = Money.min(
    old.couponOff,
    old.couponPercent > 0 ? percentOf(subtotal, old.couponPercent) : subtotal,
  );
  final worth = old.pointsUsed == 0 ? 0 : old.pointsOff.minor ~/ old.pointsUsed;
  final points = worth == 0 ? 0 : math.min(old.pointsUsed, (subtotal - couponOff).minor ~/ worth);
  final total =
      subtotal -
      couponOff -
      Money(worth * points) +
      old.deliveryFee +
      old.expressFee +
      old.handlingFee +
      old.tip;
  final wallet = Money.min(old.walletUsed, total);
  final paid = order.payStatus == PayStatus.paid;
  return (
    total: total,
    payable: paid ? Money.zero : total - wallet,
    back: paid ? old.total - total : old.walletUsed - wallet,
    points: old.pointsUsed - points,
  );
}
