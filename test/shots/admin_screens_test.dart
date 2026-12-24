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

void main() {
  testWidgets('overview', (tester) async {
    final app = await startApp(tester, role: Role.admin);
    await shot(tester, 'admin_home_light');
    app.router.go(Paths.adminHome);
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
}
