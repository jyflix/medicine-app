import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

/// Plays a customer who orders something for their home.
void placeOrder(
  TestApp app, {
  String by = 'usr_zoya',
  Map<String, int> items = const {'vitamin-c-500': 2, 'digital-thermometer': 1},
}) {
  final now = app.backend.engine.now;
  app.as(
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

/// Tall enough for a page to show all of itself.
const whole = Size(390, 2600);

extension on TestApp {
  Order order(bool Function(Order o) test) => all.all(Col.orders).firstWhere(test);
}

void main() {
  testWidgets('overview', (tester) async {
    await startApp(tester, role: Role.admin);
    await shot(tester, 'admin_home_light');
  });

  testWidgets('overview, all of it', (tester) async {
    await startApp(tester, role: Role.admin, size: const Size(390, 3300));
    await shot(tester, 'admin_home_whole_light');
  });

  testWidgets('a new order drops into the total', (tester) async {
    final app = await startApp(tester, role: Role.admin);
    placeOrder(app);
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

  testWidgets('orders', (tester) async {
    final app = await startApp(tester, role: Role.admin);
    await app.go(Paths.adminOrders);
    await shot(tester, 'admin_orders_light');
  });

  testWidgets('one order', (tester) async {
    final app = await startApp(tester, role: Role.admin, size: whole);
    for (final (name, order) in [
      ('packed', app.order((o) => o.status == OrderStatus.packed)),
      ('road', app.order((o) => o.status == OrderStatus.pickedUp)),
      ('done', app.order((o) => o.status == OrderStatus.delivered && o.rating != null)),
      ('counter', app.order((o) => o.isCounter)),
    ]) {
      await app.push(Paths.adminOrder(order.id));
      await app.settle();
      await shot(tester, 'admin_order_${name}_light');
      app.router.pop();
      await app.settle();
    }
  });

  testWidgets('people', (tester) async {
    final app = await startApp(tester, role: Role.admin);
    await app.go(Paths.adminPeople);
    await shot(tester, 'admin_people_light');
  });

  testWidgets('one person', (tester) async {
    final app = await startApp(tester, role: Role.admin, size: whole);
    for (final (name, id) in const [
      ('customer', 'usr_ananya'),
      ('rider', 'usr_faizan'),
      ('pending', 'usr_mohit'),
      ('staff', 'usr_ravi'),
    ]) {
      await app.push(Paths.adminPerson(id));
      await shot(tester, 'admin_person_${name}_light');
      app.router.pop();
      await app.settle();
    }
  });

  testWidgets('a new team member', (tester) async {
    final app = await startApp(tester, role: Role.admin);
    await app.push(Paths.newStaff);
    await shot(tester, 'admin_new_staff_light');
  });
}
