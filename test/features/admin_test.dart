import 'dart:math';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/admin/widgets/activity.dart';
import 'package:pharmacy/features/admin/widgets/log_entry.dart';
import 'package:pharmacy/features/admin/widgets/needs.dart';
import 'package:pharmacy/features/admin/widgets/needs_panel.dart';
import 'package:pharmacy/features/admin/widgets/new_password.dart';
import 'package:pharmacy/features/admin/widgets/order_views.dart';
import 'package:pharmacy/features/admin/widgets/person_access.dart';
import 'package:pharmacy/features/admin/widgets/sales_panels.dart';
import 'package:pharmacy/features/common/ledger.dart';
import 'package:pharmacy/features/common/order_parts.dart';
import 'package:pharmacy/features/common/sales.dart';
import 'package:pharmacy/features/counter/widgets/report_panels.dart';
import 'package:pharmacy/features/staff/day_calendar.dart';
import 'package:pharmacy/features/staff/figures.dart';
import 'package:pharmacy/features/staff/people_facts.dart';
import 'package:pharmacy/features/staff/people_views.dart';
import 'package:pharmacy/features/staff/refunds.dart';
import 'package:pharmacy/features/staff/report_link.dart';
import 'package:pharmacy/features/staff/sales_figures.dart' show daysAfter;
import 'package:pharmacy/features/staff/unpack_bag.dart';
import 'package:pharmacy/features/staff/words.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

// ── Made-up records for the figures ─────────────────────────────────────────

/// The moment the tests of the figures look from: a Thursday, late in the morning.
final now = DateTime(2026, 6, 18, 11, 20);

DateTime ago(int days, [int hour = 10, int minute = 0]) =>
    DateTime(2026, 6, 18 - days, hour, minute);

Money rs(num rupees) => Money((rupees * 100).round());

const kiran = Contact(id: 'usr_kiran', name: 'Kiran Rao', phone: '5550000007');

OrderLine line(String name, {int qty = 1, int price = 100}) => OrderLine(
  productId: name.toLowerCase(),
  name: name,
  pack: 'Strip of 10',
  form: DosageForm.values.first,
  colorA: 0,
  colorB: 0,
  qty: qty,
  price: rs(price),
  mrp: rs(price),
);

var _made = 0;

/// An order over [rupees], placed [at]. [steps] are the minutes until it got so far.
Order order(
  DateTime at, {
  num rupees = 100,
  num tip = 0,
  num refunded = 0,
  bool counter = false,
  OrderStatus status = OrderStatus.delivered,
  PayStatus pay = PayStatus.paid,
  int? promised,
  SlotKind slot = SlotKind.express,
  Map<OrderStatus, int> steps = const {},
  List<OrderLine>? lines,
  OrderRating? rating,
  Contact? rider,
  Contact customer = const Contact(id: 'usr_zoya', name: 'Zoya Khan', phone: '55500 00013'),
}) {
  final id = '${++_made}';
  return Order(
    id: id,
    number: 'P-$id',
    channel: counter ? OrderChannel.counter : OrderChannel.app,
    customer: customer,
    lines: lines ?? [line('Vitamin C')],
    bill: Bill(mrpTotal: rs(rupees), subtotal: rs(rupees), tip: rs(tip), total: rs(rupees)),
    payMethod: PayMethod.upi,
    payStatus: pay,
    status: status,
    slot: promised == null
        ? null
        : DeliverySlot(
            kind: slot,
            start: at,
            end: at.add(Duration(minutes: promised)),
          ),
    events: [
      OrderEvent(status: OrderStatus.placed, at: at),
      for (final MapEntry(key: step, value: minutes) in steps.entries)
        OrderEvent(
          status: step,
          at: at.add(Duration(minutes: minutes)),
        ),
    ],
    refunded: rs(refunded),
    rating: rating,
    rider: rider,
    createdAt: at,
    updatedAt: at,
  );
}

AppUser person(
  String name, {
  Role role = Role.customer,
  UserStatus status = UserStatus.active,
  String phone = '55501 11111',
  DateTime? joined,
}) => AppUser(
  id: 'usr_${name.split(' ').first.toLowerCase()}',
  role: role,
  name: name,
  phone: phone,
  status: status,
  createdAt: joined ?? ago(60),
);

Figures figures(
  Iterable<Order> orders, {
  Period period = Period.today,
  DateTime? day,
  List<AppUser>? people,
}) => Figures.of(period: period, now: now, day: day, orders: orders, people: people ?? const []);

// ── Playing along in the app ────────────────────────────────────────────────

/// A round button, by what it says to a screen reader.
Finder round(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

/// What was handed to other apps, instead of opening them.
List<ShareParams> catchShares() {
  final sent = <ShareParams>[], before = Share.sender;
  Share.sender = (params) async {
    sent.add(params);
    return const ShareResult('', ShareResultStatus.success);
  };
  addTearDown(() => Share.sender = before);
  return sent;
}

/// Passes everything on to the pharmacy, except for calls that get lost on a bad line.
final class _BadLine extends PharmacyServer {
  _BadLine(super.inner);
  final calls = <(String, Json)>[];

  /// How many of the next calls never arrive.
  int lost = 0;

  @override
  bool get isDemo => inner.isDemo;
  @override
  Future<Object?> call(String method, [Json args = const {}]) {
    calls.add((method, args));
    if (lost == 0) return inner.call(method, args);
    lost--;
    return Future.error(const AppFault.offline());
  }
}

extension on TestApp {
  DateTime get time => container.read(clockProvider)();
  Order at(String id) => all.get(Col.orders, id);
  AppUser who(String id) => all.get(Col.users, id);
  Order one(bool Function(Order o) test) => all.all(Col.orders).firstWhere(test);
  Money wallet(String id) => Money(balanceOf(all, id, LedgerKind.wallet));

  Order _newest(void Function() make) {
    final before = {for (final o in all.all(Col.orders)) o.id};
    make();
    return one((o) => !before.contains(o.id));
  }

  /// Plays a customer who orders something for their home.
  Order place({String by = 'usr_zoya'}) => _newest(
    () => as(
      by,
      'placeOrder',
      OrderDraft(
        items: const [CartItem(productId: 'vitamin-c-500', qty: 2)],
        addressId: by.replaceFirst('usr', 'adr'),
        slot: DeliverySlot(kind: SlotKind.express, start: time, end: time),
        payMethod: PayMethod.upi,
      ).toJson(),
    ),
  );

  /// Plays the shopkeeper who sells something over the counter.
  Order sell() => _newest(
    () => as('usr_ravi', 'counterSale', {
      'items': [const CartItem(productId: 'vitamin-c-500', qty: 1).toJson()],
      'method': 'cash',
      'customerName': '',
      'customerPhone': '',
      'rxChecked': false,
      'doctorName': '',
    }),
  );

  /// What goes back for packs of one line of an order.
  Money worthOf(Order o, OrderLine line, [int? packs]) => refundFor(o, [
    CartItem(productId: line.productId, qty: packs ?? line.qty),
  ], shop: container.read(shopProvider));

  /// Today's sales as the pharmacy has them.
  Money get sold => Money.sum([
    for (final o in all.all(Col.orders))
      if (DateUtils.isSameDay(o.createdAt, time)) o.sale,
  ]);

  /// The orders that stood on a [day] and what they brought in, counted without any of the app's own
  /// sums.
  ({int orders, Money sales}) countedOn(DateTime day) {
    var orders = 0, sales = 0;
    for (final o in all.all(Col.orders)) {
      if (!DateUtils.isSameDay(o.createdAt, day)) continue;
      if (o.status == OrderStatus.cancelled || o.status == OrderStatus.returned) continue;
      if (o.payStatus == PayStatus.refunded) continue;
      orders++;
      sales += o.bill.total.minor - o.bill.tip.minor - o.refunded.minor;
    }
    return (orders: orders, sales: Money(sales));
  }

  /// The scooters on the map of the overview.
  List<MapPerson> get onMap => tester.widget<LiveMap>(find.byType(LiveMap)).others;

  /// Plays a rider who is this far south of the shop.
  void ride(String rider, {required double km}) {
    final shop = container.read(shopProvider).at;
    as(rider, 'moveRider', {
      'at': GeoPoint(shop.lat - km / 111.2, shop.lng).toJson(),
      'heading': 0,
    });
  }

  Money _amountIn(Type panel) => tester
      .widget<RollingMoney>(
        find.descendant(of: find.byType(panel), matching: find.byType(RollingMoney)).first,
      )
      .value;

  /// What was sold on the day that the overview is about.
  Money get total => _amountIn(DayTotal);

  /// The orders in the part of a list that is built.
  List<Order> get listed => [
    for (final tile in tester.widgetList<OrderTile>(find.byType(OrderTile))) tile.order,
  ];

  /// Scrolls down until something is there.
  Future<void> see(Finder what) async {
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(AppPage).last, const Offset(0, -260));
      await settle(300);
    }
    expect(what, findsWidgets);
  }

  /// Brings something into the middle of the screen and taps it. Of several it is the last
  /// one, because sheets come after the page below.
  Future<void> press(Finder what) async {
    await see(what);
    final target = what.last;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
      await settle(200);
    }
    // Tabs draw their words twice and listen on top of both.
    await tester.tap(target, warnIfMissed: false);
    await settle();
  }

  Future<void> say(String words) => press(find.text(words));

  /// Back to the start of the page.
  Future<void> top() async {
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 500));
      await settle(100);
    }
    await settle();
  }

  Future<void> type(String field, String words) async {
    final target = find.widgetWithText(AppField, field).last;
    Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
    await settle(200);
    await tester.enterText(find.descendant(of: target, matching: find.byType(EditableText)), words);
    await settle(300);
  }

  Future<void> search(String words) async {
    await tester.enterText(
      find.descendant(of: find.byType(SearchPill), matching: find.byType(EditableText)),
      words,
    );
    await settle();
  }
}

DateTime _earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

/// The same order at ten in the morning of another [day], and at the door an hour later.
Order _moved(Order order, String id, DateTime day) {
  final at = DateTime(day.year, day.month, day.day, 10), door = at.add(const Duration(hours: 1));
  return order.copyWith(
    id: id,
    number: 'P-0007',
    createdAt: at,
    updatedAt: door,
    events: [
      OrderEvent(status: OrderStatus.placed, at: at),
      OrderEvent(status: OrderStatus.delivered, at: door),
    ],
  );
}

/// Names and amounts as long as they get in life.
void stretch(Db db) {
  const long = 'Venkatanarasimharajuvaripeta Subrahmanyam';
  for (final u in db.all(Col.users).toList()) {
    db.put(Col.users, u.copyWith(name: long));
  }
  for (final o in db.all(Col.orders).toList()) {
    db.put(
      Col.orders,
      o.copyWith(
        customer: o.customer.copyWith(name: long),
        bill: o.bill.copyWith(total: rs(128450)),
      ),
    );
  }
  for (final kind in LedgerKind.values) {
    for (final id in ['usr_ananya', 'usr_faizan']) {
      db.put(
        Col.ledger,
        LedgerEntry(
          id: '$id ${kind.name}',
          userId: id,
          kind: kind,
          amount: 12845000,
          title: 'A correction that needed quite a few words',
          at: ago(1),
        ),
      );
    }
  }
}

void main() {
  group('the figures', () {
    test('sales leave out tips, refunds and what did not stand', () {
      final total = figures([
        order(ago(0), rupees: 125, tip: 25),
        order(ago(0), rupees: 50, counter: true),
        order(ago(0), rupees: 100, refunded: 30),
        order(ago(0), rupees: 120, tip: 20, refunded: 120, pay: PayStatus.refunded),
        order(ago(0), rupees: 900, status: OrderStatus.cancelled),
        order(ago(0), rupees: 900, status: OrderStatus.returned, refunded: 900),
        order(ago(0), rupees: 900, status: OrderStatus.cancelled, counter: true),
      ]).total;
      expect(total.sales, rs(100 + 50 + 70));
      expect(total.orders, 3);
      expect(total.cancelled, 3);
      expect(total.basket, const Money(7333));
    });

    test('an open order counts from the moment it comes in', () {
      final total = figures([order(ago(0, 11, 19), status: OrderStatus.placed)]).total;
      expect(total.sales, rs(100));
      expect(total.orders, 1);
    });

    test('an average of nothing is not zero', () {
      const nothing = Tally.none;
      expect((nothing.basket, nothing.onTime, nothing.rating), (null, null, null));
    });

    test('on time is what reached the door, and what should have by now', () {
      final total = figures([
        // Rang in time, even if it took a while until somebody came to the door.
        order(ago(0, 9), promised: 30, steps: {OrderStatus.arrived: 29, OrderStatus.delivered: 35}),
        order(ago(0, 9), promised: 30, steps: {OrderStatus.delivered: 20}),
        order(ago(0, 9), promised: 30, steps: {OrderStatus.delivered: 31}),
        order(ago(0, 10), promised: 30, status: OrderStatus.packed),
        // Still has ten minutes, so nobody can say yet.
        order(ago(0, 11), promised: 30, status: OrderStatus.packed),
        order(ago(0, 9), counter: true),
        order(ago(0, 9), promised: 30, status: OrderStatus.cancelled),
      ]).total;
      expect((total.kept, total.promises), (2, 4));
      expect(total.onTime, 0.5);
    });

    test('today is compared with the same weekday up to this time of day', () {
      final f = figures([
        order(ago(0, 9), rupees: 300),
        order(ago(0, 11), rupees: 200),
        order(ago(1, 9), rupees: 7000),
        order(ago(7, 9), rupees: 150),
        order(ago(7, 11, 20), rupees: 50),
        order(ago(7, 11, 21), rupees: 9000),
        order(ago(8, 9), rupees: 40),
      ]);
      expect(f.total.sales, rs(500));
      expect(f.before!.sales, rs(200));
      expect(f.trail.first.sales, f.before!.sales);
      expect(f.trail.last.sales, f.total.sales);
      expect(f.trail, hasLength(8));
      expect(f.running.last, f.total.sales);
      expect(f.runningBefore!.last, f.before!.sales);
      expect(f.running, hasLength(f.runningBefore!.length));
      expect(f.slices[f.current!].start.hour, 11);
      expect(f.then, 'last Thursday');
    });

    test('a pharmacy in its first week has nothing to compare with', () {
      final f = figures([order(ago(0)), order(ago(6))]);
      expect(f.before, null);
      expect(f.runningBefore, null);
      // The small lines go back as far as there is something to show.
      expect(f.trail, hasLength(6));
    });

    test('7 days are today until now and the six days before', () {
      final f = figures([
        order(ago(0), rupees: 1),
        order(ago(6, 23), rupees: 2),
        order(ago(7, 11), rupees: 4),
        order(ago(7, 12), rupees: 8000),
        order(ago(13), rupees: 16),
        order(ago(14), rupees: 32000),
      ], period: Period.week);
      expect(f.total.sales, rs(3));
      expect(f.before!.sales, rs(20));
      expect(f.slices, hasLength(7));
      expect(f.current, 6);
      expect(f.running.last, f.total.sales);
      expect(f.runningBefore!.last, f.before!.sales);
      expect(f.then, 'previous 7 days');
    });

    test('30 days stand alone until there are 30 more to compare them with', () {
      final f = figures([
        order(ago(0), rupees: 1000),
        order(ago(29), rupees: 2000),
        order(ago(45)),
      ], period: Period.month);
      expect(f.total.sales, rs(3000));
      expect(f.before, null);
      expect(f.slices, hasLength(30));
    });

    test('a day that is over is all of that day, beside the same weekday before', () {
      // Wednesday the 10th of June, and Wednesday the 3rd.
      final day = DateTime(2026, 6, 10),
          f = figures(
            [
              order(DateTime(2026, 6, 10), rupees: 100),
              order(DateTime(2026, 6, 10, 9, 30), rupees: 250, tip: 20),
              order(DateTime(2026, 6, 10, 23, 59), rupees: 60, counter: true),
              order(DateTime(2026, 6, 10, 12), rupees: 90, refunded: 30),
              order(DateTime(2026, 6, 10, 13), rupees: 500, status: OrderStatus.cancelled),
              // The evening counts as well, although it is only morning now.
              order(DateTime(2026, 6, 3, 21), rupees: 200),
              order(DateTime(2026, 6, 3, 8), rupees: 80),
              // Neither what came before nor what came after has anything to do with it.
              order(DateTime(2026, 6, 2, 23, 59), rupees: 7000),
              order(DateTime(2026, 6, 9, 23, 59), rupees: 7000),
              order(DateTime(2026, 6, 11), rupees: 7000),
              order(ago(0, 9), rupees: 7000),
              order(DateTime(2026, 5, 20), rupees: 7000),
            ],
            day: day,
            people: [
              person('Asha', joined: DateTime(2026, 6, 10, 22)),
              person('Old', joined: DateTime(2026, 6, 9, 22)),
              person('New', joined: DateTime(2026, 6, 11)),
            ],
          );
      expect(f.total.sales, rs(100 + 230 + 60 + 60));
      expect((f.total.orders, f.total.cancelled, f.total.newcomers), (4, 1, 1));
      expect(f.total.basket, const Money(11250));
      expect(f.before!.sales, rs(280));
      expect(f.before!.orders, 2);
      expect(f.orders, hasLength(5));
      expect(f.then, 'Wed, 3 Jun');
      // Every bar is over, and all of them add up to the day.
      expect(f.current, null);
      expect(Money.sum([for (final s in f.slices) s.app + s.counter]), f.total.sales);
      expect((f.slices.first.start.hour, f.slices.last.start.hour), (0, 23));
      expect(f.running.last, f.total.sales);
      expect(f.runningBefore!.last, f.before!.sales);
    });

    test('a day in the first week of the pharmacy has nothing beside it', () {
      final f = figures([order(ago(10)), order(ago(6))], day: dayOf(ago(6)));
      expect(f.total.orders, 1);
      expect(f.before, null);
      expect(figures([order(ago(14)), order(ago(6))], day: dayOf(ago(6))).before, isNotNull);
    });

    test('profit is what the goods bring in above their buying prices, without GST', () {
      final bought = BatchUse(batchNo: 'A1', expiry: DateTime(2027), qty: 1, cost: rs(56));
      final sold = order(
        ago(0),
        rupees: 112,
        lines: [
          line('Vitamin C', price: 112).copyWith(batches: [bought]),
        ],
      );
      final f = figures([
        sold.copyWith(bill: sold.bill.copyWith(gstIncluded: rs(12))),
        // Nobody wrote down what this one cost, and the last one is not at the door yet.
        order(ago(0)),
        order(ago(0), status: OrderStatus.packed),
      ]);
      expect(f.total.profit, rs(112 - 12 - 56));
      expect((f.total.priced, f.total.finished), (1, 2));
      expect(figures([order(ago(0))]).total.profit, null);
    });

    test('a percentage needs something to stand on', () {
      expect(changeOf(112, 100), closeTo(0.12, 1e-9));
      expect(changeOf(0, 100), -1);
      expect(changeOf(400, 100), 3);
      // 999%+ says nothing that the two amounts do not say better.
      expect(changeOf(3227, 170), null);
      expect(changeOf(5, 0), null);
      expect(changeOf(5, null), null);
      expect(changeOf(null, 5), null);
      expect(changeOf(2, 1, little: 4), null);
      final few = [order(ago(20)), for (var i = 0; i < 4; i++) order(ago(7)), order(ago(0))];
      expect(figures(few).basis, null);
      expect(figures(few).salesChange, null);
      expect(figures([...few, order(ago(7))]).salesChange, closeTo(-0.8, 1e-9));
    });

    test('the chart of a day shows the hours in which things happen', () {
      List<int> hours(Iterable<Order> orders) => [
        for (final slice in figures(orders).slices) slice.start.hour,
      ];
      final usual = [
        for (var day = 1; day < 28; day++)
          for (var hour = 9; hour <= 20; hour++) order(ago(day, hour)),
      ];
      expect((hours(usual).first, hours(usual).last), (9, 20));
      // Somebody who could not sleep two weeks ago does not make every bar thinner.
      expect(hours([...usual, order(ago(14 + 1, 3))]).first, 9);
      // Today always fits in.
      expect(hours([...usual, order(ago(0, 6))]).first, 6);
      expect(hours(const []), hasLength(greaterThanOrEqualTo(8)));
    });

    test('app and counter sales are two parts of one bar', () {
      final f = figures([
        order(ago(0, 10), rupees: 30),
        order(ago(0, 10, 30), rupees: 12, counter: true),
      ]);
      final ten = f.slices.firstWhere((s) => s.start.hour == 10);
      expect((ten.app, ten.counter), (rs(30), rs(12)));
    });

    test('order steps say how far orders got and how long it usually takes', () {
      final f = figures([
        for (final minutes in const [2, 4, 30])
          order(
            ago(0, 9),
            steps: {
              OrderStatus.accepted: minutes,
              OrderStatus.packed: minutes + 5,
              OrderStatus.pickedUp: minutes + 6,
              OrderStatus.delivered: minutes + 20,
            },
          ),
        order(
          ago(0),
          status: OrderStatus.arrived,
          steps: {
            OrderStatus.accepted: 4,
            OrderStatus.packed: 9,
            OrderStatus.pickedUp: 10,
            OrderStatus.arrived: 20,
          },
        ),
        // Got as far as being accepted.
        order(
          ago(0),
          status: OrderStatus.cancelled,
          steps: {OrderStatus.accepted: 4, OrderStatus.cancelled: 5},
        ),
        order(ago(0), status: OrderStatus.placed),
        // Waited in the shop because it was wanted in the evening.
        order(
          ago(0),
          promised: 600,
          slot: SlotKind.scheduled,
          status: OrderStatus.packed,
          steps: {OrderStatus.accepted: 300, OrderStatus.packed: 301},
        ),
        order(ago(0), counter: true),
      ]);
      expect([for (final s in f.steps) s.reached], [7, 6, 5, 4, 3]);
      expect([for (final s in f.steps) s.here], [1, 0, 1, 1, 0]);
      expect(f.steps[0].usual, null);
      expect(f.steps[1].usual, const Duration(minutes: 4));
    });

    test('new customers are accounts, not staff', () {
      final f = figures(
        const [],
        people: [
          person('Asha', joined: ago(0)),
          person('Ravi', role: Role.rider, joined: ago(0)),
          person('Old', joined: ago(3)),
        ],
      );
      expect(f.total.newcomers, 1);
    });

    test('ratings are averaged over the ratings, not the orders', () {
      OrderRating stars(int n) => OrderRating(shopStars: n, riderStars: 5, at: now);
      final total = figures([
        order(ago(0), rating: stars(5)),
        order(ago(0), rating: stars(2)),
        order(ago(0)),
      ]).total;
      expect(total.rating, 3.5);
    });
  });

  group('what needs somebody', () {
    List<Need> needs(
      Iterable<Order> orders, {
      List<ChatThread> threads = const [],
      List<AppUser> people = const [],
      Set<String> seen = const {},
    }) => needsAt(now, orders: orders, threads: threads, people: people, seen: seen);

    ChatThread ticket(String subject, {bool urgent = false, int minutes = 10}) => ChatThread(
      id: subject,
      kind: ThreadKind.support,
      subject: subject,
      customerId: 'usr_zoya',
      customerName: 'Zoya Khan',
      members: const ['usr_zoya'],
      priority: urgent ? TicketPriority.high : TicketPriority.normal,
      createdAt: now.subtract(Duration(minutes: minutes)),
      updatedAt: now,
      messages: [
        ChatMessage(
          id: '$subject 1',
          senderId: 'usr_zoya',
          senderName: 'Zoya Khan',
          senderRole: Role.customer,
          text: 'Hello?',
          at: now.subtract(Duration(minutes: minutes)),
        ),
      ],
    );

    test('the most pressing comes first', () {
      final list = needs(
        [
          order(ago(0, 11), status: OrderStatus.placed),
          order(ago(0, 10), promised: 30, status: OrderStatus.packed, rider: kiran),
          order(
            ago(1),
            rating: OrderRating(shopStars: 1, riderStars: 5, comment: 'Wrong box', at: ago(1)),
          ),
        ],
        threads: [ticket('Old', minutes: 90), ticket('New'), ticket('Pressing', urgent: true)],
        people: [person('Mohit Verma', role: Role.rider, status: UserStatus.pending)],
      );
      expect(
        [for (final n in list) n.kind],
        [
          NeedKind.late,
          NeedKind.waiting,
          NeedKind.ticket,
          NeedKind.ticket,
          NeedKind.ticket,
          NeedKind.approval,
          NeedKind.rating,
        ],
      );
      expect(list[0].title, endsWith(' is late'));
      expect((list[0].since, list[0].urgent), ('50 min', true));
      expect(list[1].title, endsWith(' not accepted'));
      expect((list[1].since, list[1].urgent), ('20 min', false));
      expect([for (final n in list.sublist(2, 5)) n.title], ['Pressing', 'Old', 'New']);
      expect((list[2].since, list[2].urgent), ('10 min', true));
      expect((list[3].since, list[3].urgent), ('1 h', false));
      expect(list[5].title, 'Approve Mohit Verma');
      expect(list[6].title, startsWith('1 star for P-'));
      expect(list[6].since, '1 day');
      expect({for (final n in list) n.who}, {'Zoya Khan', 'Rider'});
    });

    test('nobody is bothered before it is time', () {
      expect(needs([order(ago(0, 11, 16), status: OrderStatus.placed)]), isEmpty);
      expect(needs([order(ago(0, 11, 15), status: OrderStatus.placed)]), hasLength(1));
      Order packed(int minutesAgo, {bool evening = false, Contact? rider}) => order(
        now.subtract(Duration(minutes: minutesAgo)),
        promised: evening ? 480 : 60,
        slot: evening ? SlotKind.scheduled : SlotKind.express,
        status: OrderStatus.packed,
        steps: const {OrderStatus.packed: 0},
        rider: rider,
      );
      expect(needs([packed(9)]), isEmpty);
      expect(needs([packed(10)]).single.title, endsWith(' needs a rider'));
      expect(needs([packed(10, rider: kiran)]), isEmpty);
    });

    test('an order for the evening may wait in the shop', () {
      final tonight = DeliverySlot(kind: SlotKind.scheduled, start: ago(0, 18), end: ago(0, 20));
      final waiting = order(
        ago(0, 9),
        status: OrderStatus.packed,
        steps: const {OrderStatus.packed: 5},
      ).copyWith(slot: () => tonight);
      expect(needs([waiting]), isEmpty);
      final soon = DeliverySlot(kind: SlotKind.scheduled, start: ago(0, 11, 45), end: ago(0, 13));
      expect(needs([waiting.copyWith(slot: () => soon)]), hasLength(1));
    });

    test('what was dealt with does not come back', () {
      final bad = order(
        ago(1),
        rider: kiran,
        rating: OrderRating(shopStars: 5, riderStars: 2, at: ago(1)),
      );
      expect(needs([bad]).single.title, '2 stars for Kiran');
      expect(needs([bad], seen: {bad.id}), isEmpty);
      final old = order(ago(9), rating: OrderRating(shopStars: 1, riderStars: 1, at: ago(8)));
      expect(needs([old]), isEmpty);
      final mohit = person('Mohit Verma', status: UserStatus.pending);
      expect(needs(const [], people: [mohit]), hasLength(1));
      expect(needs(const [], people: [mohit.copyWith(status: UserStatus.blocked)]), isEmpty);
    });
  });

  group('finding', () {
    test('an order by its number, a name, a phone number or a product', () {
      final o = order(now, lines: [line('Vitamin C')], rider: kiran);
      for (final typed in [
        o.number,
        o.number.toLowerCase(),
        'zoya',
        ' KHAN ',
        'kiran',
        'vitamin',
        '00013',
        '55500 00013',
        '',
      ]) {
        expect(matchesOrder(o, typed), true, reason: '"$typed"');
      }
      // Three digits would match half of all numbers.
      for (final typed in ['013', 'priya', '99999', 'P-0']) {
        expect(matchesOrder(o, typed), false, reason: '"$typed"');
      }
    });

    test('a person by name, phone number or email address', () {
      final u = person('Zoya Khan', phone: '55500 00013').copyWith(email: () => 'zk@example.com');
      for (final typed in ['zoya', 'Khan', '013', '5550000013', 'zk@', '']) {
        expect(matchesPerson(u, typed), true, reason: '"$typed"');
      }
      for (final typed in ['13', 'zz', '999']) {
        expect(matchesPerson(u, typed), false, reason: '"$typed"');
      }
    });

    test('views hold what they say, and a day adds up', () {
      final late = order(ago(0, 9), promised: 30, status: OrderStatus.packed);
      final undone = order(ago(0), counter: true, status: OrderStatus.cancelled, tip: 0);
      final partly = order(ago(1), rupees: 100, tip: 10, refunded: 40);
      final gone = order(ago(1), rupees: 80, refunded: 80, status: OrderStatus.cancelled);
      final all = [late, undone, partly, gone];
      List<Order> shown(OrderView v) => [...all.where((o) => v.shows(o, now))];
      expect(shown(OrderView.all), all);
      expect(shown(OrderView.open), [late]);
      expect(shown(OrderView.late), [late]);
      expect(shown(OrderView.cancelled), [undone, gone]);
      // Money for a cancelled order always goes back. That is not a refund to look into.
      expect(shown(OrderView.refunded), [partly]);
      expect(shown(OrderView.counter), [undone]);

      expect(
        [for (final d in byDay(all, OrderView.all)) (d.day, d.orders.length, d.total)],
        [(ago(0, 0), 2, rs(100)), (ago(1, 0), 2, rs(50))],
      );
      // A selection adds up what its orders show, tips and all.
      expect(byDay([partly], OrderView.refunded).single.total, rs(40));
      expect(byDay([gone], OrderView.cancelled).single.total, rs(80));
      final tipped = order(ago(0), rupees: 110, tip: 10, status: OrderStatus.placed);
      expect(byDay([tipped], OrderView.open).single.total, rs(110));
      expect(byDay([tipped], OrderView.all).single.total, rs(100));
    });
  });

  group('words and rules', () {
    test('suggested passwords are taken by the pharmacy and never the same', () {
      final dice = Random(4);
      final all = {for (var i = 0; i < 500; i++) suggestPassword(dice)};
      expect(all, hasLength(500));
      for (final password in all) {
        expect(password, matches(RegExp(r'^[a-z]+-[a-z]+-[a-z]+-\d\d$')));
        expect(Passwords.isEasyToGuess(password), false, reason: password);
        expect(password.split('-').toSet(), hasLength(4), reason: password);
      }
    });

    test('blocking says what it does to the orders somebody has', () {
      final rider = person('Kiran Rao', role: Role.rider);
      final waiting = order(now, status: OrderStatus.packed);
      final riding = order(now, status: OrderStatus.pickedUp);
      final unpaid = order(now, status: OrderStatus.pickedUp, pay: PayStatus.due);
      expect(consequencesOfBlocking(rider, const []), isNot(contains('order')));
      expect(
        consequencesOfBlocking(rider, [waiting]),
        contains('1 order not picked up goes to other riders.'),
      );
      final both = consequencesOfBlocking(rider, [waiting, waiting, riding]);
      expect(both, contains('2 orders not picked up go to other riders.'));
      for (final (orders, words) in [
        ([riding], '1 delivery on the way is closed. The customer gets a refund. Kiran returns'),
        // Nobody hears of money that never changed hands.
        ([unpaid], '1 delivery on the way is closed. Nothing was paid yet. Kiran returns the bag'),
        ([riding, unpaid], '2 deliveries on the way are closed. Those who paid get a refund.'),
        ([riding, riding], 'The customers get a refund. Kiran returns the bags'),
      ]) {
        expect(consequencesOfBlocking(rider, orders), contains(words));
      }
      expect(both, endsWith('Kiran returns the bag and is paid for the trip.'));

      final zoya = person('Zoya Khan');
      expect(consequencesOfBlocking(zoya, const []), endsWith('\n\nThe wallet keeps its balance.'));
      final customer = consequencesOfBlocking(zoya, [waiting, waiting, riding]);
      expect(customer, contains('2 orders not picked up are cancelled.'));
      expect(customer, contains('1 delivery on the way is closed. The rider returns the bag'));
      expect(customer, endsWith('Payments are refunded to the wallet, which keeps its balance.'));
      expect(consequencesOfBlocking(zoya, [unpaid]), isNot(contains('refund')));
    });

    test('what somebody bought or brought', () {
      final zoya = person('Zoya Khan'), rider = person('Kiran Rao', role: Role.rider);
      final all = [
        order(
          ago(3),
          rupees: 120,
          tip: 20,
          promised: 30,
          steps: {OrderStatus.delivered: 25},
          rider: kiran,
        ),
        order(ago(1), rupees: 50, counter: true),
        order(ago(2), rupees: 70, promised: 30, steps: {OrderStatus.delivered: 45}, rider: kiran),
        order(ago(0), rupees: 60, status: OrderStatus.cancelled, rider: kiran),
        order(
          ago(0),
          customer: const Contact(id: 'usr_other', name: 'Other', phone: ''),
        ),
      ];
      final bought = factsOf(zoya, all, now);
      expect((bought.orders.length, bought.done, bought.spent), (4, 3, rs(220)));
      expect(bought.orders.first.status, OrderStatus.cancelled);
      final brought = factsOf(rider, all, now);
      expect((brought.done, brought.kept, brought.promises), (2, 1, 2));
      expect(brought.onTime, 0.5);
      expect(factsOf(person('Nobody'), all, now).onTime, null);
    });

    test('words fit at the start of a line', () {
      expect(asLine('on the way with Kiran'), 'On the way with Kiran');
      expect(
        [for (var d = 0; d < 7; d++) weekdayName(ago(-4 - d))],
        ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
      );
    });
  });

  Future<TestApp> admin(
    WidgetTester tester, {
    String path = Paths.adminHome,
    void Function(Db db)? prepare,
    bool lessMotion = false,
    Size size = phone,
  }) => startApp(
    tester,
    role: Role.admin,
    path: path,
    prepare: prepare,
    lessMotion: lessMotion,
    size: size,
  );

  group('overview', () {
    testWidgets('an order from anywhere drops into the total', (tester) async {
      final app = await admin(tester);
      final before = app.total;
      expect(before, whole(app.sold));
      app.place();
      await app.settle(400);
      expect(app.total, before, reason: 'it is still falling');
      await app.settle(2000);
      expect(app.total, whole(app.sold));
      expect(app.total > before, true);
    });

    testWidgets('several at once all arrive', (tester) async {
      final app = await admin(tester);
      app
        ..place()
        ..sell()
        ..place(by: 'usr_thomas');
      await app.settle(6000);
      expect(app.total, whole(app.sold));
    });

    testWidgets('with less motion it is simply there', (tester) async {
      final app = await admin(tester, lessMotion: true);
      app.place();
      await app.settle(300);
      expect(app.total, whole(app.sold));
    });

    testWidgets('a sale at the counter counts until it is undone', (tester) async {
      final app = await admin(tester);
      final before = app.total;
      final sale = app.sell();
      await app.settle(3000);
      expect(app.total, whole(app.sold));
      expect(app.total > before, true);
      app.as('usr_ravi', 'cancelOrder', {'id': sale.id, 'reason': 'Wrong item'});
      await app.settle(3000);
      expect(app.total, before);
    });

    testWidgets('a period changes every figure', (tester) async {
      final app = await admin(tester, size: const Size(390, 3500));
      expect(find.byType(SalesPanel), findsNothing, reason: 'today is at the top of the page');
      for (final period in [Period.week, Period.month]) {
        await app.say(period.label);
        final f = Figures.of(
          period: period,
          now: app.time,
          orders: app.all.all(Col.orders),
          people: app.all.all(Col.users),
        );
        expect(app._amountIn(SalesPanel), whole(f.total.sales));
        // There is no such time before the 30 days yet.
        expect(find.textContaining('vs previous'), f.before == null ? findsNothing : findsOne);
        expect(find.text('${f.total.kept} of ${f.total.promises}'), findsOne);
      }
      expect(app.total, whole(app.sold), reason: 'the large number is always about today');
      // The report goes on with the days that were chosen here.
      final sold = app._amountIn(SalesPanel);
      await app.say('Full report');
      expect(app.path, reportPath(days: 30));
      expect(app._amountIn(SalesCard), sold);
    });

    testWidgets('a day of the calendar changes everything on the page', (tester) async {
      final app = await admin(tester, size: const Size(390, 3500));
      final day = DateTime(2026, 6, 10);
      await app.press(find.text('Today').first);
      await app.press(find.descendant(of: find.byType(SalesMonth), matching: find.text('10')));

      final (:orders, :sales) = app.countedOn(day);
      expect(orders, greaterThan(5));
      expect(app.total, whole(sales));
      expect(find.text('Wed, 10 Jun'), findsOne);
      expect(find.text('vs Wed, 3 Jun'), findsOne);
      Object figure(String label) {
        final tile = tester
            .widgetList<StatTile>(find.byType(StatTile))
            .firstWhere((t) => t.label == label);
        return switch (tile.figure) {
          final RollingNumber number => number.value,
          final RollingMoney money => money.value,
          _ => tile.value!,
        };
      }

      final before = app.countedOn(DateTime(2026, 6, 3));
      expect(figure('Orders'), orders);
      expect(find.text('vs ${before.orders}'), findsWidgets);
      expect(figure('Average order'), whole(Money((sales.minor / orders).round())));
      final placed = [
        for (final o in app.all.all(Col.orders))
          if (DateUtils.isSameDay(o.createdAt, day)) o,
      ];
      expect(figure('Cancelled'), placed.where((o) => o.status.isFailed).length);
      expect(
        figure('New customers'),
        app.all
            .all(Col.users)
            .where((u) => u.role == Role.customer && DateUtils.isSameDay(u.createdAt, day))
            .length,
      );
      final promised = [...placed.where((o) => o.reachedDoorAt != null && o.slot != null)];
      final kept = promised.where((o) => !o.reachedDoorAt!.isAfter(o.slot!.end)).length;
      expect(find.text('$kept of ${promised.length}'), findsOne);
      // The map shows where the orders of that day went, and nobody who is out there now.
      final went = placed.where((o) => o.address != null && !o.status.isFailed).length;
      expect(find.text('$went deliveries'), findsOne);
      expect(app.onMap, isEmpty);
      expect(find.byType(AvatarStack), findsNothing);
      // What waits now has nothing to do with that day, and neither have 30 days.
      expect(find.byType(ToDoPanel), findsNothing);
      expect(find.byType(CapsuleTabs<Period>), findsNothing);

      // The day before it, by the arrow, and back to today.
      await app.press(round('Tue, 9 Jun'));
      expect(app.total, whole(app.countedOn(DateTime(2026, 6, 9)).sales));
      await app.press(find.widgetWithText(CapsuleButton, 'Today'));
      expect(app.total, whole(app.sold));
      expect(find.byType(ToDoPanel), findsOne);
      expect(find.widgetWithText(CapsuleButton, 'Today'), findsNothing);
    });

    testWidgets('a figure of a past day opens the orders of that day', (tester) async {
      final app = await admin(tester, size: const Size(390, 3500));
      await app.press(round('Yesterday'));
      await app.press(find.widgetWithText(StatTile, 'Orders'));
      expect(app.path, Paths.adminOrders);
      final day = DateTime(2026, 6, 17);
      expect(app.listed, isNotEmpty);
      expect(app.listed.where((o) => !DateUtils.isSameDay(o.createdAt, day)), isEmpty);
      // The report too is about the day on show.
      await app.go(Paths.adminHome);
      await app.say('Full report');
      expect(app._amountIn(SalesCard), whole(app.countedOn(day).sales));
      expect(find.text('Yesterday'), findsOne);
    });

    testWidgets('the calendar has the days with something to see', (tester) async {
      final app = await admin(tester);
      await app.press(find.text('Today').first);
      SalesMonth month() => tester.widget<SalesMonth>(find.byType(SalesMonth));
      Finder day(int day) =>
          find.descendant(of: find.byType(SalesMonth), matching: find.text('$day'));
      // It has not been the 19th yet.
      expect(month().selected, DateTime(2026, 6, 18));
      expect(month().today, DateTime(2026, 6, 18));
      await tester.tap(day(19), warnIfMissed: false);
      await app.settle();
      expect(find.byType(SalesMonth), findsOne, reason: 'nothing happens on a day to come');
      // Every day has what was sold on it.
      for (final (i, sold) in month().sales!.indexed) {
        expect(sold, app.countedOn(DateTime(2026, 6, i + 1)).sales, reason: '${i + 1} June');
      }

      // The first order came in on the 4th of May. Nothing is there to see before that.
      final first = app.all.all(Col.orders).map((o) => o.createdAt).reduce(_earlier);
      expect(dayOf(first), DateTime(2026, 5, 4));
      await app.press(round('May 2026'));
      expect(month().month, DateTime(2026, 5));
      expect(round('Apr 2026'), findsNothing);
      await tester.tap(day(3), warnIfMissed: false);
      await app.settle();
      expect(find.byType(SalesMonth), findsOne);
      await app.press(day(4));
      expect(find.byType(SalesMonth), findsNothing);
      expect(app.total, whole(app.countedOn(DateTime(2026, 5, 4)).sales));
      expect(round('Sun, 3 May'), findsNothing);
      expect(find.textContaining('vs Mon'), findsNothing, reason: 'there was no week before');
      // Straight back from the calendar as well.
      await app.press(find.text('Mon, 4 May'));
      await app.press(find.widgetWithText(CapsuleButton, 'Today').last);
      expect(app.total, whole(app.sold));
    });

    testWidgets('a day that is no longer on the phone comes from the records', (tester) async {
      final day = DateTime(2026, 1, 20);
      final app = await admin(
        tester,
        size: const Size(390, 3500),
        prepare: (db) {
          db.put(Col.users, db.get(Col.users, 'usr_nandini').copyWith(createdAt: DateTime(2025)));
          final some = db
              .all(Col.orders)
              .firstWhere((o) => o.status == OrderStatus.delivered && !o.isCounter);
          for (final (i, ago) in [0, 7, 7, 12].indexed) {
            db.put(Col.orders, _moved(some, 'ord_old$i', daysAfter(day, -ago)));
          }
        },
      );
      final sold = app.at('ord_old0').sale;
      await app.press(find.text('Today').first);
      for (final month in ['May', 'Apr', 'Mar', 'Feb', 'Jan']) {
        await app.press(round('$month 2026'));
      }
      await app.press(find.descendant(of: find.byType(SalesMonth), matching: find.text('20')));
      expect(app.total, whole(sold));
      expect(find.text('vs Tue, 13 Jan'), findsOne);
      expect(find.text('vs 2'), findsOne, reason: 'two orders on the 13th');
      await app.press(find.widgetWithText(StatTile, 'Orders'));
      expect(app.listed.single.id, 'ord_old0');
      await app.press(find.byType(OrderTile));
      expect(app.path, Paths.adminOrder('ord_old0'));
      expect(find.text('Order not found'), findsNothing);
    });

    testWidgets('what needs somebody opens where it can be dealt with', (tester) async {
      final app = await admin(tester);
      const subject = 'Wrong item in my bag';
      final ticket = app.all.all(Col.threads).firstWhere((t) => t.subject == subject);
      await app.press(find.descendant(of: find.byType(ToDoPanel), matching: find.text(subject)));
      expect(app.path, Paths.chat(ticket.id));
    });

    testWidgets('the most pressing things are right below the total', (tester) async {
      final app = await admin(tester);
      final panel = find.byType(ToDoPanel);
      List<Need> needs() => tester.widget<ToDoPanel>(panel).needs;
      Finder row(Need need) => find.descendant(of: panel, matching: find.text(need.title));
      final all = needs();
      expect(tester.getTopLeft(panel).dy, lessThan(tester.view.physicalSize.height * 0.75));
      for (final (i, need) in all.indexed) {
        expect(row(need), i < 3 ? findsOne : findsNothing);
      }
      await app.say('See all ${all.length}');
      for (final need in all) {
        expect(row(need), findsOne);
      }
      await app.say('Show less');
      expect(row(all[3]), findsNothing);

      // Dealt with somewhere else, and the next one moves up.
      expect(all.first.kind, NeedKind.ticket);
      app.as('usr_farah', 'updateTicket', {
        'id': all.first.id,
        'status': 'resolved',
        'assignToMe': true,
      });
      await app.settle();
      expect([for (final need in needs()) need.key], [for (final need in all.skip(1)) need.key]);
      expect(row(all.first), findsNothing);
      expect(row(all[3]), findsOne);
      await app.press(row(all[1]));
      expect(app.path, all[1].path);
    });

    for (final text in const [0.92, 1.0, 1.3, 1.4]) {
      testWidgets('what there is to do can be read in full, letters x$text', (tester) async {
        final app = await startApp(
          tester,
          role: Role.admin,
          path: Paths.adminHome,
          size: const Size(360, 844),
          text: text,
        );
        final panel = find.byType(ToDoPanel), needs = tester.widget<ToDoPanel>(panel).needs;
        await app.say('See all ${needs.length}');
        final waits = <double>{};
        for (final need in needs) {
          final title = find.descendant(of: panel, matching: find.text(need.title));
          expect(tester.renderObject<RenderParagraph>(title).didExceedMaxLines, false);
          final row = find.ancestor(of: title, matching: find.byType(Pressable)).first;
          final since = find.descendant(of: row, matching: find.text(need.since));
          expect(tester.getCenter(since).dy, closeTo(tester.getCenter(title).dy, 1));
          expect(tester.getTopLeft(since).dx, greaterThan(tester.getTopRight(title).dx));
          waits.add(tester.getTopRight(since).dx);
        }
        expect(waits, hasLength(1), reason: 'the times stand below each other');
      });
    }

    testWidgets('the owner answers a ticket and closes it', (tester) async {
      final app = await admin(tester);
      ChatThread ticket() =>
          app.all.all(Col.threads).firstWhere((t) => t.subject == 'Wrong item in my bag');
      int needs() => tester.widget<ToDoPanel>(find.byType(ToDoPanel)).needs.length;
      final before = needs(), who = ticket().customerId;
      await app.say('Wrong item in my bag');
      expect(app.path, Paths.chat(ticket().id));

      app.as(app.me.id, 'sendMessage', {'id': ticket().id, 'text': 'I am sorry about that.'});
      expect(ticket().status, TicketStatus.waiting);
      app.as(who, 'sendMessage', {'id': ticket().id, 'text': 'Thank you!'});
      expect(ticket().status, TicketStatus.open, reason: 'a thank you alone does not close it');
      await app.settle();

      await app.say('Mark as solved');
      expect(find.text('Undo'), findsOne);
      app.router.pop();
      await app.settle();
      expect(needs(), before - 1, reason: 'the list is one shorter at once');
      expect(ticket().status, TicketStatus.open);
      await app.settle(6000);
      expect(ticket().status, TicketStatus.resolved);
      expect(ticket().agentId, app.me.id);
    });

    testWidgets('a ticket that was closed by mistake is back on the list', (tester) async {
      final app = await admin(tester);
      int needs() => tester.widget<ToDoPanel>(find.byType(ToDoPanel)).needs.length;
      final before = needs();
      await app.say('Wrong item in my bag');
      await app.say('Mark as solved');
      await app.say('Undo');
      app.router.pop();
      await app.settle();
      expect(needs(), before);
      await app.settle(6000);
      expect(needs(), before);
    });

    testWidgets('a report shows what it is about, and leads to whoever wrote it', (tester) async {
      final app = await admin(tester);
      final chat = app.all.all(Col.threads).firstWhere((t) => t.kind == ThreadKind.order);
      final review = app.all.all(Col.reviews).firstWhere((r) => r.userId == 'usr_lalitha');
      final product = app.all.get(Col.products, review.productId).name;
      Future<void> look(String title) async {
        if (find.textContaining('See all').evaluate().isNotEmpty) {
          await app.press(find.textContaining('See all'));
        }
        await app.press(find.descendant(of: find.byType(ToDoPanel), matching: find.text(title)));
      }

      app
        ..as('usr_harish', 'report', {'id': review.id, 'reason': 'rude'})
        ..as(chat.customerId, 'report', {
          'id': chat.last!.id,
          'threadId': chat.id,
          'reason': 'privateDetails',
        });
      await app.settle();
      await look('Reported review: $product');
      expect(find.text(review.text), findsOne);
      expect(find.text('Rude or hurtful'), findsOne);
      for (final other in ['Credit the wallet', 'Hand to the pharmacist', 'Take it']) {
        expect(find.text(other), findsNothing);
      }
      await app.say('Hide');
      expect(app.all.get(Col.reviews, review.id).hidden, isTrue);
      await app.say('Lalitha Subramaniam');
      expect(app.path, Paths.adminPerson('usr_lalitha'));
      await app.say('Block Lalitha');
      await app.say('Block');
      app.router.pop();
      await app.settle();
      expect(find.text('Reviewer, blocked'), findsOne);
      await app.say('Mark as solved');
      app.router.pop();
      await app.settle();

      await look('Reported message: order ${chat.orderNumber}');
      expect(find.text(chat.last!.text), findsOne);
      await app.say('Open chat');
      expect(app.path, Paths.chat(chat.id));
      expect(find.text(chat.messages.first.text), findsOne);
    });

    testWidgets('a report says what became of something that is gone', (tester) async {
      final app = await admin(tester);
      final waiting = {
        for (final o in app.all.all(Col.orders))
          if (o.status.isOpen) o.customer.id,
      };
      final review = app.all.all(Col.reviews).firstWhere((r) => !waiting.contains(r.userId));
      app.as(review.userId, 'openTicket', {'subject': 'My bill', 'text': 'Is it paid?'});
      final ticket = app.all.all(Col.threads).last;
      app
        ..as('usr_kiran', 'report', {'id': review.id, 'reason': 'rude'})
        ..as('usr_farah', 'report', {
          'id': ticket.last!.id,
          'threadId': ticket.id,
          'reason': 'advertising',
        })
        ..as(review.userId, 'deleteAccount', {'password': demoPassword});
      for (final (id, words) in [
        (review.id, 'This review was deleted with its account.'),
        (ticket.last!.id, 'This message is no longer on this phone.'),
      ]) {
        final report = app.all.all(Col.threads).firstWhere((t) => t.reportedId == id);
        await app.push(Paths.chat(report.id));
        expect(find.text(words), findsOne);
        expect(find.text('Hide'), findsNothing);
        expect(find.textContaining(RegExp('Reviewer|Sender')), findsNothing);
        app.router.pop();
        await app.settle();
      }
    });

    testWidgets('a low rating leaves the list once somebody has looked', (tester) async {
      final app = await admin(tester);
      final o = app.all
          .all(Col.orders)
          .where((o) => o.status == OrderStatus.delivered && !o.isCounter && o.rating == null)
          .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);
      app.as(o.customer.id, 'rateOrder', {
        'id': o.id,
        'shopStars': 1,
        'riderStars': 5,
        'comment': 'Not what I ordered',
      });
      await app.settle();
      await app.press(find.textContaining('See all'));
      await app.say('1 star for ${o.number}');
      expect(app.path, Paths.adminOrder(o.id));
      expect(find.textContaining('Not what I ordered'), findsOne);
      app.router.pop();
      await app.settle();
      expect(find.text('1 star for ${o.number}'), findsNothing);
    });

    testWidgets('a figure opens the list behind it', (tester) async {
      final app = await admin(tester);
      await app.say('Cancelled');
      expect(app.path, Paths.adminOrders);
      expect(app.listed, isNotEmpty);
      expect(app.listed.where((o) => !o.status.isFailed), isEmpty);
      await app.go(Paths.adminHome);
      await app.say('New customers');
      expect(app.path, Paths.adminPeople);
    });

    testWidgets('riders say what they carry', (tester) async {
      final app = await admin(tester);
      // All of them are in the list, wherever they are.
      await app.press(find.byType(AvatarStack));
      for (final name in ['Faizan Ahmed', 'Kiran Gowda', 'Santhosh Naik']) {
        expect(find.text(name), findsOne);
      }
      expect(find.text('Free'), findsOne);
      await app.say('Kiran Gowda');
      final carried = app.one((o) => o.status.isOpen && o.rider?.id == 'usr_kiran');
      await app.say(carried.customer.name);
      expect(app.path, Paths.adminOrder(carried.id));
      app.router.pop();
      await app.settle();

      app.ride('usr_faizan', km: 3);
      await app.settle();
      app.onMap.firstWhere((p) => p.id == 'usr_faizan').onTap!();
      await app.settle();
      await app.say('View profile');
      expect(app.path, Paths.adminPerson('usr_faizan'));
    });

    testWidgets('nobody on the map covers the pharmacy', (tester) async {
      final app = await admin(tester);
      Set<String> shown() => {for (final p in app.onMap) p.id};
      for (final id in ['usr_faizan', 'usr_kiran', 'usr_santhosh']) {
        app.ride(id, km: 0.02);
      }
      await app.settle();
      expect(shown(), isEmpty, reason: 'all of them are at the door of the shop');
      app.ride('usr_faizan', km: 3);
      await app.settle();
      expect(shown(), {'usr_faizan'});
      app.ride('usr_faizan', km: 0.02);
      await app.settle();
      expect(shown(), isEmpty);
    });

    testWidgets('riders move on the map without everything being added up again', (tester) async {
      final app = await admin(tester, size: const Size(390, 1500));
      Figures shown() => tester.widget<SalesBars>(find.byType(SalesBars)).figures;
      GeoPoint faizan() => app.onMap.firstWhere((p) => p.id == 'usr_faizan').at;
      app.ride('usr_faizan', km: 3);
      await app.settle(300);
      final before = shown(), at = faizan();
      app.ride('usr_faizan', km: 3.2);
      await app.settle(300);
      expect(faizan(), isNot(at));
      expect(shown(), same(before));
      // Anything else about an order counts again.
      app.sell();
      await app.settle();
      expect(shown(), isNot(same(before)));
    });

    testWidgets('every figure is explained', (tester) async {
      final app = await admin(tester, size: const Size(390, 3500));
      final tiles = tester.widgetList<StatTile>(find.byType(StatTile));
      expect(tiles, hasLength(7));
      expect([for (final n in figureNotes) n.name], containsAll([for (final t in tiles) t.label]));
      await app.press(round('Definitions'));
      expect(find.textContaining('Tips go to the rider'), findsOne);
    });

    testWidgets('a quiet day in a new pharmacy', (tester) async {
      final app = await admin(
        tester,
        size: const Size(390, 3500),
        prepare: (db) {
          // It has sold something once, days ago. Before that it sees its first steps.
          final first = db
              .all(Col.orders)
              .firstWhere(
                (o) => o.isSale && o.isCounter && dayOf(o.createdAt) == DateTime(2026, 6, 14),
              );
          for (final col in [Col.orders, Col.threads, Col.ledger, Col.audit, Col.reviews]) {
            for (final row in db.all(col).toList()) {
              if (row.id != first.id) db.remove(col, row.id);
            }
          }
          for (final u in db.all(Col.users).toList()) {
            if (u.role != Role.admin) db.remove(Col.users, u.id);
          }
        },
      );
      expect(app.total, Money.zero);
      expect(find.text('All done'), findsOne);
      expect(find.textContaining('last Thursday'), findsNothing);
      await app.say('30 days');
      expect(find.textContaining('vs previous'), findsNothing);
      await app.go(Paths.adminOrders);
      await app.say('Open');
      expect(find.text('No open orders'), findsOne);
      await app.go(Paths.adminPeople);
      expect(find.text('No customers yet'), findsOne);
      await app.say('Riders');
      await app.say('Add rider');
      expect(app.path, Paths.newStaff);
    });
  });

  group('orders', () {
    testWidgets('are found by whatever somebody knows about them', (tester) async {
      final app = await admin(tester, path: Paths.adminOrders);
      final o = app.one((o) => o.status == OrderStatus.packed);
      await app.search(o.number.toLowerCase());
      expect(app.listed.single.id, o.id);
      await app.search('meenakshi');
      expect(app.listed, isNotEmpty);
      expect(app.listed.map((o) => o.customer.name).toSet(), {'Meenakshi Iyer'});
      await app.search('nothing like this');
      expect(app.listed, isEmpty);
      await app.say('Clear search');
      expect(app.listed, isNotEmpty);
      final first = app.listed.first;
      await app.press(find.byType(OrderTile).first);
      expect(app.path, Paths.adminOrder(first.id));
    });

    testWidgets('a search that finds nothing in one view goes on in all of them', (tester) async {
      final app = await admin(tester, path: Paths.adminOrders);
      final o = app.one((o) => o.status == OrderStatus.packed);
      await app.say('Cancelled');
      await app.search(o.number);
      expect(app.listed, isEmpty);
      expect(find.text('Searched cancelled orders only'), findsOne);
      await app.say('Search all orders');
      expect(app.listed.single.id, o.id);
    });

    testWidgets('views show what they say', (tester) async {
      final app = await admin(tester, path: Paths.adminOrders);
      await app.say('Late');
      expect(find.text('No late orders'), findsOne);
      // Two deliveries are past their time by then.
      await tester.pump(const Duration(minutes: 12));
      await app.settle();
      expect(app.listed, isNotEmpty);
      expect(app.listed.where((o) => !o.lateBy(app.time)), isEmpty);
      expect(find.textContaining('min late'), findsWidgets);
      await app.say('Counter');
      expect(app.listed.where((o) => !o.isCounter), isEmpty);
      await app.say('Open');
      expect(app.listed.where((o) => !o.status.isOpen), isEmpty);
      await app.say('Refunded');
      expect(app.listed, isNotEmpty);
      expect(app.listed.where((o) => !o.refunded.isPositive), isEmpty);
      expect(find.textContaining('refunded'), findsWidgets);
    });

    testWidgets('a day of the calendar has its own list', (tester) async {
      final app = await admin(tester, path: Paths.adminOrders);
      await app.press(round('Select date'));
      await app.press(find.descendant(of: find.byType(SalesMonth), matching: find.text('10')));
      final day = DateTime(2026, 6, 10);
      final (:orders, :sales) = app.countedOn(day);
      expect(app.listed, isNotEmpty);
      expect(app.listed.where((o) => !DateUtils.isSameDay(o.createdAt, day)), isEmpty);
      expect(find.text('Wed, 10 Jun'), findsOne);
      expect(find.text('$orders orders'), findsOne);
      expect(tester.widget<RollingMoney>(find.byType(RollingMoney).first).value, whole(sales));

      // The words and the views go on working within the day.
      final one = app.listed.last;
      await app.search(one.number);
      expect(app.listed.single.id, one.id);
      await app.press(round('Tue, 9 Jun'));
      expect(app.listed, isEmpty);
      await app.say('Clear search');
      expect({for (final o in app.listed) dayOf(o.createdAt)}, {DateTime(2026, 6, 9)});
      await app.press(round('All days'));
      expect(dayOf(app.listed.first.createdAt), DateTime(2026, 6, 18));
      expect(round('All days'), findsNothing);
    });

    testWidgets('a new one comes in on top, and the day adds up', (tester) async {
      final app = await admin(tester, path: Paths.adminOrders);
      final o = app.place();
      await app.settle();
      expect(app.listed.first.id, o.id);
      final today = tester.widget<RollingMoney>(find.byType(RollingMoney).first);
      expect(today.value, whole(app.sold));
      app.as('usr_ravi', 'acceptOrder', {'id': o.id});
      await app.settle();
      expect(app.listed.first.status, OrderStatus.accepted);
    });

    testWidgets('older ones are fetched when somebody asks', (tester) async {
      final app = await admin(
        tester,
        path: Paths.adminOrders,
        prepare: (db) {
          db.put(Col.users, db.get(Col.users, 'usr_nandini').copyWith(createdAt: DateTime(2025)));
          final some = db
              .all(Col.orders)
              .firstWhere((o) => o.status == OrderStatus.delivered && !o.isCounter);
          db.put(Col.orders, _moved(some, 'ord_old', DateTime(2026, 1, 20)));
        },
      );
      await app.search('P-0007');
      expect(app.listed, isEmpty);
      await app.say('Show older orders');
      expect(app.listed.single.id, 'ord_old');
      await app.press(find.byType(OrderTile));
      expect(find.text('P-0007'), findsOne);
    });
  });

  group('one order', () {
    Future<TestApp> open(WidgetTester tester, bool Function(Order o) which) async {
      final app = await admin(tester);
      await app.push(Paths.adminOrder(app.one(which).id));
      return app;
    }

    testWidgets('gives back what one item cost, then the rest', (tester) async {
      final app = await admin(tester);
      final o = app.one(
        (o) =>
            o.status == OrderStatus.delivered &&
            !o.isCounter &&
            o.refunded.isZero &&
            o.lines.length > 1 &&
            o.lines.first.qty == 1,
      );
      final wallet = app.wallet(o.customer.id);
      await app.push(Paths.adminOrder(o.id));
      await app.say('Refund');
      await app.say('Refund');
      expect(find.text('Enter an amount'), findsOne);
      expect(find.text('Enter a reason'), findsOne);
      await app.type('Amount', '99999');
      await app.say('Refund ₹99,999');
      expect(find.text('Up to ${o.bill.total} can be refunded'), findsOne);
      expect(app.at(o.id).refunded, Money.zero);

      final first = app.worthOf(o, o.lines.first);
      await app.press(
        find.descendant(of: find.byType(ChoiceChips<int>), matching: find.text(o.lines.first.name)),
      );
      await app.say('Wrong item');
      await app.say('Refund $first');
      expect(app.at(o.id).refunded, first);
      expect(app.wallet(o.customer.id), wallet + first);
      expect(find.text('$first refunded to the wallet'), findsWidgets);

      await app.settle(5000);
      await app.say('Refund');
      await app.say('Full amount');
      await app.say('Arrived too late');
      await app.say('Refund ${o.bill.total - first}');
      expect(app.at(o.id).refunded, o.bill.total);
      expect(app.wallet(o.customer.id), wallet + o.bill.total);
      expect(find.text('Refund'), findsNothing);
      // Both stand on the page, with what for and by whom.
      await app.top();
      expect(tester.widget<RefundList>(find.byType(RefundList)).order.refunds, hasLength(2));
      expect(find.text('$first refunded to the wallet'), findsWidgets);
      expect(find.text('Wrong item: ${o.lines.first.name}'), findsOne);
      expect(find.text('${o.bill.total - first} refunded to the wallet'), findsWidgets);
      expect(find.text('Arrived too late'), findsOne);
      expect(find.text('Today, 11:20 am, by ${app.me.name}'), findsNWidgets(2));
    });

    testWidgets('a pack goes back once, in cash if that suits better', (tester) async {
      final app = await open(
        tester,
        (o) =>
            o.status == OrderStatus.delivered &&
            !o.isCounter &&
            o.refunded.isZero &&
            o.payMethod == PayMethod.upi &&
            o.lines.length > 1 &&
            o.lines.first.qty == 1,
      );
      final o = app.at(app.path.split('/').last), line = o.lines.first;
      final wallet = app.wallet(o.customer.id);
      await app.say('Refund');
      // The wallet comes first, then the way it was paid.
      expect(
        [
          for (final way
              in tester.widget<ChoiceChips<RefundWay>>(find.byType(ChoiceChips<RefundWay>)).options)
            way.value,
        ],
        [RefundWay.wallet, RefundWay.upi, RefundWay.cash],
      );
      expect(find.text('Reaches the wallet at once'), findsOne);
      // It was at somebody's home, so nobody is asked about the shelf.
      expect(find.text('Back in stock'), findsNothing);
      final chip = find.descendant(
        of: find.byType(ChoiceChips<int>),
        matching: find.text(line.name),
      );
      await app.press(chip);
      expect(find.text('Back in stock'), findsNothing);
      await app.say('Cash');
      expect(find.text('Pay in cash, then confirm'), findsOne);
      await app.say('Wrong item');
      final back = app.worthOf(o, line);
      await app.say('Refund $back');
      expect(find.text('$back refunded in cash'), findsWidgets);
      expect(app.wallet(o.customer.id), wallet);
      final refund = app.at(o.id).refunds.single;
      expect((refund.how, refund.amount, refund.restocked), (RefundWay.cash, back, false));
      expect(refund.items.single.productId, line.productId);

      // That pack is gone. The rest can still go back.
      await app.settle(5000);
      await app.say('Refund');
      expect(chip, findsNothing);
      expect(find.text('Up to ${o.bill.total - back}, $back already refunded'), findsOne);
    });

    testWidgets('a sale at the counter goes back over the counter', (tester) async {
      final app = await admin(tester);
      final sale = app.sell(), line = sale.lines.single;
      int stock() => app.all.get(Col.products, line.productId).batches.fold(0, (n, b) => n + b.qty);
      final before = stock();
      await app.push(Paths.adminOrder(sale.id));
      await app.say('Refund');
      // Nobody has a wallet here, and the money lies in the drawer.
      expect(find.text('Wallet'), findsNothing);
      expect(find.text('Pay in cash, then confirm'), findsOne);
      expect(find.text('Arrived too late'), findsNothing);
      expect(find.text('Back in stock'), findsNothing, reason: 'nothing is chosen yet');
      await app.say('Full amount');
      expect(find.text('Only sealed packs that never left the shop'), findsOne);
      expect(tester.widget<SwitchRow>(find.byType(SwitchRow)).value, isFalse);
      await app.say('Back in stock');
      await app.say('Not needed');
      await app.say('Refund ${sale.bill.total}');
      final refund = app.at(sale.id).refunds.single;
      expect((refund.how, refund.restocked), (RefundWay.cash, true));
      expect(refund.items.single.qty, line.qty);
      expect(stock(), before + line.qty);
      expect(find.text('Refund'), findsNothing);
      await app.top();
      expect(find.textContaining('back in stock'), findsOne);
    });

    testWidgets('what was in the fridge is not sold again', (tester) async {
      final app = await admin(tester);
      final cold = app.all.all(Col.products).firstWhere((p) => p.cold);
      final other = app.all.get(Col.products, 'vitamin-c-500');
      final sale = app._newest(
        () => app.as('usr_ravi', 'counterSale', {
          'items': [
            for (final p in [cold, other]) CartItem(productId: p.id, qty: 1).toJson(),
          ],
          'method': 'upi',
          'customerName': 'Meera Nair',
          'customerPhone': '',
          'patientName': 'Meera Nair',
          'rxChecked': true,
          'doctorName': 'Dr. S. Rao',
          'doctorAddress': '12 Hill Road',
        }),
      );
      int stock(Product p) =>
          app.all.get(Col.products, p.id).batches.fold(0, (n, batch) => n + batch.qty);
      final before = (stock(cold), stock(other));
      SwitchRow shelf() => tester.widget(find.byType(SwitchRow));
      Finder chip(Product p) =>
          find.descendant(of: find.byType(ChoiceChips<int>), matching: find.text(p.name));

      await app.push(Paths.adminOrder(sale.id));
      await app.say('Refund');
      await app.press(chip(other));
      await app.say('Back in stock');
      expect(shelf().value, isTrue);
      // The answer was about other packs than these.
      await app.press(chip(cold));
      expect(find.text('${cold.name} cannot be sold again'), findsOne);
      expect((shelf().value, shelf().onChanged), (false, null));
      await app.say('Damaged pack');
      await app.press(find.textContaining(RegExp('^Refund ₹')));
      final refund = app.at(sale.id).refunds.single;
      expect((refund.restocked, refund.items.length), (false, 2));
      expect((stock(cold), stock(other)), before);
    });

    testWidgets('an item goes back for what was paid, not for its price', (tester) async {
      // Three packs of one thing and one of another, with a coupon.
      final app = await open(
        tester,
        (o) =>
            o.status == OrderStatus.delivered &&
            o.bill.couponCode == 'CARE15' &&
            o.lines.length == 2 &&
            o.lines.first.qty == 3,
      );
      final o = app.at(app.path.split('/').last);
      final [wipes, zinc] = o.lines;
      await app.say('Refund');
      Money? amount() => tester.widget<MoneyField>(find.byType(MoneyField)).value;
      String? helper() => tester.widget<MoneyField>(find.byType(MoneyField)).helper;

      await app.say(zinc.name);
      expect(amount(), app.worthOf(o, zinc));
      expect(amount()! < zinc.total, isTrue);
      expect(helper(), 'Paid ${amount()} with CARE15');

      await app.say('3 x ${wipes.name}');
      // All of the items together are the goods. What it cost to bring them stays.
      final goods = (o.bill.subtotal - o.bill.couponOff).round();
      expect(amount(), goods);
      expect(helper(), 'Paid $goods with CARE15');
      expect(goods < o.bill.total, isTrue);

      // Only one of the three was broken.
      expect(find.text('Packs of ${wipes.name}'), findsOne);
      await app.say('1');
      expect(amount()! < goods, isTrue);
      await app.say(zinc.name);
      final one = app.worthOf(o, wipes, 1);
      expect(amount(), one);
      await app.say('Damaged pack');
      await app.say('Refund $one');
      expect(app.at(o.id).refunded, one);
      expect(app.at(o.id).packsLeft(wipes), 2);
      expect(app.at(o.id).payStatus, PayStatus.paid);

      // All of it is another thing than single items.
      await app.settle(5000);
      await app.say('Refund');
      await app.say(zinc.name);
      await app.say('Full amount');
      expect(amount(), o.bill.total - one);
      expect(find.text('2 x ${wipes.name}'), findsOne);
      await app.say(zinc.name);
      expect(amount(), app.worthOf(app.at(o.id), zinc));
      await app.say(zinc.name);
      expect(amount(), isNull);
    });

    testWidgets('a refund that got lost is sent again word for word', (tester) async {
      final app = await admin(tester);
      final o = app.one(
        (o) => o.status == OrderStatus.delivered && !o.isCounter && o.refunded.isZero,
      );
      final line = _BadLine(app.backend)..lost = 1;
      app.container.read(backendProvider.notifier).use(line).ignore();
      await app.settle();
      await app.push(Paths.adminOrder(o.id));
      await app.say('Refund');
      await app.say('Full amount');
      await app.say('Damaged pack');
      await app.say('Refund ${o.bill.total}');
      expect(app.at(o.id).refunded, Money.zero);
      expect(find.textContaining('No connection'), findsOne);
      await app.settle(5000);
      await app.say('Refund ${o.bill.total}');
      expect(app.at(o.id).refunded, o.bill.total);
      final sent = [...line.calls.where((c) => c.$1 == 'refundOrder')];
      expect(sent, hasLength(2));
      expect(sent.last.$2, sent.first.$2);
    });

    testWidgets('gets a rider, and shows the road once they leave', (tester) async {
      final app = await open(tester, (o) => o.status == OrderStatus.packed && o.rider == null);
      final id = app.path.split('/').last;
      expect(find.text('Packed, no rider yet'), findsOne);
      await app.say('Assign rider');
      await app.say('Santhosh Naik');
      expect(app.at(id).rider!.id, 'usr_santhosh');
      expect(find.text('Packed, waiting for Santhosh'), findsOne);
      expect(find.byType(LiveMap), findsNothing);
      app.as('usr_santhosh', 'pickUp', {'id': id, 'code': app.at(id).pickupCode});
      await app.settle();
      expect(find.text('On the way with Santhosh'), findsOne);
      expect(find.byType(LiveMap), findsOne);
      expect(find.text('Call Santhosh'), findsOne);
      app.as('usr_santhosh', 'arrive', {'id': id});
      await app.settle();
      expect(find.text('Santhosh is at the door'), findsOne);
      app.as('usr_santhosh', 'deliver', {
        'id': id,
        'code': app.at(id).deliveryCode,
        'paidBy': 'cash',
      });
      await app.settle();
      expect(find.textContaining('Delivered in'), findsOne);
      expect(find.byType(LiveMap), findsNothing);
    });

    testWidgets('is cancelled with a reason', (tester) async {
      final app = await open(tester, (o) => o.status == OrderStatus.accepted);
      final id = app.path.split('/').last;
      await app.say('Cancel order');
      await app.say('Out of stock');
      await app.say('Cancel order');
      expect(app.at(id).status, OrderStatus.cancelled);
      expect(find.text('Cancel order'), findsNothing);
      await app.top();
      expect(find.text('Cancelled'), findsWidgets);
      expect(find.text('Out of stock'), findsWidgets);
    });

    testWidgets('a delivery is closed when the rider cannot be reached', (tester) async {
      final app = await open(tester, (o) => o.status == OrderStatus.pickedUp);
      final id = app.path.split('/').last;
      await app.say('Close delivery');
      await app.say('Rider cannot be reached');
      await app.say('Close delivery');
      expect(app.at(id).status, OrderStatus.returned);
      // The bag is on its way until the shop has unpacked it.
      await app.top();
      expect(find.text(bringsBackWords(app.at(id))), findsOne);
      expect(find.text('Unpack bag'), findsOne);
      app.as('usr_ravi', 'bagIsBack', {'id': id, 'waste': const <String>[]});
      await app.settle();
      expect(find.text('Unpack bag'), findsNothing);
      expect(find.text('Returned'), findsWidgets);
    });

    testWidgets('carries a note to the customer', (tester) async {
      final app = await open(tester, (o) => o.status == OrderStatus.pickedUp);
      final id = app.path.split('/').last;
      await app.say('Note to customer');
      await tester.enterText(find.byType(EditableText).last, 'Your syrup has a new box');
      await app.settle();
      await app.say('Send');
      expect(app.at(id).shopNote, 'Your syrup has a new box');
      expect(find.text('Your syrup has a new box'), findsOne);
    });

    testWidgets('says who did what, and leads to them', (tester) async {
      final app = await open(tester, (o) => o.status == OrderStatus.pickedUp);
      final o = app.at(app.path.split('/').last);
      await app.press(find.text(o.customer.name).first);
      expect(app.path, Paths.adminPerson(o.customer.id));
      app.router.pop();
      await app.settle();
      await app.press(find.text(o.rider!.name).first);
      expect(app.path, Paths.adminPerson(o.rider!.id));
      app.router.pop();
      await app.settle();
      await app.see(find.text('Ravi Shenoy'));
    });

    testWidgets('a sale at the counter can be undone for a day', (tester) async {
      final app = await admin(tester);
      final sale = app.sell();
      await app.push(Paths.adminOrder(sale.id));
      expect(find.text('Sold at the counter'), findsWidgets);
      expect(find.text('Refund'), findsOne);
      await app.say('Undo sale');
      await app.say('Wrong item');
      await app.say('Undo sale');
      expect(app.at(sale.id).status, OrderStatus.cancelled);
      expect(find.text('Undo sale'), findsNothing);
      // All of the money is back already.
      expect(find.text('Refund'), findsNothing);
      final money = '${sale.bill.total} refunded ${RefundWay.of(sale.payMethod).phrase}';
      await app.top();
      expect(find.text('Sale undone'), findsOne);
      expect(find.text(money), findsOne);
      // The story below says the same. This sale has no wallet behind it, so nothing may promise one.
      final story = find.byType(OrderTimeline);
      await app.see(story);
      await tester.ensureVisible(story);
      await app.settle();
      for (final words in ['Sale undone', 'Wrong item', money]) {
        expect(find.descendant(of: story, matching: find.text(words)), findsOne);
      }
      expect(find.textContaining('in the wallet'), findsNothing);
    });

    testWidgets('keeps the prescription and the codes out of sight', (tester) async {
      late String id;
      final app = await admin(
        tester,
        prepare: (db) {
          final o = db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
          id = o.id;
          db.put(
            Col.orders,
            o.copyWith(
              patientName: 'Kamala Private',
              doctorName: 'Dr Secret',
              checkedBy: 'Somebody Else',
              prescriptionId: () => 'rx_1',
            ),
          );
        },
      );
      await app.push(Paths.adminOrder(id));
      for (final words in ['Kamala', 'Secret', 'Somebody Else', app.at(id).deliveryCode!]) {
        expect(find.textContaining(words, skipOffstage: false), findsNothing, reason: words);
      }
    });

    testWidgets('one that is gone', (tester) async {
      final app = await admin(tester);
      await app.push(Paths.adminOrder('gone'));
      expect(find.text('Order not found'), findsOne);
      await app.say('All orders');
      expect(app.path, Paths.adminOrders);
    });
  });

  group('people', () {
    testWidgets('who asks to join is let in right there', (tester) async {
      final app = await admin(tester, path: Paths.adminPeople);
      expect(find.text('Approvals'), findsOne);
      await app.press(find.text('Approve').first);
      expect(app.who('usr_divya').status, UserStatus.active);
      expect(find.text('Divya approved'), findsOne);
      expect(find.text('Approve'), findsOne);
      await app.settle(5000);
      await app.say('Staff');
      expect(find.text('Divya Kulkarni'), findsOne);
    });

    testWidgets('who is rejected is asked about first, and can still be let in', (tester) async {
      final app = await admin(tester, path: Paths.adminPeople);
      await app.press(find.text('Reject').first);
      await app.say('Cancel');
      expect(app.who('usr_divya').status, UserStatus.pending);
      await app.press(find.text('Reject').first);
      await app.press(find.widgetWithText(CapsuleButton, 'Reject'));
      expect(app.who('usr_divya').status, UserStatus.blocked);
      expect(find.text('Divya rejected'), findsOne);
      expect(find.text('Divya Kulkarni'), findsNothing);
      await app.settle(5000);

      // It is off the list of things to do.
      await app.go(Paths.adminHome);
      await app.press(find.textContaining('See all'));
      expect(find.text('Approve Divya Kulkarni'), findsNothing);
      expect(find.text('Approve Mohit Verma'), findsOne);

      await app.go(Paths.adminPeople);
      await app.say('Staff');
      expect(find.text('Rejected'), findsOne);
      await app.say('Divya Kulkarni');
      await app.say('Approve');
      expect(app.who('usr_divya').status, UserStatus.active);
    });

    testWidgets('are found among everybody', (tester) async {
      final app = await admin(tester, path: Paths.adminPeople);
      await app.search('ravi');
      expect(find.text('Ravi Shenoy'), findsOne);
      expect(find.text('Shopkeeper'), findsOne);
      expect(find.text('1 result'), findsOne);
      expect(find.text('Customers'), findsNothing, reason: 'the search looks everywhere');
      final zoya = app.who('usr_zoya');
      await app.search(zoya.phone);
      final row = find.widgetWithText(PanelRow, zoya.name);
      expect(
        find.descendant(of: row, matching: find.text(phoneLabel(zoya.phone))),
        findsOne,
        reason: 'that is what matched',
      );
      await app.say(zoya.name);
      expect(app.path, Paths.adminPerson('usr_zoya'));
      app.router.pop();
      await app.settle();
      await app.search('nobody here');
      await app.say('Clear search');
      expect(find.text('Customers'), findsWidgets);
    });

    testWidgets('riders say what they are doing', (tester) async {
      final app = await admin(tester, path: Paths.adminPeople);
      await app.say('Riders');
      expect(find.text('1 order'), findsNWidgets(2));
      expect(find.text('Free'), findsOne);
      expect(find.text('3 on duty'), findsOne);
      await app.say('Add rider');
      expect(app.path, Paths.newStaff);
    });
  });

  group('one person', () {
    Future<TestApp> open(WidgetTester tester, String id) async {
      final app = await admin(tester);
      await app.push(Paths.adminPerson(id));
      return app;
    }

    testWidgets('a wallet is credited with a reason', (tester) async {
      final app = await open(tester, 'usr_zoya');
      final before = app.wallet('usr_zoya');
      await app.say('Add credit');
      await app.press(find.widgetWithText(CapsuleButton, 'Add credit').last);
      expect(find.text('Enter an amount'), findsOne);
      expect(find.text('Enter a reason'), findsOne);
      await app.type('Amount', '6000');
      await app.say('Add ₹6,000');
      expect(find.text('Up to ₹5,000 at once'), findsOne);
      expect(app.wallet('usr_zoya'), before);
      await app.say('₹100');
      await app.say('Sorry for the delay');
      await app.say('Add ₹100');
      expect(app.wallet('usr_zoya'), before + rs(100));
      expect(find.text("₹100 added to Zoya's wallet"), findsOne);
      expect(find.text('+₹100', skipOffstage: false), findsWidgets);
    });

    testWidgets('gets a new password that is shown once', (tester) async {
      final shared = catchShares();
      final app = await open(tester, 'usr_zoya');
      String shown() => tester.widget<PasswordWords>(find.byType(PasswordWords)).password;
      await app.say('Reset password');
      final first = shown();
      await app.press(round('Another password'));
      final password = shown();
      expect(password, isNot(first));
      await app.say('Set password');
      expect(shown(), password);
      expect(round('Another password'), findsNothing);
      expect(app.backend.engine.signIn(app.who('usr_zoya').phone, password).id, 'usr_zoya');
      await app.say('Share');
      expect(shared.single.text, contains(password));
      await app.say('Done');
      expect(find.byType(PasswordWords), findsNothing);
    });

    testWidgets('is blocked after a warning, and let in again', (tester) async {
      final app = await open(tester, 'usr_zoya');
      await app.say('Block Zoya');
      expect(find.textContaining('cannot use the app until you unblock them'), findsOne);
      await app.say('Cancel');
      expect(app.who('usr_zoya').status, UserStatus.active);
      await app.say('Block Zoya');
      await app.say('Block');
      expect(app.who('usr_zoya').status, UserStatus.blocked);
      await app.settle(5000);
      await app.top();
      expect(find.text('Blocked'), findsWidgets);
      await app.say('Unblock Zoya');
      expect(app.who('usr_zoya').status, UserStatus.active);
    });

    testWidgets('blocking a rider says what becomes of the delivery', (tester) async {
      final app = await open(tester, 'usr_faizan');
      final carried = app.one((o) => o.status.isOpen && o.rider?.id == 'usr_faizan');
      expect(find.text('Current orders'), findsOne);
      await app.say('Block Faizan');
      expect(find.textContaining('1 delivery on the way is closed'), findsOne);
      await app.say('Block anyway');
      expect(app.at(carried.id).status, OrderStatus.returned);
      expect(find.text('Current orders'), findsNothing);
      // What is open comes before letting him in again.
      expect(app.who('usr_faizan').status, UserStatus.blocked);
      await app.settle(5000);
      await app.press(find.widgetWithText(PanelRow, 'Unblock Faizan'));
      expect(app.who('usr_faizan').status, UserStatus.active);
    });

    testWidgets('a rider settles up before somebody blocks them', (tester) async {
      final app = await open(tester, 'usr_faizan');
      Money due(LedgerKind kind) => Money(balanceOf(app.all, 'usr_faizan', kind));
      final cash = due(LedgerKind.cash), pay = due(LedgerKind.earning);
      await app.say('Block Faizan');
      for (final (what, amount) in [('To collect', cash), ('To pay', pay)]) {
        expect(find.text(what), findsNWidgets(2), reason: 'on the page and in the question');
        expect(find.text('$amount'), findsWidgets);
      }
      await app.say('Settle up first');
      expect(find.text('Settle up'), findsWidgets);
      await app.say(settleWords(cash: cash, pay: pay));
      expect((due(LedgerKind.cash), due(LedgerKind.earning)), (Money.zero, Money.zero));
      // It goes on with the question, and the money is no longer part of it.
      expect(app.who('usr_faizan').status, UserStatus.active);
      expect(find.text('Block anyway'), findsNothing);
      await app.say('Block');
      expect(app.who('usr_faizan').status, UserStatus.blocked);
    });

    testWidgets('who asked to join is approved or rejected', (tester) async {
      final app = await open(tester, 'usr_mohit');
      expect(find.text('Approve only people you know'), findsOne);
      await app.say('Reject');
      await app.say('Cancel');
      expect(app.who('usr_mohit').status, UserStatus.pending);
      await app.say('Reject');
      await app.say('Reject');
      expect(app.who('usr_mohit').status, UserStatus.blocked);
      app.router.pop();
      await app.settle(5000);
      // Never let in, so it is not "unblock" when the answer changes.
      await app.push(Paths.adminPerson('usr_mohit'));
      expect(find.textContaining('Unblock'), findsNothing);
      await app.say('Approve');
      expect(app.who('usr_mohit').status, UserStatus.active);
      app.router.pop();
      await app.settle(5000);
      await app.push(Paths.adminPerson('usr_divya'));
      await app.say('Approve');
      expect(app.who('usr_divya').status, UserStatus.active);
      expect(find.text('Call Divya'), findsOne);
    });

    testWidgets('a rider with what they hold and what they earned', (tester) async {
      final app = await open(tester, 'usr_faizan');
      expect(find.text('Trips'), findsOne);
      final amounts = [
        for (final row in tester.widgetList<RollingMoney>(
          find.byType(RollingMoney, skipOffstage: false),
        ))
          row.value,
      ];
      expect(
        amounts,
        containsAll([
          Money(balanceOf(app.all, 'usr_faizan', LedgerKind.cash)),
          Money(balanceOf(app.all, 'usr_faizan', LedgerKind.earning)),
        ]),
      );
      // Both in one go, right here.
      await app.say('Settle up');
      Money due(LedgerKind kind) => Money(balanceOf(app.all, 'usr_faizan', kind));
      await app.say(settleWords(cash: due(LedgerKind.cash), pay: due(LedgerKind.earning)));
      expect(balanceOf(app.all, 'usr_faizan', LedgerKind.cash), 0);
      expect(balanceOf(app.all, 'usr_faizan', LedgerKind.earning), 0);
      expect(find.text('Settle up'), findsNothing);
      expect(find.text('Paid today'), findsOne);
    });

    testWidgets('a customer with orders and points', (tester) async {
      final app = await open(tester, 'usr_ananya');
      final orders = app.all.all(Col.orders).where((o) => o.customer.id == 'usr_ananya');
      expect(app.listed, hasLength(3));
      await app.press(find.text('Show more').first);
      await app.press(find.byType(OrderTile).first);
      expect(
        app.path,
        Paths.adminOrder(orders.reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b).id),
      );
      app.router.pop();
      await app.settle();
      await app.press(
        find.descendant(of: find.byType(CapsuleTabs<LedgerKind>), matching: find.text('Points')),
      );
      final shown = tester.widget<LedgerPanel>(find.byType(LedgerPanel)).entries;
      expect({for (final e in shown) (e.userId, e.kind)}, {('usr_ananya', LedgerKind.points)});
    });

    testWidgets('the log says what they did, and what was done for them', (tester) async {
      final app = await admin(tester);
      final sale = app.sell();
      app
        ..as('usr_ravi', 'cancelOrder', {'id': sale.id, 'reason': 'Wrong item'})
        ..as(app.me.id, 'creditWallet', {
          'userId': 'usr_zoya',
          'amount': rs(100).minor,
          'reason': 'Sorry for the delay',
        });
      String first() => tester
          .widget<Text>(
            find.descendant(of: find.byType(LogEntry).first, matching: find.byType(Text)).first,
          )
          .textSpan!
          .toPlainText();

      Future<void> toLog() => tester.scrollUntilVisible(
        find.byType(ActivityPanel),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      // It is his page, so his lines do without his name. They lead to what they are about.
      await app.push(Paths.adminPerson('usr_ravi'));
      await toLog();
      expect(first(), 'Undid counter sale ${sale.number}, ${sale.bill.total}');
      await app.press(find.byType(LogEntry).first);
      expect(app.path, Paths.adminOrder(sale.id));
      await toLog();
      expect(first(), startsWith('Ravi Shenoy undid'));
      expect(
        find.descendant(
          of: find.byType(LogEntry),
          matching: find.byIcon(Icons.chevron_right_rounded),
        ),
        findsNothing,
      );

      app.router.go(Paths.adminPerson('usr_zoya'));
      await app.settle();
      await toLog();
      expect(first(), 'You gave ${app.all.get(Col.users, 'usr_zoya').name} ₹100 in the wallet');
      expect(
        find.descendant(
          of: find.byType(LogEntry),
          matching: find.byIcon(Icons.chevron_right_rounded),
        ),
        findsNothing,
      );
    });

    testWidgets('nobody blocks themselves', (tester) async {
      final app = await admin(tester);
      await app.push(Paths.adminPerson(app.me.id));
      expect(find.text('You'), findsOne);
      expect(find.text('Reset password'), findsNothing);
      expect(find.textContaining('Block '), findsNothing);
      expect(find.textContaining('Call '), findsNothing);
    });

    testWidgets('one that is gone', (tester) async {
      final app = await admin(tester);
      await app.push(Paths.adminPerson('gone'));
      expect(find.text('Account not found'), findsOne);
      await app.say('All people');
      expect(app.path, Paths.adminPeople);
    });
  });

  group('a new team member', () {
    Future<TestApp> open(WidgetTester tester) async {
      final app = await admin(tester, path: Paths.adminPeople);
      await app.press(round('Add staff'));
      return app;
    }

    testWidgets('gets an account and a card to take along', (tester) async {
      final shared = catchShares();
      final app = await open(tester);
      await app.say('Support');
      await app.type('Full name', 'Leela Nair');
      await app.type('Mobile number', '55501 77777');
      await app.say('Create account');
      expect(find.text('Account created'), findsOne);
      expect(find.text('55501 77777'), findsOne);
      final password = tester.widget<PasswordWords>(find.byType(PasswordWords)).password;
      final made = app.all.all(Col.users).firstWhere((u) => u.name == 'Leela Nair');
      expect((made.role, made.status), (Role.support, UserStatus.active));
      expect(app.backend.engine.signIn('55501 77777', password).id, made.id);
      await app.say('Share');
      expect(shared.single.text, allOf(contains(password), contains('Leela Nair')));
      await app.say('View profile');
      expect(app.path, Paths.adminPerson(made.id));
    });

    testWidgets('can be copied into any chat', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final app = await open(tester);
      await app.type('Full name', 'Leela Nair');
      await app.type('Mobile number', '55501 77777');
      await app.say('Create account');
      await app.say('Copy');
      final password = tester.widget<PasswordWords>(find.byType(PasswordWords)).password;
      expect(copied, allOf(contains('55501 77777'), contains(password)));
      expect(find.text('Copied'), findsOne);
    });

    testWidgets('a number that is taken is said where it was typed', (tester) async {
      final app = await open(tester);
      final people = app.all.all(Col.users).length;
      await app.say('Create account');
      expect(app.all.all(Col.users), hasLength(people));
      await app.type('Full name', 'Leela Nair');
      await app.type('Mobile number', app.who('usr_zoya').phone);
      await app.say('Create account');
      expect(find.text('This number already has an account'), findsOne);
      expect(app.all.all(Col.users), hasLength(people));
      await app.type('Mobile number', '55501 77777');
      expect(find.text('This number already has an account'), findsNothing);
      await app.say('Create account');
      expect(app.all.all(Col.users), hasLength(people + 1));
    });

    testWidgets('one after the other', (tester) async {
      final app = await open(tester);
      await app.type('Full name', 'Leela Nair');
      await app.type('Mobile number', '55501 77777');
      await app.say('Create account');
      String password() => tester.widget<PasswordWords>(find.byType(PasswordWords)).password;
      final first = password();
      await app.say('Add another');
      expect(find.text('Leela Nair'), findsNothing);
      await app.type('Full name', 'Joseph Mathew');
      await app.type('Mobile number', '55501 66666');
      await app.say('Create account');
      expect(password(), isNot(first));
    });

    testWidgets('nothing typed is lost by accident', (tester) async {
      final app = await open(tester);
      await app.type('Full name', 'Leela');
      await app.press(round('Back'));
      await app.say('Keep editing');
      expect(find.text('Leela'), findsOne);
      await app.press(round('Back'));
      await app.say('Leave');
      expect(app.path, Paths.adminPeople);
    });
  });

  group('long names and huge amounts fit on a small phone', () {
    /// Everything there is to see on a page, so that nothing can overflow unseen.
    Future<void> scroll(TestApp app) async {
      for (var i = 0; i < 14; i++) {
        await app.tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, -420),
          warnIfMissed: false,
        );
        await app.settle(150);
      }
    }

    for (final (size, text) in const [(Size(320, 640), 1.0), (Size(320, 640), 2.0), (phone, 1.3)]) {
      testWidgets('${size.width.round()} wide, text x$text', (tester) async {
        final app = await startApp(
          tester,
          role: Role.admin,
          prepare: stretch,
          size: size,
          text: text,
        );
        await scroll(app);
        await app.go(Paths.adminOrders);
        await scroll(app);
        await app.go(Paths.adminPeople);
        await scroll(app);
        for (final path in [
          for (final status in [
            OrderStatus.placed,
            OrderStatus.packed,
            OrderStatus.pickedUp,
            OrderStatus.delivered,
          ])
            Paths.adminOrder(app.one((o) => o.status == status && !o.isCounter).id),
          Paths.adminOrder(app.one((o) => o.isCounter).id),
          for (final id in ['usr_ananya', 'usr_faizan', 'usr_mohit', 'usr_ravi'])
            Paths.adminPerson(id),
          Paths.newStaff,
        ]) {
          await app.push(path);
          await scroll(app);
          app.router.pop();
          await app.settle();
        }
      });
    }
  });
}
