import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Tall enough for a page to show all of itself.
const _tall = Size(390, 2300), _narrow = Size(320, 3400), _tablet = Size(834, 1112);

extension on TestApp {
  Order one(bool Function(Order o) test) => all.all(Col.orders).firstWhere(test);

  /// Plays a customer who orders something for their home.
  void placeOrder({
    String by = 'usr_zoya',
    Map<String, int> items = const {'vitamin-c-500': 2, 'digital-thermometer': 1},
  }) {
    final now = backend.engine.now;
    as(
      by,
      'placeOrder',
      OrderDraft(
        items: [for (final e in items.entries) CartItem(productId: e.key, qty: e.value)],
        addressId: by.replaceFirst('usr', 'adr'),
        slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
        payMethod: PayMethod.upi,
      ).toJson(),
    );
  }

  /// Taps on [words], further down on the page if need be.
  Future<void> say(String words) async {
    for (var i = 0; i < 12 && find.text(words).evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await settle(200);
    }
    final target = find.text(words).last;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
      await settle(200);
    }
    await tester.tap(target, warnIfMissed: false);
    await settle();
  }

  Future<void> back() async {
    router.pop();
    await settle();
  }
}

void main() {
  Future<TestApp> admin(
    WidgetTester tester, {
    String path = Paths.adminHome,
    bool dark = false,
    double text = 1,
    Size size = phone,
    void Function(Db db)? prepare,
  }) => startApp(
    tester,
    role: Role.admin,
    path: path,
    dark: dark,
    text: text,
    size: size,
    prepare: prepare,
  );

  /// Each page as people see it: by day, by night, on a tablet, and on a small phone with
  /// large letters.
  const looks = [
    ('light', phone, false, 1.0),
    ('dark', phone, true, 1.0),
    ('tablet', _tablet, false, 1.0),
    ('large', Size(320, 640), false, 2.0),
  ];
  for (final (look, size, dark, text) in looks) {
    testWidgets('every page, $look', (tester) async {
      final app = await admin(tester, dark: dark, text: text, size: size);
      await shot(tester, 'admin_home_$look');
      await app.go(Paths.adminOrders);
      await shot(tester, 'admin_orders_$look');
      await app.go(Paths.adminPeople);
      await shot(tester, 'admin_people_$look');
      await app.push(Paths.adminOrder(app.one((o) => o.status == OrderStatus.pickedUp).id));
      await app.settle();
      await shot(tester, 'admin_order_$look');
      await app.back();
      await app.push(Paths.adminPerson('usr_faizan'));
      await shot(tester, 'admin_person_$look');
      await app.back();
      await app.push(Paths.newStaff);
      await shot(tester, 'admin_new_staff_$look');
    });
  }

  testWidgets('the overview, all of it', (tester) async {
    await admin(tester, size: const Size(390, 3600));
    await shot(tester, 'admin_home_whole_light');
  });

  testWidgets('the overview, all of it, over 7 days in the dark', (tester) async {
    final app = await admin(tester, dark: true, size: const Size(390, 3600));
    await app.say('7 days');
    await app.settle();
    await shot(tester, 'admin_home_whole_dark');
  });

  testWidgets('the overview, all of it, large', (tester) async {
    await admin(tester, text: 2, size: const Size(320, 6800));
    await shot(tester, 'admin_home_whole_large');
  });

  testWidgets('the first day of a pharmacy', (tester) async {
    final app = await admin(
      tester,
      size: const Size(390, 2900),
      prepare: (db) {
        for (final col in [Col.orders, Col.threads, Col.ledger, Col.audit, Col.reviews]) {
          for (final row in db.all(col).toList()) {
            db.remove(col, row.id);
          }
        }
        for (final u in db.all(Col.users).toList()) {
          if (u.role != Role.admin) db.remove(Col.users, u.id);
        }
      },
    );
    await shot(tester, 'admin_home_first_day_light');
    usePhone(tester);
    await app.go(Paths.adminOrders);
    await shot(tester, 'admin_orders_first_day_light');
    await app.go(Paths.adminPeople);
    await app.say('Riders');
    await shot(tester, 'admin_people_first_day_light');
  });

  testWidgets('a very good day', (tester) async {
    await admin(
      tester,
      size: const Size(320, 640),
      prepare: (db) {
        for (final o in db.all(Col.orders).toList()) {
          final bill = o.bill;
          db.put(Col.orders, o.copyWith(bill: bill.copyWith(total: bill.total * 390)));
        }
      },
    );
    await shot(tester, 'admin_home_huge_light');
  });

  testWidgets('a new order drops into the total', (tester) async {
    final app = await admin(tester);
    app.placeOrder();
    await filmstrip(tester, 'admin_pulse_film', const [
      60,
      200,
      600,
      860,
      960,
      1020,
      1060,
      1100,
      1140,
      1180,
      1240,
      1320,
      1500,
      1900,
      2500,
      3300,
    ], columns: 8);
  });

  testWidgets('a ticket is dealt with, and the next one moves up', (tester) async {
    await admin(tester);
    await tester.tap(find.text('Wrong item in my bag'));
    await filmstrip(tester, 'admin_need_open_film', const [
      16, 80, 144, 208, 272, 336, 400, 500, //
    ], columns: 8);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.bySemanticsLabel('Mark as solved'));
    await filmstrip(tester, 'admin_need_solved_film', const [
      16, 100, 200, 350, 600, 2000, 4500, 5300, 5700, 5900, //
    ], columns: 10);
    await tester.tap(find.bySemanticsLabel('Back'));
    await filmstrip(tester, 'admin_need_next_film', const [
      16, 100, 200, 300, 380, 440, 500, 560, 640, 720, 800, 1000, //
    ], columns: 12);
  });

  for (final (look, size, dark, text) in looks) {
    testWidgets('another day, $look', (tester) async {
      final app = await admin(tester, dark: dark, text: text, size: size);
      await tester.tap(find.text('Today').first);
      await app.settle();
      await shot(tester, 'admin_calendar_$look');
      await tester.tap(find.bySemanticsLabel(RegExp('^Wednesday 10 Jun 2026')));
      await app.settle();
      await shot(tester, 'admin_day_$look');
      await app.go(Paths.adminOrders);
      await tester.tap(find.bySemanticsLabel('Select date'));
      await app.settle();
      await tester.tap(find.bySemanticsLabel(RegExp('^Wednesday 10 Jun 2026')));
      await app.settle();
      await shot(tester, 'admin_orders_day_$look');
    });
  }

  testWidgets('from today to another day and back', (tester) async {
    final app = await admin(tester);
    await tester.tap(find.bySemanticsLabel('Yesterday'));
    await filmstrip(tester, 'admin_day_film', const [
      16, 80, 160, 260, 380, 520, 700, 1000, //
    ], columns: 8);
    await app.settle();
    await tester.tap(find.widgetWithText(CapsuleButton, 'Today'));
    await filmstrip(tester, 'admin_day_back_film', const [
      16, 80, 160, 260, 380, 520, 700, 1000, //
    ], columns: 8);
    await app.settle();
    await tester.tap(find.text('Today').first);
    await filmstrip(tester, 'admin_calendar_film', const [
      60, 160, 260, 380, 500, 640, 800, 1000, //
    ], columns: 8);
  });

  testWidgets('orders that stand out', (tester) async {
    final app = await admin(tester, path: Paths.adminOrders);
    await tester.pump(const Duration(minutes: 14));
    await app.say('Late');
    await shot(tester, 'admin_orders_late_light');
    await app.say('Refunded');
    await shot(tester, 'admin_orders_refunded_light');
    await app.say('Cancelled');
    await shot(tester, 'admin_orders_cancelled_light');
    await tester.enterText(find.byType(EditableText).first, 'zebra');
    await app.settle();
    await shot(tester, 'admin_orders_none_light');
  });

  testWidgets('one order, all of it', (tester) async {
    final app = await admin(tester, size: _tall);
    for (final (name, order) in [
      ('packed', app.one((o) => o.status == OrderStatus.packed)),
      ('road', app.one((o) => o.status == OrderStatus.pickedUp)),
      ('done', app.one((o) => o.status == OrderStatus.delivered && o.rating != null)),
      ('cancelled', app.one((o) => o.status == OrderStatus.cancelled && !o.isCounter)),
      ('counter', app.one((o) => o.isCounter)),
    ]) {
      await app.push(Paths.adminOrder(order.id));
      await app.settle();
      await shot(tester, 'admin_order_${name}_light');
      await app.back();
    }
  });

  testWidgets('one order, all of it, large', (tester) async {
    final app = await admin(tester, text: 2, size: _narrow);
    await app.push(Paths.adminOrder(app.one((o) => o.status == OrderStatus.pickedUp).id));
    await app.settle();
    await shot(tester, 'admin_order_whole_large');
  });

  for (final (look, dark, text, size) in const [
    ('light', false, 1.0, phone),
    ('dark', true, 1.0, phone),
    ('large', false, 2.0, _narrow),
  ]) {
    testWidgets('a refund, $look', (tester) async {
      final app = await admin(tester, dark: dark, text: text, size: size);
      final order = app.one(
        (o) =>
            o.status == OrderStatus.delivered &&
            !o.isCounter &&
            o.refunded.isZero &&
            o.lines.length == 3 &&
            o.lines.first.qty == 1,
      );
      await app.push(Paths.adminOrder(order.id));
      await app.say('Refund');
      await app.say(order.lines.first.name);
      await app.say('Damaged pack');
      await shot(tester, 'admin_refund_$look');
      await app.say('Cash');
      await tester.tap(find.textContaining(RegExp('^Refund ₹')));
      await app.settle(5000);
      await app.back();
      await app.push(Paths.adminOrder(order.id));
      await shot(tester, 'admin_refunded_$look');

      // Somebody comes back to the counter with it.
      final sale = app.one((o) => o.isCounter && o.refunded.isZero && o.lines.length > 1);
      await app.push(Paths.adminOrder(sale.id));
      await app.say('Refund');
      await app.say('Full amount');
      await app.say('Back in stock');
      await app.say('Not needed');
      await shot(tester, 'admin_refund_sale_$look');
    });
  }

  testWidgets('people, found and rejected', (tester) async {
    final app = await admin(tester, path: Paths.adminPeople);
    await tester.tap(find.text('Reject').first);
    await app.settle();
    await shot(tester, 'admin_people_reject_light');
    await tester.tap(find.widgetWithText(CapsuleButton, 'Reject').last);
    await app.settle();
    await shot(tester, 'admin_people_rejected_light');
    await tester.enterText(find.byType(EditableText).first, 'sh');
    await app.settle();
    await shot(tester, 'admin_people_found_light');
  });

  testWidgets('one person, all of it', (tester) async {
    final app = await admin(tester, size: _tall);
    for (final (name, id) in const [
      ('customer', 'usr_ananya'),
      ('rider', 'usr_faizan'),
      ('pending', 'usr_mohit'),
      ('staff', 'usr_ravi'),
    ]) {
      await app.push(Paths.adminPerson(id));
      await shot(tester, 'admin_person_${name}_light');
      await app.back();
    }
  });

  testWidgets('one person, all of it, large', (tester) async {
    final app = await admin(tester, text: 2, size: _narrow);
    await app.push(Paths.adminPerson('usr_faizan'));
    await shot(tester, 'admin_person_whole_large');
  });

  for (final (look, size, text, dark) in const [
    ('light', phone, 1.0, false),
    ('dark', phone, 1.0, true),
    ('large', Size(320, 640), 2.0, false),
  ]) {
    testWidgets('what an admin does for somebody, $look', (tester) async {
      final app = await admin(tester, size: size, text: text, dark: dark);
      await app.push(Paths.adminPerson('usr_zoya'));
      await app.say('Add credit');
      await app.say('₹100');
      await shot(tester, 'admin_credit_$look');
      await app.back();
      await app.say('Reset password');
      await shot(tester, 'admin_password_$look');
      await app.say('Set password');
      await shot(tester, 'admin_password_set_$look');
      await app.back();
      await app.back();
      await app.push(Paths.adminPerson('usr_faizan'));
      await app.say('Block Faizan');
      await shot(tester, 'admin_block_$look');
      await app.say('Block anyway');
      await shot(tester, 'admin_blocked_$look');
      await app.say('Settle up');
      await shot(tester, 'admin_settle_$look');
    });
  }

  for (final dark in [false, true]) {
    testWidgets('a new team member, ${dark ? 'dark' : 'light'}', (tester) async {
      final look = dark ? 'dark' : 'light';
      final app = await admin(tester, dark: dark);
      await app.push(Paths.newStaff);
      await app.say('Support');
      Finder field(String label) => find.descendant(
        of: find.widgetWithText(AppField, label),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field('Full name'), 'Leela Nair');
      await tester.enterText(field('Mobile number'), '5550177777');
      await app.settle();
      await shot(tester, 'admin_new_staff_filled_$look');
      await tester.tap(find.text('Create account'));
      await filmstrip(tester, 'admin_new_staff_film_$look', const [
        100,
        500,
        700,
        800,
        900,
        1000,
        1200,
        1600,
      ], columns: 8);
      await app.settle();
      await shot(tester, 'admin_new_staff_done_$look');
    });
  }
}
