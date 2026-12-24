import 'dart:async';
import 'dart:math';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  for (var seed = 1; seed <= 3; seed++) {
    test('phones that drop out and come back at random miss nothing, story $seed', () async {
      final crowd = await _Crowd.gather(seed);
      for (var month = 0; month < 4; month++) {
        if (month == 3) await crowd.loseSomebody();
        await Future.wait(crowd.everybody.map(crowd.keepBusy));
        await Future.wait(crowd.everybody.map(crowd.comeBack));
        await crowd.compare();
        crowd.server.pass(const Duration(days: 35));
      }
      expect(crowd.wentOn, greaterThan(50), reason: 'or this says nothing about it');
    });
  }
}

final class _Person {
  _Person(this.phone, this.live);

  final Phone phone;
  LivePhone live;

  Role get role => phone.session.role;
}

/// Everybody in the small shop, each with a phone that loses its connection now and then. They
/// do things all at once, and go by what they see on their own phones.
final class _Crowd {
  _Crowd._(this.server, int seed) : _random = Random(seed);

  static Future<_Crowd> gather(int seed) async {
    final server = await TestServer.start(
      fill: (books) {
        final db = books.db;
        final home = db.get(Col.addresses, 'home');
        db.put(Col.addresses, home.copyWith(id: 'home2', userId: 'other'));
        // With so many, it takes more than one go to tell a phone everything.
        final cust = db.get(Col.users, 'cust');
        for (var i = 0; i < 1500; i++) {
          db.put(Col.users, cust.copyWith(id: 'more$i', phone: '${8000000000 + i}'));
        }
      },
    );
    final crowd = _Crowd._(server, seed);
    final phones = [
      for (final who in phoneOf.keys) await server.phone(who),
      await server.phone('shop1'),
      await server.applicant(),
    ];
    for (final phone in phones) {
      crowd.everybody.add(_Person(phone, await phone.live()));
    }
    return crowd;
  }

  final TestServer server;
  final Random _random;
  final everybody = <_Person>[];

  /// How often a phone only got what had changed.
  int wentOn = 0;

  bool _chance(int percent) => _random.nextInt(100) < percent;
  T? _pick<T>(Iterable<T> from) =>
      from.isEmpty ? null : from.elementAt(_random.nextInt(from.length));

  Future<void> keepBusy(_Person p) async {
    for (var i = 0; i < 12; i++) {
      if (_chance(35)) await comeBack(p);
      server.pass(Duration(seconds: _random.nextInt(40)));
      try {
        await _do(p.phone, p.live.db);
      } on AppFault {
        // Refused, because others were quicker or their copy is old. That is part of life.
      }
    }
  }

  Future<void> comeBack(_Person p) async {
    final before = p.live..drop();
    await Future<void>.delayed(Duration(milliseconds: _random.nextInt(30)));
    p.live = await p.phone.live(before: before);
    if (_chance(30)) return; // It may drop again before it hears anything.
    final delta = asJson((await p.live.opening)['delta'] ?? const <String, Object?>{});
    if (!delta.containsKey('reset')) wentOn++;
  }

  /// Somebody deletes their account, and most of what is about them goes too.
  Future<void> loseSomebody() async {
    final other = everybody.firstWhere((p) => p.phone.id == 'other');
    final boss = everybody.firstWhere((p) => p.role == Role.admin).phone;
    for (final Order(:id, :status) in other.live.db.all(Col.orders).toList()) {
      if (!status.isOpen) continue;
      final isOut = status.index >= OrderStatus.pickedUp.index;
      await (isOut ? boss.failDelivery(id, 'No') : boss.cancelOrder(id, 'No'));
    }
    everybody.remove(other);
    for (final p in everybody) {
      if (_chance(50)) p.live.drop();
    }
    await other.phone.deleteAccount(secret);
  }

  /// Compares what is on each phone, now that all of them just came back, with what a new one
  /// gets.
  Future<void> compare() async {
    for (final _Person(:phone, :live, :role) in everybody) {
      await live.opening;
      final fresh = await phone.live();
      await fresh.opening;
      expect(sorted(_trimmed(live.db, role)), sorted(fresh.db), reason: phone.id);
      fresh.drop();
    }
  }

  /// What would be left of [db] on a phone that has just been loaded.
  Db _trimmed(Db db, Role role) {
    final first = FirstLoad(role, server.phonesFrom);
    final trimmed = Db();
    for (final col in Col.values) {
      db.all<Entity>(col).where(first.takes).forEach((row) => trimmed.put(col, row));
    }
    for (final entry in first.carriedForward) {
      trimmed.put(Col.ledger, entry);
    }
    return trimmed;
  }

  Future<void> _do(Phone me, Db db) => switch (me.session.role) {
    Role.customer => _shopFor(me, db),
    Role.shopkeeper => _serve(me, db),
    Role.rider => _ride(me, db),
    Role.admin => _chance(50) ? _serve(me, db) : _manage(me, db),
    Role.support => _help(me, db),
  };

  Future<void> _shopFor(Phone me, Db db) async {
    final order = _pick(db.all(Col.orders))?.id ?? '';
    final address = _pick(db.all(Col.addresses));
    switch (_random.nextInt(14)) {
      case < 6 when address != null:
        final draft = me.orderFor({'para': 1 + _random.nextInt(3)}).toJson();
        await me.call('placeOrder', {...draft, 'addressId': address.id});
      case 6:
        await me.cancelOrder(order, 'Changed my mind');
      case 7:
        await me.toggleFavourite(_pick(db.all(Col.products))?.id ?? '');
      case 8 when address != null:
        await me.saveAddress(address.copyWith(id: ''));
      case 9 when db.all(Col.addresses).length > 1:
        await me.deleteAddress(address!.id);
      case 10:
        final chat = await me.orderChat(order);
        await me.sendMessage(chat.id, text: 'Hello');
      case 11:
        await me.openTicket(subject: 'A question', text: 'Hello');
      case 12:
        await me.rateOrder(order, shopStars: 4, riderStars: 5);
      case 13:
        await me.reviewProduct('para', stars: 1 + _random.nextInt(5));
      default:
        await me.clearNotices();
    }
  }

  Future<void> _serve(Phone me, Db db) async {
    final order = _pick(db.all(Col.orders).where((o) => o.status.isOpen));
    final product = _pick(db.all(Col.products))?.id ?? '';
    switch (_random.nextInt(12)) {
      case < 7 when order != null:
        await switch (order.status) {
          OrderStatus.placed => _chance(85) ? me.prepare(order) : me.cancelOrder(order.id, 'No'),
          OrderStatus.packed when order.rider == null => me.assignRider(order.id, 'ride1'),
          _ => me.setShopNote(order.id, 'On its way'),
        };
      case 7:
        await me.setProductActive(product, _chance(60));
      case 8:
        await me.setShopOpen(_chance(90));
      case 9:
        const rider = 'ride1';
        await me.settleCash(rider, Money(balanceOf(db, rider, LedgerKind.cash)));
        await me.payRider(rider, Money(balanceOf(db, rider, LedgerKind.earning)));
      case 10:
        await me.clearNotices();
      default:
        final batch = StockBatch(batchNo: 'B1', expiry: DateTime(2027, 6, 30), qty: 30);
        await me.addStock(product, batch);
    }
  }

  Future<void> _ride(Phone me, Db db) async {
    final order = _pick(db.all(Col.orders).where((o) => o.status.isOpen));
    if (order == null) return me.setOnline(_chance(90));
    // Somebody at the counter or at the door reads out the code.
    String code(String? Function(Order) of) =>
        everybody
            .map((p) => p.live.db.find(Col.orders, order.id))
            .map((o) => o == null ? null : of(o))
            .nonNulls
            .firstOrNull ??
        '';
    await switch (order.status) {
      _ when order.rider?.id != me.id => me.takeJob(order.id),
      OrderStatus.packed when _chance(80) => me.pickUp(order.id, code((o) => o.pickupCode)),
      OrderStatus.packed => me.passJob(order.id),
      OrderStatus.pickedUp when _chance(60) => me.moveRider(
        GeoPoint(12.97 + _random.nextDouble() / 100, 77.64),
      ),
      OrderStatus.pickedUp => me.arrive(order.id),
      OrderStatus.arrived when _chance(90) => me.deliver(order.id, code((o) => o.deliveryCode)),
      _ => me.failDelivery(order.id, 'Nobody was home'),
    };
  }

  Future<void> _manage(Phone me, Db db) async {
    switch (_random.nextInt(8)) {
      case 0:
        final waiting = db.all(Col.users).where((u) => u.status == UserStatus.pending);
        await me.setUserStatus(_pick(waiting)?.id ?? '', UserStatus.active);
      case 1:
        final who = db.get(Col.users, _pick(['ride2', 'help'])!);
        final isBlocked = who.status == UserStatus.blocked;
        await me.setUserStatus(who.id, isBlocked ? UserStatus.active : UserStatus.blocked);
      case 2:
        await me.saveCoupon(
          Coupon(
            id: _pick(db.all(Col.coupons))?.id ?? '',
            code: 'TEN${_random.nextInt(9)}',
            title: 'Ten off',
            kind: CouponKind.flat,
            value: 1000,
            startsAt: server.time,
            endsAt: server.time.add(const Duration(days: 9)),
            active: _chance(60),
          ),
        );
      case 3:
        await me.deleteCoupon(_pick(db.all(Col.coupons))?.id ?? '');
      case 4:
        await me.setReviewHidden(_pick(db.all(Col.reviews))?.id ?? '', _chance(50));
      case 5:
        await me.broadcast(title: 'Hello', body: '', roles: {_pick(Role.values)!});
      default:
        await _help(me, db);
    }
  }

  Future<void> _help(Phone me, Db db) async {
    final order = _pick(db.all(Col.orders))?.id ?? '';
    final ticket = _pick(db.all(Col.threads))?.id ?? '';
    final customer = _pick(['cust', 'other'])!;
    await switch (_random.nextInt(4)) {
      0 => me.creditWallet(customer, Money.of(1 + _random.nextInt(9)), 'For Person $customer'),
      1 => me.refundOrder(order, Money.of(1 + _random.nextInt(9)), 'Sorry'),
      2 => me.updateTicket(ticket, status: _pick(TicketStatus.values)),
      _ => me.sendMessage(ticket, text: 'Hello'),
    };
  }
}
