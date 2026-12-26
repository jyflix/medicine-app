import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Lets a crowd loose on the shop and checks after every step that nothing was lost, made
/// up or counted twice.
void main() {
  test('money, stock and points add up, whatever happens', () async {
    final done = <String, int>{};
    var change = 0;
    for (var story = 1; story <= _stories; story++) {
      final world = World(testMoney: true);
      final crowd = Crowd(world, story);
      final books = _Books(crowd);
      for (var i = 0; i < 2500; i++) {
        await crowd.step();
        books.check('step $i of story $story');
      }
      crowd.done.forEach((c, n) => done.update(c, (all) => all + n, ifAbsent: () => n));
      change += crowd.change.values.where((m) => m.isPositive).length;
      final saved = jsonEncode(world.db.toJson());
      expect(jsonEncode(Db.fromJson(asJson(jsonDecode(saved))).toJson()), saved);
    }
    // The stories only prove something when the commands really went through.
    for (final command in [
      'placeOrder',
      'acceptOrder',
      'setLinePacked',
      'dropLine',
      'offerInstead',
      'answerOffer',
      'packOrder',
      'reopenBag',
      'assignRider',
      'takeJob',
      'passJob',
      'atCounter',
      'pickUp',
      'arrive',
      'deliver',
      'failDelivery',
      'bagIsBack',
      'cancelOrder',
      'markPaid',
      'refundOrder',
      'counterSale',
      'adjustStock',
      'recallBatch',
      'swapBatch',
      'settleCash',
      'payRider',
      'settleRider',
      'savePurchase',
      'receiveStock',
    ]) {
      expect(done[command] ?? 0, greaterThan(_stories), reason: '$command hardly happened');
    }
    expect(change, greaterThan(_stories), reason: 'Riders nearly always had change');
  }, timeout: const Timeout(Duration(minutes: 3)));
}

const _stories = int.fromEnvironment('stories', defaultValue: 5);

/// An independent set of books, kept only from what can be seen after each change.
final class _Books {
  _Books(this.crowd) {
    for (final p in _db.all(Col.products)) {
      _opening[p.id] = _onShelf(p);
    }
    crowd.world.engine.changes.listen(_news.add);
  }

  final Crowd crowd;
  Db get _db => crowd.world.db;

  final _news = <Touched>[];
  final _opening = <String, int>{};
  final _orders = <String, Order>{};
  final _ledger = <String>{};

  /// Money that came from outside the app for each order, and the cash part at the door.
  final _paid = <String, Money>{}, _cash = <String, Money>{};

  static int _onShelf(Product p) => p.batches.fold(0, (t, b) => t + b.qty);

  void check(String when) {
    expect(_news.length, lessThanOrEqualTo(1), reason: 'One command, one announcement, $when');
    for (final touched in _news) {
      for (final id in touched[Col.ledger] ?? const <String>{}) {
        expect(_ledger.add(id), isTrue, reason: 'A ledger entry was rewritten, $when');
        expect(_db.get(Col.ledger, id).amount, isNot(0), reason: when);
      }
      for (final id in touched[Col.orders] ?? const <String>{}) {
        final order = _db.get(Col.orders, id);
        _moved(_orders[id], order, when);
        _orders[id] = order;
      }
      for (final id in {...?touched[Col.orders]}) {
        _settled(_db.get(Col.orders, id), when);
      }
    }
    if (_news.isEmpty) return;
    _news.clear();
    _wholeShop(when);
  }

  /// From one version of an order to the next.
  void _moved(Order? from, Order to, String when) {
    final why = '${to.number} ${from?.status.name} to ${to.status.name}, $when';
    if (from == null) {
      final first = switch (to.channel) {
        OrderChannel.app => const [OrderStatus.placed],
        OrderChannel.counter => const [OrderStatus.delivered],
        OrderChannel.phone => const [OrderStatus.accepted, OrderStatus.packed],
      };
      expect(first, contains(to.status), reason: why);
      expect(to.events, hasLength(to.isCounter ? 1 : to.status.index + 1), reason: why);
      expect(to.hasRecalled, isFalse, reason: 'Recalled packs: $why');
      final strict = to.lines.any((l) => l.schedule == Schedule.h1 || l.schedule == Schedule.x);
      expect(strict && !to.isCounter, isFalse, reason: why);
      if (strict) {
        expect([to.patientName, to.doctorName, to.doctorAddress], everyElement(isNotEmpty));
      }
    } else if (from.status == OrderStatus.packed && to.status == OrderStatus.accepted) {
      expect(to.events, hasLength(from.events.length - 1), reason: 'Opened again: $why');
      expect(to.allPacked, isTrue, reason: 'Opened again: $why');
    } else if (from.status != to.status) {
      if (to.isCounter) {
        expect((from.status, to.status), (OrderStatus.delivered, OrderStatus.cancelled));
        expect((to.refunded, to.payStatus), (to.bill.total, PayStatus.refunded), reason: why);
      } else {
        // Somebody at the shop may take the last two steps at once.
        final isAtOnce = from.status == OrderStatus.pickedUp && to.status == OrderStatus.delivered;
        final before = isAtOnce ? OrderStatus.arrived : from.status;
        expect(nextStatuses[before], contains(to.status), reason: why);
        expect(isAtOnce && !from.hasRecalled, isFalse, reason: why);
        expect(to.events, hasLength(from.events.length + (isAtOnce ? 2 : 1)), reason: why);
      }
      expect(to.events.last.status, to.status, reason: why);
      if (to.status == OrderStatus.accepted) {
        final need = crowd.world.rxNeed(from);
        expect(need, RxNeed.nothing, reason: 'Nobody found it on the prescription: $why');
      }
      if (to.status == OrderStatus.packed && to.needsRx) {
        final rx = _db.find(Col.prescriptions, to.prescriptionId);
        expect(to.byPhone ? to.checkedBy.isNotEmpty : rx?.status == RxStatus.approved, isTrue);
      }
      if (to.status case OrderStatus.packed || OrderStatus.pickedUp || OrderStatus.delivered) {
        // Only the shop can say that a customer has such a bag already.
        final byRider = _db.find(Col.users, to.events.last.byUserId)?.role == Role.rider;
        final isKnown = to.status == OrderStatus.delivered && !byRider;
        expect(to.hasRecalled && !isKnown, isFalse, reason: 'Recalled packs: $why');
      }
      if (to.status case OrderStatus.accepted || OrderStatus.packed) {
        for (final l in to.lines) {
          final list = _db.get(Col.products, l.productId).schedule;
          expect(list, isIn([Schedule.none, Schedule.h]), reason: '${l.name}: $why');
        }
      }
    } else {
      expect(to.events, hasLength(from.events.length), reason: why);
      if (from.comingBack != to.comingBack) expect(to.backAt, isNotNull, reason: why);
    }
    expect(to.comingBack, to.status == OrderStatus.returned && to.backAt == null, reason: why);
    if (to.offer case final asked?) {
      expect((to.status, to.hasAccount), (OrderStatus.accepted, true), reason: why);
      expect(to.lineOf(asked.productId)?.packed, isFalse, reason: 'It is there after all: $why');
      expect(to.lineOf(asked.insteadId), isNull, reason: why);
    }
    // Whatever changes from "to pay" to "paid" without the wallet came from outside.
    final wasDue = from == null || from.payStatus == PayStatus.due;
    if (wasDue && to.payStatus == PayStatus.paid) {
      final over = crowd.change[to.id] ?? Money.zero;
      _paid[to.id] = to.bill.payable + over;
      final atDoor = !to.isCounter && to.status == OrderStatus.delivered;
      if (atDoor && to.payMethod == PayMethod.cash) _cash[to.id] = to.bill.payable + over;
    }
    expect(from?.payStatus == PayStatus.refunded && to.payStatus != PayStatus.refunded, isFalse);
  }

  int _entries(Order o, LedgerKind kind, {String? user, bool Function(LedgerEntry e)? where}) => _db
      .all(Col.ledger)
      .where((e) => e.orderId == o.id && e.kind == kind)
      .where((e) => user == null || e.userId == user)
      .where(where ?? (_) => true)
      .fold(0, (t, e) => t + e.amount);

  /// The money, points and pay of one order as it stands.
  void _settled(Order o, String when) {
    final b = o.bill;
    final why = '${o.number} (${o.status.name}, ${o.payStatus.name}) $when';
    expect(b.subtotal, Money.sum(o.lines.map((l) => l.total)), reason: why);
    expect(b.mrpTotal, Money.sum(o.lines.map((l) => l.mrpValue)), reason: why);
    expect(b.total, partsOf(b), reason: why);
    expect(b.payable, b.payable.round(), reason: '$why cannot be paid in coins');
    for (final part in [
      b.subtotal,
      b.couponOff,
      b.pointsOff,
      b.deliveryFee,
      b.expressFee,
      b.handlingFee,
      b.tip,
      b.total,
      b.walletUsed,
      b.payable,
      b.gstIncluded,
      o.refunded,
      Money(b.pointsUsed),
    ]) {
      expect(part.isNegative, isFalse, reason: '$why ${b.toJson()}');
    }
    expect(b.couponOff + b.pointsOff <= b.subtotal, isTrue, reason: why);
    for (final l in o.lines) {
      expect(l.batches.fold(0, (t, u) => t + u.qty), l.qty, reason: '$why ${l.name}');
      expect(l.batches.every((u) => u.back >= 0 && u.back <= u.qty), isTrue, reason: why);
      final back = o.refunds
          .expand((r) => r.items)
          .where((i) => i.productId == l.productId)
          .fold(0, (t, i) => t + i.qty);
      expect(back, lessThanOrEqualTo(l.qty), reason: '$why ${l.name} went back too often');
    }
    Money back(bool Function(Refund r) which) =>
        Money.sum(o.refunds.where(which).map((r) => r.amount));
    expect(back((_) => true), o.refunded, reason: '$why does not say how money went back');
    final byHand = back((r) => r.how != RefundWay.wallet);
    if (o.customer.id.isEmpty) {
      expect(byHand, o.refunded, reason: '$why gave money to nobody');
      expect(_db.all(Col.ledger).where((e) => e.userId.isEmpty), isEmpty, reason: why);
    }

    // What the customer is really out of pocket: money from outside, less what the wallet
    // or a hand gave back. For a failed order that is nothing, and otherwise exactly the bill.
    final wallet = Money(_entries(o, LedgerKind.wallet));
    final spent = (_paid[o.id] ?? Money.zero) - wallet - byHand;
    expect(
      spent,
      o.status.isFailed
          ? Money.zero
          : o.payStatus == PayStatus.due
          ? b.walletUsed
          : b.total - o.refunded,
      reason: '$why has cost the customer the wrong amount',
    );
    bool earned(LedgerEntry e) => e.title.startsWith('Earned');
    final got = _entries(o, LedgerKind.points, where: earned);
    final used = _entries(o, LedgerKind.points, where: (e) => !earned(e));
    final isDone = o.isCounter || o.status == OrderStatus.delivered;
    if (isDone && o.payStatus == PayStatus.refunded) {
      // Nothing was bought in the end. Points that were earned on it go again, as far as
      // they have not been spent.
      expect(got + used, inInclusiveRange(0, got), reason: '$why points after a full refund');
    } else {
      expect(used, o.status.isFailed ? 0 : -b.pointsUsed, reason: '$why used the wrong points');
      expect(o.status == OrderStatus.delivered || got == 0, isTrue, reason: '$why earned early');
    }
    final pay = switch (o.status) {
      OrderStatus.delivered => o.riderPay + b.tip,
      OrderStatus.returned => o.riderPay,
      _ => Money.zero,
    };
    expect(Money(_entries(o, LedgerKind.earning)), pay, reason: '$why paid the rider wrongly');
    expect(Money(_entries(o, LedgerKind.earning, user: o.rider?.id)), pay, reason: why);
    final cash = _cash[o.id] ?? Money.zero;
    expect(Money(_entries(o, LedgerKind.cash)), cash, reason: '$why cash at the door');
  }

  void _wholeShop(String when) {
    final orders = _db.all(Col.orders).toList();
    final standing = orders.where((o) => !o.status.isFailed).toList();
    final out = orders.where((o) => o.isCounter || !o.status.isFailed || o.comingBack).toList();

    // Nobody is ever in debt.
    final balances = <(String, LedgerKind), int>{};
    for (final e in _db.all(Col.ledger)) {
      balances.update((e.userId, e.kind), (n) => n + e.amount, ifAbsent: () => e.amount);
    }
    balances.forEach((of, n) => expect(n, greaterThanOrEqualTo(0), reason: '$of $when'));

    // Every unit is on the shelf, in an order, or written off.
    for (final p in _db.all(Col.products)) {
      expect(p.batches.every((b) => b.qty >= 0), isTrue, reason: '${p.id} $when');
      final numbers = [for (final b in p.batches) b.batchNo];
      expect(numbers.toSet(), hasLength(numbers.length), reason: '${p.id} batches $when');
      int units(Iterable<Order> all) => all
          .expand((o) => o.lines.where((l) => l.productId == p.id))
          .expand((l) => l.batches)
          .fold(0, (t, b) => t + b.qty - b.back);
      // Packs that came back opened are gone for good, even if the sale was undone after that.
      expect(
        _onShelf(p) + units(out) + (crowd.missing[p.id] ?? 0),
        _opening[p.id]! + (crowd.shelf[p.id] ?? 0),
        reason: '${p.id} was lost or made up, $when',
      );
      expect(
        p.sold,
        units(orders.where((o) => o.isCounter || o.status == OrderStatus.delivered)),
        reason: '${p.id} sold, $when',
      );
    }

    // Every order knows which of its packs are recalled, and the shop hears of each that waits.
    for (final o in out.where((o) => !o.isCounter || !o.status.isFailed)) {
      for (final l in o.lines) {
        for (final b in l.batches) {
          final row = _db.get(Col.products, l.productId).batches.where((r) {
            return r.batchNo == b.batchNo;
          }).firstOrNull;
          if (row == null) continue;
          expect(b.recalled, row.recalled != null, reason: '${o.number} ${l.name} $when');
        }
      }
    }
    for (final n in _db.all(Col.notices)) {
      Order about() => _db.get(Col.orders, n.route.split('/').last);
      if (n.title.endsWith('recalled packs in it')) {
        final o = about();
        expect(o.status.isOpen && o.hasRecalled, isTrue, reason: '${n.title}, $when');
      }
      if (n.title.startsWith('Something else for ')) {
        expect(about().offer, isNotNull, reason: '${n.title}, $when');
      }
      // Whoever stands at the counter is told about for as long as they wait.
      if (n.title.endsWith(' is coming back') || n.title.endsWith(' is not back yet')) {
        expect(about().comingBack, isTrue, reason: '${n.title}, $when');
      }
      if (n.title.endsWith(' is here')) {
        final o = about();
        expect(o.rider != null && o.riderHereAt != null && !o.isOut, isTrue, reason: when);
        expect(n.body, contains(o.number), reason: when);
      }
    }
    for (final o in orders) {
      if (o.riderHereAt == null) continue;
      expect(o.rider, isNotNull, reason: when);
      expect(o.status, isIn([OrderStatus.accepted, OrderStatus.packed]), reason: when);
    }

    // A rider goes to one door after the other, in the order that everybody was told.
    final onTheRoad = <String, List<Order>>{};
    for (final o in orders.where((o) => o.isOut)) {
      (onTheRoad[o.rider!.id] ??= []).add(o);
    }
    for (final bags in onTheRoad.values) {
      DateTime? before;
      for (final o in stopsOf(bags)) {
        expect(o.stopsBefore, lessThan(bags.length), reason: when);
        if (o.status == OrderStatus.arrived) continue;
        expect(before?.isAfter(o.eta!) ?? false, isFalse, reason: '${o.number} too soon, $when');
        before = o.eta;
      }
    }

    for (final c in _db.all(Col.coupons)) {
      final uses = standing.where((o) => o.bill.couponCode == c.code);
      expect(c.used, uses.length, reason: '${c.code} $when');
      if (c.perUser == 0) continue;
      final each = <String, int>{};
      for (final o in uses) {
        each.update(o.customer.id, (n) => n + 1, ifAbsent: () => 1);
      }
      each.forEach((id, n) => expect(n, lessThanOrEqualTo(c.perUser), reason: '$id ${c.code}'));
    }

    final jobs = <String, int>{};
    for (final o in orders.where((o) => o.rider != null && o.status.isOpen)) {
      jobs.update(o.rider!.id, (n) => n + 1, ifAbsent: () => 1);
    }
    jobs.forEach((id, n) => expect(n, lessThanOrEqualTo(3), reason: '$id carries $n, $when'));

    for (final t in _db.all(Col.threads).where((t) => t.kind == ThreadKind.order)) {
      final o = _db.get(Col.orders, t.orderId!);
      final rider = o.status.isOpen ? o.rider?.id : null;
      expect(t.members, [o.customer.id, ?rider], reason: 'Chat about ${o.number}, $when');
    }

    final numbers = [for (final o in orders) int.parse(o.number.substring(2))];
    expect(numbers, [for (var n = 0; n < orders.length; n++) 1001 + n], reason: when);
  }
}
