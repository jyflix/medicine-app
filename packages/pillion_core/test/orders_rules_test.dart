import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The small facts in rules.dart that orders, stock and the shop's hours depend on.
void main() {
  late World w;
  setUp(() => w = World());

  group('batches', () {
    test('can be sold all through the day printed on them, and not after', () {
      final b = StockBatch(batchNo: 'B', expiry: DateTime(2026, 6, 15), qty: 1);
      expect(b.expiredOn(DateTime(2026, 6, 14, 12)), isFalse);
      expect(b.expiredOn(DateTime(2026, 6, 15, 23, 59, 59)), isFalse);
      expect(b.expiredOn(DateTime(2026, 6, 16)), isTrue);
    });

    test('are about to expire only while they can still be sold', () {
      final b = StockBatch(batchNo: 'B', expiry: DateTime(2026, 7), qty: 1);
      expect(b.expiresWithin(DateTime(2026, 6, 15), 30), isTrue);
      expect(b.expiresWithin(DateTime(2026, 6, 15), 10), isFalse);
      expect(b.expiresWithin(DateTime(2026, 7, 2), 30), isFalse);
    });

    test('that expired do not count as stock', () {
      final p = w
          .product('para')
          .copyWith(
            batches: [
              StockBatch(batchNo: 'OLD', expiry: DateTime(2026, 6, 14), qty: 50),
              StockBatch(batchNo: 'LAST', expiry: DateTime(2026, 6, 15), qty: 3),
              StockBatch(batchNo: 'NEW', expiry: DateTime(2027), qty: 4),
            ],
          );
      expect(p.stockOn(DateTime(2026, 6, 15, 22)), 7);
      expect(p.stockOn(DateTime(2026, 6, 16)), 4);
      expect(p.stockOn(DateTime(2028)), 0);
    });
  });

  test('an order has room for fifty different products', () {
    final others = [
      for (var i = 0; i < maxProducts; i++)
        (product: w.product('para').copyWith(id: 'p$i', salt: 'Salt $i'), qty: 1),
    ];
    final (one, next) = (others.first.product, w.product('amox'));
    expect(next.roomBeside(others.skip(1)), next.maxPerOrder);
    expect((next.roomBeside(others), next.limitBeside(others)), (0, tooManyProducts));
    expect(one.roomBeside(others), one.maxPerOrder, reason: 'It is one of the fifty');
  });

  test('the discount badge is a whole percent that is never rounded up', () {
    Product at(num price, num mrp) =>
        w.product('para').copyWith(price: Money.of(price), mrp: Money.of(mrp));
    expect(at(40, 50).offPercent, 20);
    expect(at(71, 100).offPercent, 29); // 0.29 * 100 is 28.999999999999996
    expect(at(99.9, 100).offPercent, 0);
    expect(at(50, 50).offPercent, 0);
    expect(at(60, 50).offPercent, 0);
    expect(at(0, 0).offPercent, 0);
  });

  group('names', () {
    String initials(String name) => w.user('cust').copyWith(name: name).initials;

    test('shorten to initials without breaking any alphabet', () {
      expect(initials('Asha Rao'), 'AR');
      expect(initials('  asha   k  rao '), 'AR');
      expect(initials('Asha'), 'A');
      expect(initials('  '), '?');
      expect(initials('आशा राव'), 'आर');
      expect(initials('😀 Rao'), '😀R');
    });

    test('are shown to strangers without the surname', () {
      expect(publicName('Asha Rao'), 'Asha R.');
      expect(publicName(' asha  k rao '), 'asha R.');
      expect(publicName(' Asha '), 'Asha');
      expect(publicName('Asha 😀'), 'Asha 😀.');
      expect(publicName(''), '');
      expect(publicName(formerCustomer), formerCustomer);
    });
  });

  test('a coupon says what it does', () {
    w
      ..addCoupon('A', CouponKind.percent, value: 20, maxOff: Money.of(100))
      ..addCoupon('B', CouponKind.percent, value: 5)
      ..addCoupon('C', CouponKind.flat, value: 5000)
      ..addCoupon('D', CouponKind.freeDelivery);
    expect(
      [for (final c in 'ABCD'.split('')) w.coupon(c).headline],
      ['20% off up to ₹100', '5% off', '₹50 off', 'Free delivery'],
    );
  });

  group('opening hours', () {
    bool open(int from, int to, int hour, [int minute = 0, bool shutter = true]) => w.db.shop
        .copyWith(opensAt: from, closesAt: to, open: shutter)
        .openOn(DateTime(2026, 6, 15, hour, minute));

    test('start on the minute and end on the minute', () {
      expect(open(480, 1320, 7, 59), isFalse);
      expect(open(480, 1320, 8), isTrue);
      expect(open(480, 1320, 21, 59), isTrue);
      expect(open(480, 1320, 22), isFalse);
      expect(open(480, 1320, 12, 0, false), isFalse, reason: 'The shutter is down');
    });

    test('can run past midnight or all day', () {
      expect(open(1080, 120, 23), isTrue);
      expect(open(1080, 120, 1, 59), isTrue);
      expect(open(1080, 120, 2), isFalse);
      expect(open(1080, 120, 12), isFalse);
      for (var h = 0; h < 24; h++) {
        expect(open(0, 1440, h, 59), isTrue);
      }
    });
  });

  group('days off', () {
    // The 15th of June 2026 is a Monday.
    DateTime june(int day, [int hour = 0]) => DateTime(2026, 6, day, hour);
    ShopSettings shop({int from = 480, int to = 1320, List<DateTime> open = const []}) =>
        w.db.shop.copyWith(
          opensAt: from,
          closesAt: to,
          closedWeekdays: const [DateTime.sunday],
          closedDates: [june(22)],
          openDates: open,
        );

    test('come back every week, or once, and can be opened one by one', () {
      bool opens(int day) => shop(open: [june(28)]).opensOnDay(june(day, 12));
      expect(
        [
          for (var d = 20; d <= 29; d++)
            if (!opens(d)) d,
        ],
        [21, 22],
      );
    });

    test('keep the shop closed all day', () {
      expect(shop().openOn(june(20, 12)), isTrue);
      for (final hour in [0, 8, 12, 23]) {
        expect(shop().openOn(june(21, hour)), isFalse);
      }
      expect(shop(from: 0, to: 1440).openOn(june(21, 12)), isFalse);
    });

    test('begin when the night before has ended', () {
      final late = shop(from: 1080, to: 120);
      expect(late.openOn(june(21, 1)), isTrue, reason: 'Saturday evening is not over yet');
      expect(late.openOn(june(21, 20)), isFalse);
      expect(late.openOn(june(22, 1)), isFalse, reason: 'that would be the Sunday evening');
      expect(late.shopDayOf(june(22, 1)), june(21));
      expect(late.shopDayOf(june(22, 3)), june(22));
    });

    test('are left out when it says when it opens again', () {
      expect(shop().nextOpening(june(20, 7)), june(20, 8));
      expect(shop().nextOpening(june(20, 12)), isNull, reason: 'it is open by its hours');
      expect(shop().nextOpening(june(20, 22)), june(23, 8));
      expect(shop().nextOpening(june(21, 12)), june(23, 8));
      expect(shop(open: [june(21)]).nextOpening(june(21, 7)), june(21, 8));
      final never = w.db.shop.copyWith(closedWeekdays: const [1, 2, 3, 4, 5, 6, 7]);
      expect(never.nextOpening(june(20)), isNull);
      expect(slotsFrom(never, june(20)), isEmpty);
    });

    test('are left out of the days to choose from', () {
      Set<int> days(DateTime now) => {for (final s in slotsFrom(shop(), now)) s.start.day};
      expect(days(june(19, 10)), {19, 20, 23});
      expect(days(june(21, 10)), {23, 24, 25});
    });

    test('are only planned when nobody waits for an order on them', () async {
      final slot = slotsFrom(w.db.shop, w.time).last;
      final o = await w.orderAt(OrderStatus.placed, of: w.draft({'para': 1}, slot: slot));
      List<String> promised(DateTime day) => [
        for (final o in promisedFor(day, w.db.all(Col.orders))) o.id,
      ];
      expect(promised(slot.start), [o.id]);
      expect(promised(w.time), isEmpty);
      await w.as('cust').cancelOrder(o.id, 'Too late');
      expect(promised(slot.start), isEmpty);
    });
  });

  group('time slots', () {
    List<String> slots(DateTime now, {int from = 480, int to = 1320, int days = 3}) => [
      for (final s in slotsFrom(
        w.db.shop.copyWith(opensAt: from, closesAt: to),
        now,
        days: days,
      ))
        '${s.start.day} ${s.start.hour}-${s.end.hour}',
    ];

    test('are two hours long, inside opening hours and an hour away at least', () {
      expect(slots(DateTime(2026, 6, 15, 11), days: 1), [
        '15 12-14',
        '15 14-16',
        '15 16-18',
        '15 18-20',
        '15 20-22',
      ]);
      expect(slots(DateTime(2026, 6, 15, 11, 1), days: 1).first, '15 14-16');
      expect(slots(DateTime(2026, 6, 15, 7), days: 1).first, '15 8-10');
      expect(slots(DateTime(2026, 6, 15, 23), days: 1), isEmpty);
      expect(slots(DateTime(2026, 6, 15, 23)).first, '16 8-10');
      expect(slots(DateTime(2026, 6, 15, 11)), hasLength(5 + 7 + 7));
    });

    test('leave out a last window that would run past closing', () {
      expect(slots(DateTime(2026, 6, 15, 7), from: 600, to: 1020, days: 1), [
        '15 10-12',
        '15 12-14',
        '15 14-16',
      ]);
    });

    test('are offered by a shop that closes after midnight', () {
      final evening = slots(DateTime(2026, 6, 15, 12), from: 1080, to: 120, days: 1);
      expect(evening, ['15 18-20', '15 20-22', '15 22-0', '16 0-2']);
      // It is half past ten: the window after midnight still belongs to tonight.
      expect(slots(DateTime(2026, 6, 15, 22, 30), from: 1080, to: 120, days: 1), ['16 0-2']);
      // Past midnight, last night's hours are still running.
      expect(slots(DateTime(2026, 6, 16, 0, 10), from: 1200, to: 300, days: 1).first, '16 2-4');
    });

    test('cross the end of a month', () {
      expect(slots(DateTime(2026, 6, 30, 23)).first, '1 8-10');
    });
  });

  group('orders', () {
    test('ask for cash only while there is cash to collect', () async {
      final o = await w.orderAt(OrderStatus.placed);
      expect(o.cashToCollect, Money.of(110));
      expect(o.copyWith(payMethod: PayMethod.upi).cashToCollect, Money.zero);
      expect(o.copyWith(payStatus: PayStatus.paid).cashToCollect, Money.zero);
      expect(o.copyWith(status: OrderStatus.arrived).cashToCollect, Money.of(110));
      for (final over in [OrderStatus.cancelled, OrderStatus.returned, OrderStatus.delivered]) {
        expect(o.copyWith(status: over).cashToCollect, Money.zero, reason: over.name);
      }
    });

    test('only move to a status that can follow, and open ones never get stuck', () {
      for (final from in OrderStatus.values) {
        expect(nextStatuses[from], isNotNull);
        expect(nextStatuses[from]!.isEmpty, from.isDone, reason: from.name);
        expect(nextStatuses[from], isNot(contains(from)));
      }
      // Whatever happens, there is always a way to close an open order.
      for (final from in OrderStatus.values.where((s) => s.isOpen)) {
        expect(nextStatuses[from]!.any((s) => s.isFailed), isTrue, reason: from.name);
      }
    });

    test('describe themselves in a line', () async {
      final o = await w.orderAt(OrderStatus.placed, of: w.draft({'para': 2}));
      final line = o.lines.single;
      Order having(int n) => o.copyWith(
        lines: [for (var i = 0; i < n; i++) line.copyWith(productId: '$i', name: 'Item $i')],
      );
      expect(having(1).summary, 'Item 0');
      expect(having(2).summary, 'Item 0 and Item 1');
      expect(having(4).summary, 'Item 0, Item 1 and 2 more');
      expect(having(3).units, 6);
    });

    test('are quicker to reach when they are nearer', () {
      expect(etaMinutes(0), 12);
      expect(etaMinutes(2), 19);
      expect(etaMinutes(8), 40);
    });
  });

  test('a prescription can be used through its last day', () {
    final rx = Prescription(
      id: 'rx',
      userId: 'cust',
      customerName: 'Cust',
      patientName: 'Asha',
      photos: const [],
      status: RxStatus.approved,
      validUntil: DateTime(2026, 6, 15),
      createdAt: w.time,
    );
    expect(rx.usableOn(DateTime(2026, 6, 15, 23, 59)), isTrue);
    expect(rx.usableOn(DateTime(2026, 6, 16)), isFalse);
    expect(rx.copyWith(validUntil: () => null).usableOn(DateTime(2030)), isTrue);
    expect(rx.copyWith(status: RxStatus.pending).usableOn(w.time), isTrue);
    expect(rx.copyWith(status: RxStatus.rejected).usableOn(w.time), isFalse);
  });
}
