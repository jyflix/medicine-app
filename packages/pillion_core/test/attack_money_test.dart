import 'dart:convert';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Ways to get money, points or medicines out of the shop that should not be there.
void main() {
  late World w;
  setUp(() => w = World());

  /// A customer who signs up themselves, with somewhere to deliver to.
  Future<AppUser> join(String phone, {String code = ''}) async {
    final user = w.engine.signUp(
      SignUp(name: 'Vikram Shah', phone: phone, password: 'mango tree', referralCode: code),
    );
    final home = w.db.get(Col.addresses, 'home').copyWith(id: '', userId: user.id);
    await w.as(user.id).saveAddress(home);
    return user;
  }

  String homeOf(String userId) => w.db.all(Col.addresses).firstWhere((a) => a.userId == userId).id;

  /// Delivers one strip to [userId].
  Future<Order> firstOrder(String userId, {String? coupon}) => w.orderAt(
    OrderStatus.delivered,
    of: w.draft({'para': 1}, address: homeOf(userId), coupon: coupon),
    by: userId,
  );

  group('medicine that expired while its order waited', () {
    /// An express order for packs that are good until tonight.
    Future<Order> lastDay({OrderStatus at = OrderStatus.placed}) {
      w.addProduct('syrup', price: 90, mrp: 99, stock: 5, expiry: w.time);
      return w.orderAt(at, of: w.draft({'syrup': 1}));
    }

    test('is not packed the next morning', () async {
      final o = await lastDay();
      w.time = w.time.add(const Duration(days: 1));
      await expectLater(w.advance(o.id, OrderStatus.packed), throwsA(isA<AppFault>()));
      expect(w.order(o.id).status, isNot(OrderStatus.packed));
    });

    test('does not leave the shop when it was packed the day before', () async {
      final o = await lastDay(at: OrderStatus.packed);
      w.time = w.time.add(const Duration(days: 1));
      await expectLater(w.advance(o.id, OrderStatus.pickedUp), throwsA(isA<AppFault>()));
      expect(w.order(o.id).status, OrderStatus.packed);
    });
  });

  group('leaving and signing up again with the same number', () {
    test('does not earn the invite rewards a second time', () async {
      final asha = await join('9845000001');
      for (var i = 0; i < 3; i++) {
        final friend = await join('9845000002', code: asha.referralCode);
        await firstOrder(friend.id);
        await w.as(friend.id).deleteAccount('mango tree');
      }
      expect(w.wallet(asha.id), w.db.shop.referralReward);
    });

    test('does not make the next order a first order', () async {
      w.addCoupon('HELLO', CouponKind.flat, value: 3000, firstOrderOnly: true);
      final first = await join('9845000002');
      await firstOrder(first.id, coupon: 'HELLO');
      await w.as(first.id).deleteAccount('mango tree');
      final again = await join('9845000002');
      await w.refuses('coupon', () => firstOrder(again.id, coupon: 'HELLO'));
    });
  });

  test('invite rewards go back with the order that earned them', () async {
    w.db.put(Col.users, w.user('cust').copyWith(referredBy: () => 'other'));
    final o = await w.orderAt(OrderStatus.delivered);
    await w.as('help').refundOrder(o.id, o.bill.total, 'Broken');
    expect(w.wallet('cust') + w.wallet('other'), o.bill.total, reason: 'Nothing was bought');
  });

  test('points earned on a refunded order cannot be saved in another order', () async {
    w.setShop((s) => s.copyWith(pointsPer100: 5));
    final first = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 10}));
    expect(w.points('cust'), 20);
    final second = await w.as('cust').placeOrder(w.draft({'para': 5}, points: 20));
    await w.as('help').refundOrder(first.id, first.bill.total, 'Broken');
    await w.as('cust').cancelOrder(second.id, 'Changed my mind');
    expect(w.points('cust'), 0, reason: 'Nothing was bought');
  });

  test('one customer cannot take the whole shelf with orders nobody paid for', () async {
    w.addProduct('syrup', price: 90, mrp: 99, stock: 500);
    Future<void> takeAll() async {
      while (w.product('syrup').stockOn(w.time) > 0) {
        await w.as('cust').placeOrder(w.draft({'syrup': 10}));
      }
    }

    await w.refuses('too-many', takeAll);
  });

  test('a prescription cannot be turned down while its medicines are on the road', () async {
    final rx = await w.prescription();
    final o = await w.orderAt(OrderStatus.pickedUp, of: w.draft({'amox': 1}, rx: rx));
    final shop = w.as('shop1');
    Future<void> reject() => shop.reviewPrescription(rx, approve: false, note: 'Forged');
    await w.refuses('in-use', reject);
    await w.advance(o.id, OrderStatus.arrived);
    await w.refuses('in-use', reject);
    await shop.failDelivery(o.id, 'The prescription is not real');
    await reject();
    expect(w.db.get(Col.prescriptions, rx).status, RxStatus.rejected);
  });

  test('an old order does not lower the count of a new coupon with its code', () async {
    final boss = w.as('boss');
    Future<Coupon> rain() async {
      await boss.saveCoupon(
        Coupon(
          id: '',
          code: 'RAIN',
          title: 'Rain',
          kind: CouponKind.flat,
          value: 1000,
          startsAt: w.time,
          endsAt: DateTime(2026, 9),
        ),
      );
      return w.db.all(Col.coupons).single;
    }

    final old = await rain();
    final o = await w.as('cust').placeOrder(w.draft({'para': 1}, coupon: 'RAIN'));
    await boss.deleteCoupon(old.id);
    w.time = w.time.add(const Duration(minutes: 5));
    final next = await rain();
    final friend = await join('9845000002');
    final theirs = w.draft({'para': 1}, coupon: 'RAIN', address: homeOf(friend.id));
    await w.as(friend.id).placeOrder(theirs);
    await w.as('cust').cancelOrder(o.id, 'Changed my mind');
    expect(w.db.get(Col.coupons, next.id).used, 1);
  });

  test('balances on a phone stay right when somebody leaves long after', () async {
    w.db.put(Col.users, w.user('cust').copyWith(referredBy: () => 'other'));
    await w.orderAt(OrderStatus.delivered);
    w.time = w.time.add(const Duration(days: Engine.daysOnPhones + 50));
    const help = (id: 'help', role: Role.support);
    Delta wire(Delta d) => Delta.fromJson(asJson(jsonDecode(jsonEncode(d.toJson()))));
    final phone = Db()..apply(wire(w.engine.snapshot(help)));
    w.engine.changes.listen((touched) => phone.apply(wire(w.engine.delta(help, touched))));
    await w.as('cust').deleteAccount('secret1');
    expect(Money(balanceOf(phone, 'other', LedgerKind.wallet)), w.wallet('other'));
  });
}
