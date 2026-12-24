import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/local_backend.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/features/admin/person_screen.dart';
import 'package:pillion/features/admin/widgets/activity.dart';
import 'package:pillion/features/admin/widgets/figures.dart';
import 'package:pillion/features/admin/widgets/needs.dart';
import 'package:pillion/features/admin/widgets/new_password.dart';
import 'package:pillion/features/admin/widgets/order_views.dart';
import 'package:pillion/features/admin/widgets/people_facts.dart';
import 'package:pillion/features/admin/widgets/people_views.dart';
import 'package:pillion/features/admin/widgets/pulse.dart';
import 'package:pillion/features/admin/widgets/refund_sheet.dart';
import 'package:pillion/features/admin/widgets/sales_panels.dart';
import 'package:pillion/features/admin/widgets/words.dart';
import 'package:pillion/features/common/order_parts.dart';
import 'package:pillion_core/pillion_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';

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
  String phone = '55500 11111',
  DateTime? joined,
}) => AppUser(
  id: 'usr_${name.split(' ').first.toLowerCase()}',
  role: role,
  name: name,
  phone: phone,
  status: status,
  createdAt: joined ?? ago(60),
);

Figures figures(Iterable<Order> orders, {Period period = Period.today, List<AppUser>? people}) =>
    Figures.of(period: period, now: now, orders: orders, people: people ?? const []);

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
      expect(f.slices[f.current].start.hour, 11);
      expect(f.compared, '₹300 more than by this time last Thursday');
    });

    test('a pharmacy in its first week has nothing to compare with', () {
      final f = figures([order(ago(0)), order(ago(6))]);
      expect(f.before, null);
      expect(f.runningBefore, null);
      expect(f.trail, hasLength(1));
      expect(f.compared, 'Compared with last week after the first 7 days');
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
      expect(f.compared, '₹17 less than in the 7 days before');
    });

    test('30 days say what a day brings until there are 30 more to compare with', () {
      final f = figures([
        order(ago(0), rupees: 1000),
        order(ago(29), rupees: 2000),
        order(ago(45)),
      ], period: Period.month);
      expect(f.total.sales, rs(3000));
      expect(f.before, null);
      expect(f.slices, hasLength(30));
      expect(f.compared, '₹100 a day on average');
    });

    test('equal and empty days are said in words', () {
      final old = order(ago(20));
      expect(
        figures([old, order(ago(0)), order(ago(7))]).compared,
        'As much as by this time last Thursday',
      );
      expect(figures([old, order(ago(0))]).compared, 'Nothing was sold by this time last Thursday');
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

    test('busy hours count everything that came in, cancelled or not', () {
      final orders = [
        order(ago(0, 9)),
        order(ago(0, 9, 30), status: OrderStatus.cancelled),
        order(ago(6, 12)),
        order(ago(7, 11, 21)),
        order(ago(7, 11, 20)),
        order(ago(20, 15)),
      ];
      int all(Figures f) => f.busy.expand((day) => day).fold(0, (a, b) => a + b);
      final week = figures(orders, period: Period.week);
      expect(all(week), 4);
      expect(week.busy[DateTime.thursday - 1][9 - week.firstHour], 2);
      expect(week.busy[DateTime.friday - 1][12 - week.firstHour], 1);
      expect(all(figures(orders, period: Period.month)), 6);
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

    test('best products come by what they brought in', () {
      final f = figures([
        order(ago(0), lines: [line('Syrup', qty: 2, price: 90), line('Plaster', qty: 9, price: 5)]),
        order(ago(0), counter: true, lines: [line('Plaster', qty: 1, price: 5)]),
        order(ago(0), status: OrderStatus.cancelled, lines: [line('Scale', price: 5000)]),
        order(ago(3), lines: [line('Mask', price: 5000)]),
      ]);
      expect(
        [for (final s in f.sellers) (s.line.name, s.units, s.sales)],
        [('Syrup', 2, rs(180)), ('Plaster', 10, rs(50))],
      );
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
      Set<String> aside = const {},
    }) => needsAt(now, orders: orders, threads: threads, people: people, seen: seen, aside: aside);

    ChatThread ticket(String subject, {bool urgent = false, int minutes = 10}) => ChatThread(
      id: subject,
      kind: ThreadKind.support,
      subject: subject,
      customerId: 'usr_zoya',
      customerName: 'Zoya Khan',
      members: const ['usr_zoya'],
      priority: urgent ? TicketPriority.high : TicketPriority.normal,
      createdAt: now,
      updatedAt: now.subtract(Duration(minutes: minutes)),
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
        threads: [ticket('Old', minutes: 90), ticket('Pressing', urgent: true)],
        people: [person('Mohit Verma', role: Role.rider, status: UserStatus.pending)],
      );
      expect(
        [for (final n in list) n.kind],
        [
          NeedKind.late,
          NeedKind.waiting,
          NeedKind.ticket,
          NeedKind.ticket,
          NeedKind.approval,
          NeedKind.rating,
        ],
      );
      expect(list[0].title, endsWith('is 50 min late'));
      expect(list[0].note, 'Zoya Khan, packed, Kiran collects it');
      expect(list[1].note, 'Zoya Khan, waiting for 20 min');
      expect(list[2].note, startsWith('Urgent. Zoya Khan'));
      expect(list[4].title, 'Mohit Verma wants to join');
      expect(list[5].note, 'Zoya Khan: Wrong box');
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
      expect(needs([packed(10)]).single.title, contains('has no rider yet'));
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
      expect(needs([bad]).single.title, '2 stars for the rider of ${bad.number}');
      expect(needs([bad], seen: {bad.id}), isEmpty);
      final old = order(ago(9), rating: OrderRating(shopStars: 1, riderStars: 1, at: ago(8)));
      expect(needs([old]), isEmpty);
      final mohit = person('Mohit Verma', status: UserStatus.pending);
      expect(needs(const [], people: [mohit]), hasLength(1));
      expect(needs(const [], people: [mohit], aside: {mohit.id}), isEmpty);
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
      expect(byDay([partly], OrderView.refunded).single.total, rs(40));
      expect(byDay([gone], OrderView.cancelled).single.total, rs(80));
    });
  });

  group('words and rules', () {
    test('the log is matched by whole names and numbers', () {
      final ravi = person('Ravi Rao', role: Role.rider);
      AuditEntry entry(String details, {String by = 'usr_admin'}) => AuditEntry(
        id: details,
        actorId: by,
        actorName: 'Nandini Bhat',
        actorRole: Role.admin,
        action: 'Did something',
        details: details,
        at: now,
      );
      final about = [
        entry('Ravi Rao, Delivery partner'),
        entry('Ravi Rao'),
        entry('₹500 from Ravi Rao'),
        entry('₹50 to Ravi Rao. Sorry for the delay'),
        entry('Something else', by: ravi.id),
      ];
      final others = [entry('Ravi Raoji, Customer'), entry('₹500 from Baravi Rao'), entry('')];
      expect(activityOf(ravi, [...about, ...others]), unorderedEquals(about));

      final o = order(now).copyWith(number: 'P-10');
      final on = [entry('₹5 on P-10. Late'), entry('P-10')];
      expect(activityOn(o, [...on, entry('P-100'), entry('AP-10')]), unorderedEquals(on));
    });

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

    test('only what was delivered can be refunded, up to what is left', () {
      expect(refundLeft(order(now, rupees: 100, refunded: 30)), rs(70));
      expect(refundLeft(order(now, rupees: 100, refunded: 100)), Money.zero);
      expect(refundLeft(order(now, counter: true)), Money.zero);
      expect(refundLeft(order(now, status: OrderStatus.pickedUp)), Money.zero);
      expect(refundLeft(order(now, status: OrderStatus.cancelled)), Money.zero);
    });

    test('blocking says what it does to the orders somebody has', () {
      final rider = person('Kiran Rao', role: Role.rider);
      final waiting = order(now, status: OrderStatus.packed);
      final riding = order(now, status: OrderStatus.pickedUp);
      expect(consequencesOfBlocking(rider, const []), isNot(contains('order')));
      expect(
        consequencesOfBlocking(rider, [waiting]),
        contains('1 order not collected yet is offered to the other riders.'),
      );
      final both = consequencesOfBlocking(rider, [waiting, waiting, riding]);
      expect(both, contains('2 orders not collected yet are offered to the other riders.'));
      expect(both, contains('1 delivery on the way is closed: the customer gets the money back'));
      expect(both, contains('Kiran is still paid for the trip.'));
      expect(
        consequencesOfBlocking(person('Zoya Khan'), const []),
        contains('Orders that are open are still delivered'),
      );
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

    test('times fit into the middle of a sentence', () {
      expect(inside('Today, 4 pm'), 'today, 4 pm');
      expect(inside('Just now'), 'just now');
      expect(inside('Monday, 4 pm'), 'Monday, 4 pm');
      expect(inside('4 May, 8:55 am'), '4 May, 8:55 am');
      expect(
        [for (var d = 0; d < 7; d++) weekdayName(ago(-4 - d))],
        ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
      );
    });
  });
}
