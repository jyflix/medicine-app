import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/sales.dart';
import 'package:pharmacy/features/counter/report.dart';
import 'package:pharmacy/features/counter/widgets/report_panels.dart';
import 'package:pharmacy/features/staff/day_bar.dart';
import 'package:pharmacy/features/staff/day_calendar.dart';
import 'package:pharmacy/features/staff/month_bar.dart';
import 'package:pharmacy/features/staff/report_link.dart';
import 'package:pharmacy/features/staff/sales_figures.dart';
import 'package:pharmacy/features/staff/sales_parts.dart';
import 'package:pharmacy/features/staff/staircase.dart';
import 'package:pharmacy/features/staff/words.dart' show whole;
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

/// The demo pharmacy behind a line that can break. Counts what is asked.
final class _Line extends PharmacyServer {
  _Line(super.inner);

  final asked = <String>[];
  bool broken = false;

  @override
  Future<Object?> call(String method, [Json args = const {}]) {
    asked.add(method);
    return broken ? Future.error(const AppFault.offline()) : inner.call(method, args);
  }
}

Finder _named(Pattern label) => find.bySemanticsLabel(label);

/// What was handed to other apps, instead of opening them.
List<ShareParams> _catchShares() {
  final shared = <ShareParams>[], before = Share.sender;
  Share.sender = (params) async {
    shared.add(params);
    return const ShareResult('', ShareResultStatus.success);
  };
  addTearDown(() => Share.sender = before);
  return shared;
}

extension on TestApp {
  DateTime get now => container.read(clockProvider)();

  /// What was sold from [from] up to [to], as the pharmacy has it.
  List<Order> soldIn(DateTime from, DateTime to) => [
    for (final o in placedBetween(all.all(Col.orders), from, to))
      if (o.isSale) o,
  ];

  Map<String, StatTile> get tiles => {
    for (final t in tester.widgetList<StatTile>(find.byType(StatTile))) t.label: t,
  };

  /// The large number of the report, and what is said about the time before.
  Money get sales => tester
      .widget<RollingMoney>(
        find.descendant(of: find.byType(SalesCard), matching: find.byType(RollingMoney)).first,
      )
      .value;
  SalesTrend get trend => tester.widget(find.byType(SalesTrend));
  int get orders => (tiles['Orders']!.figure! as RollingNumber).value.toInt();
  LineChart get chart => tester.widget(find.byType(LineChart));

  Future<void> press(Finder what) async {
    for (var i = 0; i < 20 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -260));
      await settle(300);
    }
    final target = tester.element(what.first);
    if (Scrollable.maybeOf(target) != null) {
      Scrollable.ensureVisible(target, alignment: 0.5).ignore();
      await settle(200);
    }
    await tester.tap(what.first);
    await settle();
  }

  Future<void> say(String words) => press(find.text(words));
}

/// Lets the books begin earlier, with one bill on [day].
void Function(Db db) _sellsSince(DateTime day) => (db) {
  final o = db.all(Col.orders).firstWhere((o) => o.isCounter && o.isSale);
  final bill = o.copyWith(
    id: 'first',
    number: 'C-1',
    events: [OrderEvent(status: o.status, at: day)],
    createdAt: day,
    updatedAt: day,
  );
  db.put(Col.orders, bill);
  // Whoever rides for the pharmacy has been there since.
  for (final u in db.all(Col.users).where((u) => u.role == Role.rider).toList()) {
    if (day.isBefore(u.createdAt)) db.put(Col.users, u.copyWith(createdAt: day));
  }
};

void main() {
  Future<TestApp> reports(
    WidgetTester tester, {
    Role role = Role.shopkeeper,
    void Function(Db db)? prepare,
    DateTime? now,
  }) => startApp(tester, role: role, path: Paths.shopReports, prepare: prepare, now: now);

  Money sum(List<List<Object?>> table, String column) {
    final i = table.first.indexOf(column);
    return Money.sum(table.skip(1).map((row) => row[i]! as Money));
  }

  group('a report', () {
    final now = DateTime(2026, 6, 18, 11, 20);
    Order sold(DateTime at, {int rupees = 100, bool counter = true}) {
      final amount = Money(rupees * 100);
      return Order(
        id: '$at',
        number: 'C-${at.day}',
        channel: counter ? OrderChannel.counter : OrderChannel.app,
        customer: const Contact(id: '', name: '', phone: ''),
        lines: const [],
        bill: Bill(mrpTotal: amount, subtotal: amount, total: amount),
        payMethod: PayMethod.cash,
        payStatus: PayStatus.paid,
        status: OrderStatus.delivered,
        createdAt: at,
        updatedAt: at,
      );
    }

    Report over(int days, List<Order> orders, {DateTime? at}) =>
        Report.over(days, at ?? now, orders: orders, products: const [], categories: const []);
    Report month(DateTime month, List<Order> orders, {DateTime? at}) =>
        Report.month(month, at ?? now, orders: orders, products: const [], categories: const []);
    Report day(DateTime day, List<Order> orders, {DateTime? at}) =>
        Report.day(day, at ?? now, orders: orders, products: const [], categories: const []);

    test('compares only with days that the shop was there for', () {
      // The books begin in the middle of the thirty days before.
      final first = DateTime(2026, 11, 18, 9), later = DateTime(2027, 1, 2, 12);
      final young = over(30, [sold(later), sold(first)], at: later);
      expect(young.before, isNull);
      expect(young.steps.every((s) => s.before == null), isTrue);
      expect(young.comparesFrom, DateTime(2027, 1, 17));
      final then = DateTime(2027, 1, 17, 12);
      expect(over(30, [sold(then), sold(first)], at: then).before, isNotNull);
      final dayBefore = DateTime(2027, 1, 16, 12);
      expect(over(30, [sold(dayBefore), sold(first)], at: dayBefore).before, isNull);
      expect(over(7, const []).comparesFrom, isNull, reason: 'nothing was sold yet');
    });

    test('of a day is all of that day, beside the same weekday before', () {
      final books = [
        sold(DateTime(2026, 6, 11)),
        sold(DateTime(2026, 6, 10, 23, 59), rupees: 40),
        sold(DateTime(2026, 6, 10), rupees: 25),
        sold(DateTime(2026, 6, 9, 23, 59)),
        sold(DateTime(2026, 6, 3, 22), rupees: 30),
        sold(DateTime(2026, 6, 2, 22)),
      ];
      final wednesday = day(DateTime(2026, 6, 10), books);
      expect((wednesday.isDay, wednesday.runs, wednesday.days), (true, false, 1));
      expect(wednesday.sales.total, const Money(6500));
      expect(wednesday.sales.orders, 2);
      expect(wednesday.before!.total, const Money(3000), reason: 'all of the 3rd of June');
      expect(wednesday.byHour, hasLength(24));
      expect(
        Money.sum([for (final h in wednesday.byHour) h.app + h.counter]),
        wednesday.sales.total,
      );
      expect(wednesday.dayTable, hasLength(2));
      expect(wednesday.span, '2026-06-10');
      expect(wednesday.when(now), 'Wed, 10 Jun');
      expect(wednesday.then(now), 'Wed, 3 Jun');
      // Too early for a week before it.
      final first = day(DateTime(2026, 6, 3), books);
      expect(first.before, isNull);
      expect(first.comparesFrom, DateTime(2026, 6, 10));
    });

    test('of today stands beside the same hours of a week before', () {
      final today = day(DateTime(2026, 6, 18), [
        sold(DateTime(2026, 6, 18, 9)),
        sold(DateTime(2026, 6, 11, 11, 30), rupees: 500),
        sold(DateTime(2026, 6, 11, 11), rupees: 20),
        sold(DateTime(2026, 6), rupees: 1),
      ]);
      expect(today.runs, true);
      expect(today.sales.total, const Money(10000));
      expect(today.before!.total, const Money(2000), reason: 'it is twenty past eleven');
      expect(today.byHour.last.hour, lessThan(24));
      expect(today.then(now), 'last Thursday');
    });

    test('of a month that runs stands beside the same days of the one before', () {
      final june = month(DateTime(2026, 6), [
        sold(DateTime(2026, 6, 18, 11)),
        sold(DateTime(2026, 6, 1, 0, 1)),
        sold(DateTime(2026, 5, 31, 23), rupees: 7),
        sold(DateTime(2026, 5, 18, 11, 30), rupees: 50),
        sold(DateTime(2026, 5, 18, 11), rupees: 30),
        sold(DateTime(2026, 4, 2), rupees: 1),
      ]);
      expect(june.sales.orders, 2);
      expect(june.before!.total, const Money(3000), reason: 'up to this time of the 18th');
      expect(june.steps, hasLength(18));
      expect(june.span, '2026-06-01 to 2026-06-18');
    });

    test('of a month that is over has all of it, however long the one before was', () {
      final march = month(DateTime(2026, 3), [
        sold(DateTime(2026, 3, 31, 23, 59)),
        sold(DateTime(2026, 3), rupees: 20),
        sold(DateTime(2026, 2, 28, 20), rupees: 5),
        sold(DateTime(2026, 2, 2), rupees: 3),
        sold(DateTime(2026, 2, 1, 1), rupees: 3),
      ]);
      expect(march.sales.total, const Money(12000));
      expect(march.before!.total, const Money(1100));
      expect(march.steps, hasLength(31));
      expect(march.steps[27].before, const Money(500));
      expect(march.steps[28].before, isNull, reason: 'February has no 29th this year');
      expect(march.span, '2026-03');
      // On its last day the month before has been over for a day.
      final last = DateTime(2026, 3, 31, 12);
      expect(
        month(
          DateTime(2026, 3),
          march.bills + [sold(DateTime(2026, 2, 2))],
          at: last,
        ).before!.orders,
        1,
      );
    });

    test('compares months from the first whole one on', () {
      final first = DateTime(2026, 11, 18), books = [sold(DateTime(2026, 12, 5)), sold(first)];
      final december = month(DateTime(2026, 12), books, at: DateTime(2026, 12, 20));
      expect(december.before, isNull);
      expect(december.comparesFrom, DateTime(2027));
      // Closed for New Year, but the whole month was there.
      final january = month(DateTime(2027), [
        sold(DateTime(2027, 1, 20)),
        sold(DateTime(2027, 1, 3, 9)),
      ], at: DateTime(2027, 1, 25));
      expect(january.comparesFrom, DateTime(2027, 2));
    });

    test('adds up, however it is looked at', () {
      final demo = buildDemoWorld(now), db = demo.db;
      final week = Report.over(
        7,
        now,
        orders: db.all(Col.orders),
        products: db.all(Col.products),
        categories: db.all(Col.categories),
      );
      expect(Money.sum(week.steps.map((s) => s.sales)), week.sales.total);
      expect(Money.sum(week.payments.values), week.sales.total);
      expect(week.app.total + week.counter.total, week.sales.total);
      expect(week.hours.expand((d) => d).fold(0, (a, b) => a + b), week.sales.orders);

      // From the prices on the packs to the sales, and to the GST in them.
      final adding = week.adding;
      expect(adding.goods, Money.sum(week.categories.map((c) => c.total)));
      expect(
        adding.goods - adding.off + adding.fees + adding.rounded - adding.refunds,
        week.sales.total,
      );
      expect(adding.goods - adding.off, Money.sum(week.gst.map((g) => g.taxable + g.tax)));
      expect(adding.tips.isPositive, isTrue);
    });

    test('says what bringing the orders costs', () {
      final at = DateTime(2026, 6, 18, 9);
      Order trip(int n, {int fee = 0, int pay = 40, OrderStatus end = OrderStatus.delivered}) {
        final o = sold(at.add(Duration(minutes: n)), counter: false);
        return o.copyWith(
          bill: o.bill.copyWith(deliveryFee: Money(fee * 100), tip: const Money(5000)),
          riderPay: Money(pay * 100),
          status: end,
          events: [
            OrderEvent(status: OrderStatus.placed, at: at),
            OrderEvent(status: OrderStatus.pickedUp, at: at),
            OrderEvent(status: end, at: at),
          ],
        );
      }

      expect(over(7, [sold(at)]).delivery, isNull, reason: 'nothing was brought to anybody');
      final cost = over(7, [
        trip(1, fee: 25),
        trip(2),
        // Nobody was at home. The customer has the money back, the rider went there all the same.
        trip(3, fee: 25, end: OrderStatus.returned),
        sold(at),
      ]).delivery!;
      expect(cost, (
        fromCustomers: const Money(2500),
        toRiders: const Money(12000),
        trips: 3,
        free: 1,
      ));
    });
  });

  group('the page', () {
    testWidgets('shows 7 and 30 days beside as many before them', (tester) async {
      final app = await reports(tester, prepare: _sellsSince(DateTime(2026, 4, 1, 10)));
      for (final days in [7, 30]) {
        await app.say('$days days');
        final today = dayOf(app.now);
        final sold = app.soldIn(daysAfter(today, 1 - days), daysAfter(today, 1));
        expect(app.sales, Money.sum(sold.map((o) => o.sale)), reason: '$days days');
        expect(app.orders, sold.length);
        expect(app.trend.before, isNotNull);
        expect(find.text('vs previous $days days'), findsOne);
        expect(app.chart.points, hasLength(days));
        expect(app.chart.before, hasLength(days));
        expect(find.byType(MonthBar), findsNothing);
        expect(find.byType(DayBar), findsNothing);
      }
    });

    testWidgets('shows a day of the calendar', (tester) async {
      final app = await reports(tester);
      await app.say('Day');
      expect(find.text('Today'), findsOne);
      expect(find.text('vs last Thursday'), findsOne);
      await app.say('Today');
      await app.press(find.descendant(of: find.byType(SalesMonth), matching: find.text('10')));
      final day = DateTime(2026, 6, 10), sold = app.soldIn(day, DateTime(2026, 6, 11));
      expect(sold, isNotEmpty);
      expect(app.sales, Money.sum(sold.map((o) => o.sale)));
      expect(app.orders, sold.length);
      expect(find.text('vs Wed, 3 Jun'), findsOne);
      final week = app.soldIn(DateTime(2026, 6, 3), DateTime(2026, 6, 4));
      expect(app.trend.before, Money.sum(week.map((o) => o.sale)));
      expect(find.text('vs ${week.length}'), findsOne);
      final bars = tester.widget<BarChart>(find.byType(BarChart)).points;
      expect(bars, hasLength(24));
      for (final (hour, bar) in bars.indexed) {
        final then = sold.where((o) => o.createdAt.hour == hour);
        expect(bar.total, Money.sum(then.map((o) => o.sale)).minor, reason: '$hour');
      }

      // One day further by the arrow, and today again with a single tap.
      await app.press(find.byWidgetPredicate((w) => w is RoundButton && w.label == 'Thu, 11 Jun'));
      expect(app.orders, app.soldIn(DateTime(2026, 6, 11), DateTime(2026, 6, 12)).length);
      await app.press(find.widgetWithText(CapsuleButton, 'Today'));
      expect(app.orders, app.soldIn(DateTime(2026, 6, 18), DateTime(2026, 6, 19)).length);
      expect(find.widgetWithText(CapsuleButton, 'Today'), findsNothing);
    });

    testWidgets('opens on what the page before was about', (tester) async {
      final app = await reports(tester);
      for (final (path, words) in [
        (reportPath(day: DateTime(2026, 6, 10)), 'Wed, 10 Jun'),
        (reportPath(days: 30), '20 May to 18 Jun'),
        (reportPath(), '12 Jun to 18 Jun'),
        // Somebody typed it.
        ('${Paths.shopReports}?day=soon&days=5', '12 Jun to 18 Jun'),
      ]) {
        await app.go(Paths.shopHome);
        await app.push(path);
        expect(find.text(words), findsOne, reason: path);
      }
    });

    testWidgets('says from when on it can compare', (tester) async {
      final app = await reports(tester);
      expect(find.text('12 Jun to 18 Jun'), findsOne);
      await app.say('30 days');
      expect(find.text('20 May to 18 Jun'), findsOne);
      expect(find.text('Comparison from 3 Jul'), findsOne);
      expect(find.byType(SalesTrend), findsNothing);
      expect(app.chart.before, isNull);
      await app.say('Month');
      expect(find.text('Comparison from Jul 2026'), findsOne);
    });

    testWidgets('shows a month of the calendar beside the one before', (tester) async {
      final app = await reports(tester, prepare: _sellsSince(DateTime(2026, 4, 1, 10)));
      await app.say('Month');
      expect(find.text('Jun 2026'), findsWidgets);
      final june = app.soldIn(DateTime(2026, 6), DateTime(2026, 6, 19));
      expect(app.orders, june.length);
      expect(app.chart.points, hasLength(18), reason: 'the days that have begun');
      expect(app.chart.before, hasLength(18));
      expect(app.chart.series, ('Jun 2026', '1 to 18 May'));
      expect(find.text('vs 1 to 18 May'), findsOne);
      expect(_named('Jul 2026'), findsNothing);

      await tester.tap(_named('May 2026'));
      await app.settle();
      final may = app.soldIn(DateTime(2026, 5), DateTime(2026, 6));
      expect(app.sales, Money.sum(may.map((o) => o.sale)));
      expect(app.chart.points, hasLength(31));
      expect(app.chart.before, hasLength(30), reason: 'April has no 31st');
      expect(find.text('vs Apr 2026'), findsOne);
    });

    testWidgets('begins with the month that has just ended', (tester) async {
      final app = await reports(tester, now: DateTime(2026, 7, 3, 10));
      await app.say('Month');
      expect(find.text('Jun 2026'), findsWidgets);
      await tester.tap(_named('Jul 2026'));
      await app.settle();
      expect(find.text('Jul 2026'), findsWidgets);
      expect(_named('Aug 2026'), findsNothing);
    });

    testWidgets('fetches what phones no longer carry, and says when that fails', (tester) async {
      final app = await reports(tester, prepare: _sellsSince(DateTime(2025, 12, 31, 20)));
      final line = await app.connectTo(_Line.new, Role.shopkeeper);
      await app.go(Paths.shopHome);
      await app.push(Paths.shopReports);
      await app.say('Month');
      expect(line.asked, isNot(contains('pastOrders')), reason: 'all of it is on the phone');
      for (final month in ['May 2026', 'Apr 2026', 'Mar 2026', 'Feb 2026']) {
        await tester.tap(_named(month));
        await app.settle();
      }
      expect(line.asked, contains('pastOrders'));
      expect(find.text('No sales'), findsOne);

      line.broken = true;
      await tester.tap(_named('Jan 2026'));
      await app.settle();
      expect(find.text('No connection'), findsOne);
      expect(find.byType(StatTile), findsNothing);
      line.broken = false;
      await app.say('Try again');
      expect(find.text('No sales'), findsOne);
      await tester.tap(_named('Dec 2025'));
      await app.settle();
      expect(app.orders, 1);
    });

    testWidgets('is shared as tables that add up', (tester) async {
      // One of the bills was paid back in full, and that included a tip. Another was undone.
      final app = await reports(
        tester,
        prepare: (db) {
          final bills = db.all(Col.orders).where((o) => o.isSale).toList();
          final o = bills.lastWhere((o) => o.bill.tip.isPositive);
          db.put(Col.orders, o.copyWith(refunded: o.bill.total, payStatus: PayStatus.refunded));
          final sale = bills.lastWhere((o) => o.isCounter);
          db.put(Col.orders, sale.copyWith(status: OrderStatus.cancelled));
        },
      );
      await app.say('Month');
      final shared = _catchShares();
      final report = app.container
          .read(reportProvider((day: null, days: null, month: DateTime(2026, 6))))
          .requireValue;
      await tester.tap(_named('Export'));
      await app.settle();
      for (final title in ['Daily sales', 'Products', 'Bills', 'GST by rate']) {
        await tester.tap(find.text(title).last);
        await app.settle();
      }
      expect(shared, hasLength(4));
      expect(shared.first.fileNameOverrides, ['Daily sales 2026-06-01 to 2026-06-18.csv']);
      expect(report.dayTable, hasLength(1 + 18));
      expect(sum(report.dayTable, 'Total'), report.sales.total);
      final bills = report.billTable;
      expect(sum(bills, 'Sales'), report.sales.total);
      expect(sum(bills, 'GST'), sum(report.gstTable, 'GST'));

      // Every number is there, also of the bills that came to nothing.
      final all = placedBetween(app.all.all(Col.orders), DateTime(2026, 6), app.now);
      expect({for (final row in bills.skip(1)) row[1]}, {for (final o in all) o.number});
      final status = bills.first.indexOf('Status');
      final undone = bills.firstWhere((row) => row[status] == 'Sale undone');
      expect(undone.whereType<Money>().every((m) => m.isZero), isTrue);
      expect(bills.where((row) => row[status] == 'Refunded'), hasLength(1));

      // Every row has a cell under each heading.
      for (final table in [report.dayTable, report.medicineTable, bills, report.gstTable]) {
        expect({for (final row in table) row.length}, hasLength(1));
      }
      // Names of customers stay in the app.
      final text = utf8.decode(await shared[2].files!.single.readAsBytes());
      expect(text, isNot(contains('Gurpreet')));
    });

    testWidgets('explains how the sales add up', (tester) async {
      final app = await reports(
        tester,
        prepare: (db) {
          final o = db
              .all(Col.orders)
              .lastWhere((o) => o.status == OrderStatus.delivered && !o.isCounter);
          db.put(Col.orders, o.copyWith(refunded: const Money(1000)));
        },
      );
      final sales = app.sales;
      await app.say('Breakdown');
      final stairs = tester.widget<Staircase>(find.byType(Staircase)).steps;
      expect(
        [for (final s in stairs) s.label],
        ['Products', 'Discounts', 'Fees', 'Round off', 'Refunds', 'Sales'],
      );
      final week = app.soldIn(daysAfter(dayOf(app.now), -6), app.now);
      final back = Money.sum(week.map((o) => o.refunded));
      expect(back, greaterThanOrEqualTo(const Money(1000)));
      expect(stairs.singleWhere((s) => s.label == 'Refunds').amount, -back);
      expect(stairs.last.amount, sales);
      final steps = stairs.sublist(0, stairs.length - 1).map((s) => s.amount);
      expect(Money.sum(steps), sales, reason: 'each step begins where the last one ended');
      final tips = Money.sum(week.where((o) => o.isSale).map((o) => o.bill.tip));
      final row = find.widgetWithText(PanelRow, 'Rider tips, not in sales');
      expect(find.descendant(of: row, matching: find.text('$tips')), findsOne);
    });

    testWidgets('tells the profit, as far as buying prices are known', (tester) async {
      final app = await reports(tester);
      Earned earned(DateTime from, DateTime to) =>
          earnedOn(placedBetween(app.all.all(Col.orders), from, to));
      await app.say('Month');
      final june = earned(DateTime(2026, 6), DateTime(2026, 6, 19));
      final profit = app.tiles['Profit']!;
      expect((profit.figure! as RollingMoney).value, whole(june.sales - june.cost));
      // In the first weeks nobody wrote them down.
      await tester.tap(_named('May 2026'));
      await app.settle();
      final may = earned(DateTime(2026, 5), DateTime(2026, 6));
      expect(may.known, inExclusiveRange(0, may.orders));
      expect(app.tiles['Profit']!.note, 'From ${may.known} of ${may.orders} orders');
    });

    testWidgets('says nothing about buying prices when they are all known', (tester) async {
      final app = await reports(
        tester,
        prepare: (db) {
          final bought = {
            for (final o in db.all(Col.orders))
              if (earnedOn([o]).known == 1) o.id,
          };
          for (final o in db.all(Col.orders).toList()) {
            if (o.status == OrderStatus.delivered && !bought.contains(o.id)) {
              db.remove(Col.orders, o.id);
            }
          }
        },
      );
      await app.say('Month');
      expect(app.tiles['Profit']!.note, isNull);
    });

    testWidgets('does not speak of a profit without a buying price', (tester) async {
      final app = await reports(
        tester,
        prepare: (db) {
          for (final o in db.all(Col.orders).toList()) {
            final bare = [
              for (final l in o.lines)
                l.copyWith(batches: [for (final b in l.batches) b.copyWith(cost: () => null)]),
            ];
            db.put(Col.orders, o.copyWith(lines: bare));
          }
        },
      );
      expect(app.tiles.keys, ['Orders', 'Average order']);
    });

    testWidgets('leads to the register, and unfolds more best sellers', (tester) async {
      final app = await reports(tester);
      final few = find.byType(MedicineArt).evaluate().length;
      await app.press(find.textContaining(RegExp(r'^Show \d+ more$')));
      expect(find.byType(MedicineArt).evaluate().length, greaterThan(few));
      await app.say('Prescription register');
      expect(app.path, Paths.rxRegister);
    });

    testWidgets('tells the owner what delivery costs, and nobody else', (tester) async {
      final app = await reports(tester, role: Role.admin);
      await app.press(find.text('Delivery prices'));
      expect(app.path, '${Paths.adminSettings}?open=delivery');
      app.router.pop();
      await app.settle();
      final cost = tester.widget<DeliveryPanel>(find.byType(DeliveryPanel)).cost;
      expect(cost.trips, greaterThan(0));
      final each = whole(Money(((cost.toRiders - cost.fromCustomers).minor / cost.trips).round()));
      expect(find.widgetWithText(PanelRow, 'Cost per delivery'), findsOne);
      expect(find.text('$each'), findsOne);
    });

    testWidgets('leaves the costs out for a shopkeeper', (tester) async {
      final app = await reports(tester);
      await app.press(find.textContaining('Prescription register'));
      app.router.pop();
      await app.settle();
      expect(find.byType(DeliveryPanel, skipOffstage: false), findsNothing);
    });

    testWidgets('is calm in a shop that has sold nothing yet', (tester) async {
      final app = await reports(
        tester,
        prepare: (db) {
          for (final o in db.all(Col.orders).toList()) {
            db.remove(Col.orders, o.id);
          }
        },
      );
      for (final span in ['7 days', 'Day', 'Month']) {
        await app.say(span);
        expect(find.text('No sales'), findsOne, reason: span);
        expect(find.textContaining('Comparison'), findsNothing);
      }
    });
  });
}
