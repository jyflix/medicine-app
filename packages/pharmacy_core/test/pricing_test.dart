import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final now = DateTime(2026, 6, 15, 11);
  late ShopSettings shop;
  late World w;

  setUp(() {
    w = World(at: now);
    shop = w.db.shop.copyWith(expressFee: Money.of(20), handlingFee: Money.of(5));
  });

  Product item(num price, {num? mrp, int gst = 12, String id = 'p'}) => w
      .product('para')
      .copyWith(id: id, price: Money.of(price), mrp: Money.of(mrp ?? price), gstPercent: gst);

  Coupon coupon(
    CouponKind kind, {
    int value = 0,
    Money? maxOff,
    Money minOrder = Money.zero,
    int perUser = 1,
    bool firstOrderOnly = false,
    bool active = true,
  }) => Coupon(
    id: 'c',
    code: 'CODE',
    title: 'Code',
    kind: kind,
    value: value,
    maxOff: maxOff,
    minOrder: minOrder,
    perUser: perUser,
    firstOrderOnly: firstOrderOnly,
    active: active,
    startsAt: DateTime(2026, 6),
    endsAt: DateTime(2026, 7),
  );

  Quote price(
    num goods, {
    int qty = 1,
    Coupon? coupon,
    int uses = 0,
    bool first = false,
    int points = 0,
    Money wallet = Money.zero,
    Money tip = Money.zero,
    SlotKind slot = SlotKind.express,
    DateTime? at,
  }) => quote(
    shop: shop,
    items: [(product: item(goods), qty: qty)],
    now: at ?? now,
    slot: slot,
    coupon: coupon,
    couponUses: uses,
    firstOrder: first,
    points: points,
    wallet: wallet,
    tip: tip,
  );

  /// What becomes of [items] when they are ordered.
  Order ordered(
    List<PricedItem> items, {
    Coupon? coupon,
    int points = 0,
    Money wallet = Money.zero,
    Money tip = Money.zero,
    PayStatus paid = PayStatus.due,
  }) => Order(
    id: 'ord_1',
    number: 'P-1001',
    customer: const Contact(id: 'cust', name: 'Meenakshi Iyer', phone: ''),
    lines: [
      for (final i in items)
        OrderLine(
          productId: i.product.id,
          name: i.product.name,
          pack: i.product.pack,
          form: i.product.form,
          colorA: 0,
          colorB: 0,
          qty: i.qty,
          price: i.product.price,
          mrp: i.product.mrp,
          gstPercent: i.product.gstPercent,
        ),
    ],
    bill: quote(
      shop: shop,
      items: items,
      now: now,
      coupon: coupon,
      points: points,
      wallet: wallet,
      tip: tip,
    ).bill,
    payMethod: PayMethod.cash,
    payStatus: paid,
    createdAt: now,
    updatedAt: now,
  );

  test('a plain basket is goods, delivery, express and handling', () {
    final bill = quote(
      shop: shop,
      items: [(product: item(40, mrp: 50), qty: 2), (product: item(120, mrp: 150), qty: 1)],
      now: now,
    ).bill;
    expect(bill.mrpTotal, Money.of(250));
    expect(bill.subtotal, Money.of(200));
    expect(bill.total, Money.of(200 + 30 + 20 + 5));
    expect(bill.payable, bill.total);
    expect(bill.saved, Money.of(50));
  });

  test('an empty basket costs nothing, whatever is ticked', () {
    final q = quote(
      shop: shop,
      items: const [],
      now: now,
      coupon: coupon(CouponKind.flat, value: 5000),
      points: 100,
      wallet: Money.of(100),
      tip: Money.of(50),
    );
    expect(q.bill.total, Money.zero);
    expect(q.bill.walletUsed, Money.zero);
    expect(q.bill.tip, Money.zero);
    expect(q.bill.gstIncluded, Money.zero);
    expect([q.maxPoints, q.pointsEarned, q.bill.pointsUsed], [0, 0, 0]);
    expect(q.toFreeDelivery, Money.zero);
  });

  group('coupons', () {
    test('take a percentage off the goods only', () {
      final bill = price(200, coupon: coupon(CouponKind.percent, value: 10)).bill;
      expect(bill.couponOff, Money.of(20));
      expect(bill.couponCode, 'CODE');
      expect(bill.total, Money.of(180 + 55));
    });

    test('round half a paisa up, on every amount', () {
      final five = coupon(CouponKind.percent, value: 5);
      expect(couponDiscount(five, const Money(10)), const Money(1)); // 0.5 paise
      expect(couponDiscount(five, const Money(9)), Money.zero); // 0.45 paise
      // 1.15 * 50 in fractions is 57.49999999999999, which would round the wrong way.
      expect(
        couponDiscount(coupon(CouponKind.percent, value: 50), const Money(115)),
        const Money(58),
      );
    });

    test('stop at the cap', () {
      final capped = coupon(CouponKind.percent, value: 50, maxOff: Money.of(75));
      expect(price(100, coupon: capped).bill.couponOff, Money.of(50));
      expect(price(150, coupon: capped).bill.couponOff, Money.of(75));
      expect(price(400, coupon: capped).bill.couponOff, Money.of(75));
    });

    test('never take off more than the goods cost', () {
      final fifty = coupon(CouponKind.flat, value: 5000);
      expect(price(80, coupon: fifty).bill.couponOff, Money.of(50));
      final small = price(30, coupon: fifty).bill;
      expect(small.couponOff, Money.of(30));
      expect(small.total, Money.of(55), reason: 'Delivery and fees are still charged');
      expect(
        price(30, coupon: coupon(CouponKind.percent, value: 100)).bill.couponOff,
        Money.of(30),
      );
    });

    test('with a broken value set by an admin never charge extra', () {
      for (final bad in [
        coupon(CouponKind.flat, value: -500),
        coupon(CouponKind.percent, value: -20),
        coupon(CouponKind.percent, value: 20, maxOff: Money.of(-5)),
      ]) {
        expect(price(100, coupon: bad).bill.couponOff, Money.zero);
      }
      expect(
        price(100, coupon: coupon(CouponKind.percent, value: 900)).bill.couponOff,
        Money.of(100),
      );
    });

    test('for free delivery take off the delivery fee and nothing else', () {
      final bill = price(100, coupon: coupon(CouponKind.freeDelivery)).bill;
      expect(bill.couponOff, Money.zero);
      expect(bill.deliveryFee, Money.zero);
      expect(bill.expressFee, Money.of(20));
      expect(bill.total, Money.of(125));
      // It counts as saved, like on the row with the code, and still does on the order.
      expect(price(100).bill.total - bill.total, Money.of(30));
      expect(bill.saved, Money.of(30));
      expect(Bill.fromJson(bill.toJson()).saved, Money.of(30));
      expect(price(500).bill.saved, Money.zero, reason: 'Free for everybody');
    });

    test('for free delivery are kept for later when delivery is already free', () {
      final free = coupon(CouponKind.freeDelivery);
      final q = price(500, coupon: free);
      expect(q.couponProblem, contains('already free'));
      expect(q.bill.couponCode, isNull, reason: 'The code must not count as used');
      shop = shop.copyWith(deliveryFee: Money.zero);
      expect(price(100, coupon: free).couponProblem, contains('already free'));
    });

    test('never make an order dearer by taking free delivery away', () {
      // Delivery is ₹30, and free from ₹500.
      final small = price(510, coupon: coupon(CouponKind.flat, value: 2500));
      expect(small.couponProblem, contains('cost you free delivery'));
      expect(small.bill.total, price(510).bill.total);
      expect(small.bill.couponCode, isNull, reason: 'The code must not count as used');
      final same = price(510, coupon: coupon(CouponKind.flat, value: 3000));
      expect(same.couponProblem, isNotNull, reason: 'It would be used up for nothing');
      final large = price(510, coupon: coupon(CouponKind.flat, value: 5000));
      expect(large.couponProblem, isNull);
      expect(price(510).bill.total - large.bill.total, Money.of(20));
      // Above the limit it stays free, and below it nobody had it.
      expect(price(530, coupon: coupon(CouponKind.flat, value: 2500)).couponProblem, isNull);
      expect(price(490, coupon: coupon(CouponKind.flat, value: 2500)).couponProblem, isNull);
      shop = shop.copyWith(deliveryFee: Money.zero);
      expect(price(510, coupon: coupon(CouponKind.flat, value: 2500)).couponProblem, isNull);
    });

    test('are kept for later when rounding eats up what they would save', () {
      // ₹30.30 off is more than the ₹30 for delivery, but both bills come to the same whole rupees.
      final six = coupon(CouponKind.percent, value: 6);
      shop = shop.copyWith(wholeBills: true);
      expect(price(505, coupon: six).couponProblem, contains('cost you free delivery'));
      shop = shop.copyWith(wholeBills: false);
      expect(price(505, coupon: six).couponProblem, isNull);
    });

    test('need the smallest order, to the paisa', () {
      final c = coupon(CouponKind.flat, value: 1000, minOrder: Money.of(200));
      expect(price(200, coupon: c).couponProblem, isNull);
      final short = price(199.99, coupon: c);
      expect(short.couponProblem, 'Add ₹0.01 more to use this code.');
      expect(short.bill.couponOff, Money.zero);
      expect(short.bill.couponCode, isNull);
    });

    test('can be used as often as the shop allows', () {
      final twice = coupon(CouponKind.flat, value: 1000, perUser: 2);
      expect(price(100, coupon: twice, uses: 1).couponProblem, isNull);
      expect(price(100, coupon: twice, uses: 2).couponProblem, contains('already used'));
      final always = coupon(CouponKind.flat, value: 1000, perUser: 0);
      expect(price(100, coupon: always, uses: 99).couponProblem, isNull);
    });

    test('for a first order need a first order', () {
      final c = coupon(CouponKind.flat, value: 1000, firstOrderOnly: true);
      expect(price(100, coupon: c, first: true).couponProblem, isNull);
      expect(price(100, coupon: c).couponProblem, contains('first order'));
    });

    test('work from the first moment to just before the last', () {
      final c = coupon(CouponKind.flat, value: 1000);
      String? on(DateTime at) => price(100, coupon: c, at: at).couponProblem;
      const tick = Duration(milliseconds: 1);
      expect(on(c.startsAt.subtract(tick)), contains('not active'));
      expect(on(c.startsAt), isNull);
      expect(on(c.endsAt.subtract(tick)), isNull);
      expect(on(c.endsAt), contains('expired'));
      expect(c.liveOn(c.startsAt), isTrue);
      expect(c.liveOn(c.endsAt), isFalse);
      final off = coupon(CouponKind.flat, value: 1000, active: false);
      expect(price(100, coupon: off).couponProblem, contains('not active'));
      expect(off.liveOn(now), isFalse);
    });
  });

  group('delivery', () {
    test('is free from the threshold on', () {
      expect(price(499.99).bill.deliveryFee, Money.of(30));
      expect(price(499.99).toFreeDelivery, const Money(1));
      expect(price(500).bill.deliveryFee, Money.zero);
      expect(price(500).toFreeDelivery, Money.zero);
    });

    test('looks at the goods after the coupon, not before', () {
      final ten = coupon(CouponKind.percent, value: 10);
      final q = price(520, coupon: ten);
      expect(q.bill.couponOff, Money.of(52));
      expect(q.bill.deliveryFee, Money.of(30));
      expect(q.toFreeDelivery, Money.of(32));
      expect(price(560, coupon: ten).bill.deliveryFee, Money.zero);
    });

    test('is not lost by paying with points', () {
      expect(price(500, points: 100).bill.deliveryFee, Money.zero);
    });

    test('costs extra for express only', () {
      expect(price(100).bill.expressFee, Money.of(20));
      expect(price(100, slot: SlotKind.scheduled).bill.expressFee, Money.zero);
      expect(price(1000).bill.expressFee, Money.of(20), reason: 'Free delivery is not free speed');
    });

    test('does not nudge towards free delivery when the shop never charges', () {
      shop = shop.copyWith(deliveryFee: Money.zero);
      expect(price(100).toFreeDelivery, Money.zero);
    });
  });

  group('points', () {
    test('pay for a fifth of the goods at most', () {
      final q = price(100, points: 500);
      expect(q.maxPoints, 20);
      expect(q.bill.pointsUsed, 20);
      expect(q.bill.pointsOff, Money.of(20));
      expect(price(100, points: 7).bill.pointsUsed, 7);
      expect(price(100, points: -7).bill.pointsUsed, 0);
    });

    test('count after the coupon and only in whole points', () {
      final half = coupon(CouponKind.percent, value: 50);
      expect(price(100, coupon: half, points: 500).bill.pointsUsed, 10);
      expect(price(104.99, points: 500).bill.pointsUsed, 20, reason: '₹20.998 buys 20 points');
      shop = shop.copyWith(pointValue: const Money(25));
      final q = price(100, points: 500);
      expect(q.bill.pointsUsed, 80);
      expect(q.bill.pointsOff, Money.of(20));
    });

    test('are off when the shop gives them no value', () {
      shop = shop.copyWith(pointValue: Money.zero);
      final q = price(100, points: 50);
      expect([q.maxPoints, q.bill.pointsUsed], [0, 0]);
      expect(q.bill.pointsOff, Money.zero);
    });

    test('are earned for each full hundred really paid for goods', () {
      expect(price(99.99).pointsEarned, 0);
      expect(price(100).pointsEarned, 2);
      expect(price(250).pointsEarned, 4);
      // ₹220 less 20 points is ₹200; the tip and the fees earn nothing.
      expect(price(220, points: 20, tip: Money.of(500)).pointsEarned, 4);
      expect(price(220, points: 21).pointsEarned, 2);
    });
  });

  group('wallet', () {
    test('pays part of the bill, then all of it, and never more', () {
      final part = price(100, wallet: Money.of(60)).bill;
      expect(part.walletUsed, Money.of(60));
      expect(part.payable, Money.of(95));
      final all = price(100, wallet: Money.of(5000)).bill;
      expect(all.walletUsed, Money.of(155));
      expect(all.payable, Money.zero);
    });

    test('that is somehow in debt is ignored', () {
      expect(price(100, wallet: Money.of(-40)).bill.walletUsed, Money.zero);
    });
  });

  group('whole amounts', () {
    setUp(() => shop = shop.copyWith(deliveryFee: Money.zero, handlingFee: Money.zero));

    test('come from rounding the bill, and it says by how much', () {
      (Money, Money) of(num goods) {
        final bill = price(goods, slot: SlotKind.scheduled).bill;
        return (bill.total, bill.roundOff);
      }

      expect(of(40), (Money.of(40), Money.zero));
      expect(of(40.49), (Money.of(40), -Money.of(0.49)));
      expect(of(40.5), (Money.of(41), Money.of(0.5)));
      expect(of(0.3), (Money.zero, -Money.of(0.3)));
    });

    test('change neither the goods nor the tax and the points on them', () {
      final q = price(111.6, slot: SlotKind.scheduled);
      shop = shop.copyWith(wholeBills: false);
      final exact = price(111.6, slot: SlotKind.scheduled);
      expect((q.bill.total, exact.bill.total), (Money.of(112), Money.of(111.6)));
      expect(exact.bill.roundOff, Money.zero);
      expect(q.bill.subtotal, exact.bill.subtotal);
      expect(q.bill.gstIncluded, exact.bill.gstIncluded);
      expect(q.pointsEarned, exact.pointsEarned);
    });

    test('are what the wallet pays too, so the rest can be counted out', () {
      (Money, Money) of(num wallet) {
        final bill = price(100.2, wallet: Money.of(wallet), slot: SlotKind.scheduled).bill;
        return (bill.walletUsed, bill.payable);
      }

      expect(of(40.75), (Money.of(40), Money.of(60)));
      expect(of(0.9), (Money.zero, Money.of(100)));
      expect(of(100), (Money.of(100), Money.zero));
      expect(of(100.2), (Money.of(100), Money.zero));
    });

    test('are usual for rupees, and other shops can choose them', () {
      expect(shop.wholeBills, isTrue);
      expect(shop.toJson(), isNot(contains('wholeBills')));
      final cents = shop.copyWith(currency: r'$');
      expect(cents.wholeBills, isFalse);
      expect(cents.toJson(), isNot(contains('wholeBills')));
      for (final chosen in [
        shop.copyWith(wholeBills: false),
        cents.copyWith(wholeBills: true),
        shop.copyWith(currency: r'$', wholeBills: true),
      ]) {
        final kept = chosen.copyWith(name: 'New name', currency: chosen.currency);
        expect(kept.wholeBills, chosen.wholeBills);
        expect(ShopSettings.fromJson(chosen.toJson()).wholeBills, chosen.wholeBills);
      }
    });

    test('stay whole for every mix, also when an item comes off', () {
      final random = Random(41);
      int paise(int most) => random.nextInt(most + 1);
      for (var i = 0; i < 3000; i++) {
        shop = shop.copyWith(
          deliveryFee: Money(paise(6000)),
          handlingFee: Money(paise(900)),
          pointValue: Money(1 + paise(200)),
          wholeBills: random.nextInt(4) > 0,
        );
        final percent = random.nextBool();
        final o = ordered(
          [
            for (var n = 0; n <= random.nextInt(4); n++)
              (product: item(paise(20000) / 100, id: 'p$n'), qty: 1 + random.nextInt(4)),
          ],
          coupon: random.nextInt(4) == 0
              ? null
              : coupon(
                  percent ? CouponKind.percent : CouponKind.flat,
                  value: percent ? random.nextInt(60) : paise(30000),
                ),
          points: random.nextInt(90),
          wallet: Money(random.nextBool() ? 0 : paise(60000)),
          tip: Money(random.nextBool() ? 0 : paise(5000)),
          paid: PayStatus.values[random.nextInt(2)],
        );
        // Bills from before the shop rounded them have to work as well.
        final later = shop.copyWith(wholeBills: true);
        for (final (settings, bill, before) in [
          (shop, o.bill, null),
          for (final l in o.lines) (later, billWithout(o, l.productId, shop: later).bill, o.bill),
        ]) {
          final why = 'basket $i: ${bill.toJson()}';
          expect(bill.total, partsOf(bill), reason: why);
          expect(bill.payable.isNegative || bill.walletUsed.isNegative, isFalse, reason: why);
          if (settings.wholeBills) {
            expect(bill.payable, bill.payable.round(), reason: why);
            expect(bill.total, bill.total.round(), reason: why);
            expect(bill.roundOff.minor.abs(), lessThan(before == null ? 51 : 100), reason: why);
          } else {
            expect(bill.roundOff, Money.zero, reason: why);
          }
          if (before == null) continue;
          expect(bill.total <= before.total, isTrue, reason: 'dearer than before, $why');
          expect(bill.walletUsed <= before.walletUsed, isTrue, reason: why);
        }
      }
    });
  });

  test('a tip is added in full, and a negative one is ignored', () {
    expect(price(100, tip: Money.of(25)).bill.total, Money.of(180));
    expect(price(100, tip: Money.of(-25)).bill.total, Money.of(155));
  });

  group('tax inside the price', () {
    test('is the part of the price that is tax', () {
      expect(gstInside([(total: Money.of(112), percent: 12)]), Money.of(12));
      expect(gstInside([(total: Money.of(105), percent: 5)]), Money.of(5));
      expect(gstInside([(total: Money.of(100), percent: 0)]), Money.zero);
      expect(gstInside(const []), Money.zero);
    });

    test('shrinks with a discount, spread by value over different rates', () {
      final lines = [(total: Money.of(112), percent: 12), (total: Money.of(105), percent: 5)];
      expect(gstInside(lines), Money.of(17));
      expect(gstInside(lines, off: Money.of(108.5)), Money.of(8.5));
      expect(gstInside(lines, off: Money.of(217)), Money.zero);
      expect(gstInside(lines, off: Money.of(999)), Money.zero);
    });

    test('does not include fees or the tip', () {
      expect(price(112, tip: Money.of(100)).bill.gstIncluded, Money.of(12));
    });
  });

  group('what was paid for one item', () {
    test('is its share of the goods after coupon and points', () {
      final zinc = (product: item(30.6, id: 'zinc'), qty: 1);
      final wipes = (product: item(50, id: 'wipes'), qty: 2);
      final care15 = coupon(CouponKind.percent, value: 15);
      final o = ordered([zinc, wipes], coupon: care15);
      expect([for (final l in o.lines) paidFor(o, l)], [Money.of(26.01), Money.of(85)]);
      final more = ordered([zinc, wipes], coupon: care15, points: 11);
      expect([for (final l in more.lines) paidFor(more, l)], [Money.of(23.43), Money.of(76.58)]);
      final plain = ordered([zinc, wipes]);
      expect([for (final l in plain.lines) paidFor(plain, l)], [Money.of(30.6), Money.of(100)]);
    });

    test('for some of its packs is their part of that', () {
      final o = ordered([
        (product: item(100), qty: 3),
      ], coupon: coupon(CouponKind.flat, value: 5000));
      final line = o.lines.single;
      expect(
        [
          for (final packs in [1, 2, 3, null]) paidFor(o, line, packs),
        ],
        [Money.of(83.33), Money.of(166.67), Money.of(250), Money.of(250)],
      );
    });

    test('is nothing for one that was a gift, or is not on the order', () {
      final gift = ordered([
        (product: item(40), qty: 1),
      ], coupon: coupon(CouponKind.flat, value: 5000));
      expect(paidFor(gift, gift.lines.single), Money.zero);
      final other = ordered([(product: item(40, id: 'other'), qty: 1)]);
      expect(paidFor(other, gift.lines.single), Money.zero);
    });
  });

  test('items and GST rates add up to what the goods cost, to the last paisa', () {
    final random = Random(3);
    for (var i = 0; i < 2000; i++) {
      final o = ordered(
        [
          for (var n = 0; n <= random.nextInt(6); n++)
            (
              product: item(
                (random.nextInt(90000) + 1) / 100,
                id: 'p$n',
                gst: const [0, 5, 12, 18][random.nextInt(4)],
              ),
              qty: 1 + random.nextInt(4),
            ),
        ],
        coupon: random.nextBool()
            ? coupon(CouponKind.flat, value: random.nextInt(9000))
            : coupon(CouponKind.percent, value: random.nextInt(60)),
        points: random.nextInt(80),
      );
      final bill = o.bill, goods = bill.subtotal - bill.couponOff - bill.pointsOff;
      final paid = [for (final l in o.lines) paidFor(o, l)];
      expect(Money.sum(paid), goods);
      for (final (n, l) in o.lines.indexed) {
        expect(paid[n].minor, closeTo(l.total.minor * goods.minor / bill.subtotal.minor, 1));
      }
      final rows = gstByRate(o);
      final central = Money.sum(rows.map((r) => r.cgst)),
          state = Money.sum(rows.map((r) => r.sgst));
      expect(central + state, bill.gstIncluded);
      expect(central + state + Money.sum(rows.map((r) => r.taxable)), goods);
      expect((central - state).minor.abs(), lessThan(2));
      for (final r in rows) {
        expect((r.cgst - r.sgst).minor.abs(), lessThan(2));
        final tax = r.taxable.minor * r.percent / 100;
        expect((r.cgst + r.sgst).minor, closeTo(tax, 1.6), reason: '$r');
      }
    }
    expect(gstByRate(ordered(const [])), isEmpty);
  });

  test('every bill adds up, on 20,000 random baskets', () {
    final random = Random(20261224);
    // The same sums done exactly, in whole numbers only.
    Money share(List<({int total, int percent})> lines, int off) {
      final gross = lines.fold(0, (t, l) => t + l.total);
      if (gross == 0) return Money.zero;
      var top = BigInt.zero, bottom = BigInt.one;
      for (final l in lines) {
        final n = BigInt.from(gross - off) * BigInt.from(l.total) * BigInt.from(l.percent);
        final d = BigInt.from(gross) * BigInt.from(100 + l.percent);
        top = top * d + n * bottom;
        bottom *= d;
      }
      return Money(((top * BigInt.two + bottom) ~/ (bottom * BigInt.two)).toInt());
    }

    int paise(int most) => random.nextInt(most + 1);
    for (var i = 0; i < 20000; i++) {
      final settings = shop.copyWith(
        deliveryFee: Money(paise(6000)),
        freeDeliveryAbove: Money(paise(80000)),
        expressFee: Money(paise(3000)),
        handlingFee: Money(paise(1000)),
        pointValue: Money(paise(200)),
        pointsPer100: random.nextInt(5),
        wholeBills: random.nextBool(),
      );
      final items = [
        for (var n = random.nextInt(6); n > 0; n--)
          (
            product: w
                .product('para')
                .copyWith(
                  price: Money(1 + paise(random.nextBool() ? 500 : 90000)),
                  mrp: Money(1 + paise(90000)),
                  gstPercent: const [0, 5, 12, 18][random.nextInt(4)],
                ),
            qty: 1 + random.nextInt(9),
          ),
      ];
      final kind = CouponKind.values[random.nextInt(3)];
      final code = random.nextInt(4) == 0
          ? null
          : coupon(
              kind,
              value: kind == CouponKind.percent ? random.nextInt(120) : paise(40000),
              maxOff: random.nextBool() ? null : Money(paise(20000)),
              minOrder: Money(random.nextBool() ? 0 : paise(50000)),
              perUser: random.nextInt(3),
              firstOrderOnly: random.nextInt(5) == 0,
            );
      final q = quote(
        shop: settings,
        items: items,
        now: now,
        slot: SlotKind.values[random.nextInt(2)],
        coupon: code,
        couponUses: random.nextInt(3),
        firstOrder: random.nextBool(),
        points: random.nextInt(400) - 20,
        wallet: Money(random.nextInt(100000) - 5000),
        tip: Money(random.nextInt(6000) - 500),
      );
      final b = q.bill;
      final why = 'basket $i: ${b.toJson()}';
      final lines = [
        for (final i in items)
          (total: i.product.price.minor * i.qty, percent: i.product.gstPercent),
      ];

      expect(b.subtotal.minor, lines.fold(0, (t, l) => t + l.total), reason: why);
      expect(b.total, partsOf(b), reason: why);
      final parts = {
        'mrpTotal': b.mrpTotal,
        'subtotal': b.subtotal,
        'couponOff': b.couponOff,
        'pointsOff': b.pointsOff,
        'deliveryFee': b.deliveryFee,
        'expressFee': b.expressFee,
        'handlingFee': b.handlingFee,
        'tip': b.tip,
        'total': b.total,
        'walletUsed': b.walletUsed,
        'payable': b.payable,
        'gstIncluded': b.gstIncluded,
        'toFreeDelivery': q.toFreeDelivery,
        'pointsUsed': Money(b.pointsUsed),
        'pointsEarned': Money(q.pointsEarned),
      };
      parts.forEach((what, part) => expect(part.isNegative, isFalse, reason: '$what in $why'));
      expect(b.couponOff + b.pointsOff <= b.subtotal, isTrue, reason: why);
      expect(b.pointsUsed <= q.maxPoints, isTrue, reason: why);
      expect(b.pointsOff, settings.pointValue * b.pointsUsed, reason: why);
      expect((b.subtotal - b.couponOff).minor >= b.pointsOff.minor * 5, isTrue, reason: why);
      expect(b.couponCode, q.couponProblem == null ? code?.code : null, reason: why);
      if (b.couponCode == null) expect(b.couponOff, Money.zero, reason: why);
      expect(
        b.gstIncluded,
        share(lines, (b.couponOff + b.pointsOff).minor),
        reason: 'exact tax for $why',
      );
      // Adding what the hint asks for really does make delivery free.
      if (q.toFreeDelivery.isPositive) {
        final more = w.product('para').copyWith(price: q.toFreeDelivery, mrp: q.toFreeDelivery);
        final next = quote(shop: settings, items: [...items, (product: more, qty: 1)], now: now);
        if (code == null) expect(next.bill.deliveryFee, Money.zero, reason: why);
      }
    }
  });

  test('buying more never lowers the subtotal, and points never raise the total', () {
    final random = Random(99);
    for (var i = 0; i < 5000; i++) {
      final goods = 1 + random.nextInt(900);
      final qty = 1 + random.nextInt(5);
      final less = price(goods, qty: qty).bill, more = price(goods, qty: qty + 1).bill;
      expect(more.subtotal > less.subtotal, isTrue);
      final points = random.nextInt(200);
      expect(price(goods, qty: qty, points: points).bill.total <= less.total, isTrue);
    }
  });
}
