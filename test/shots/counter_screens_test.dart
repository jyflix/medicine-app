import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

void main() {
  setUpAll(loadFonts);

  Order orderOf(TestApp app, String customer) => app.all
      .all(Col.orders)
      .where((o) => o.customer.id == customer)
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  Future<TestApp> open(WidgetTester tester, String customer, {bool dark = false}) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome, dark: dark);
    await app.push(Paths.shopOrder(orderOf(app, customer).id));
    await app.settle();
    return app;
  }

  /// The page from top to bottom, one screen after another.
  Future<void> scrolled(WidgetTester tester, String name, int screens) async {
    await shot(tester, name);
    for (var i = 2; i <= screens; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -560));
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, '${name}_$i');
    }
  }

  for (final dark in [false, true]) {
    final tail = dark ? 'dark' : 'light';
    testWidgets('today $tail', (tester) async {
      await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome, dark: dark);
      await scrolled(tester, 'counter_today_$tail', 3);
    });
    testWidgets('orders $tail', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopOrders,
        dark: dark,
      );
      await shot(tester, 'counter_orders_new_$tail');
      for (final (label, name) in [
        ('Packing', 'packing'),
        ('On the way', 'road'),
        ('Done', 'done'),
      ]) {
        await tester.tap(find.bySemanticsLabel(RegExp('^$label(, [0-9]+)?\$')).first);
        await app.settle();
        await shot(tester, 'counter_orders_${name}_$tail');
      }
    });
    testWidgets('order new $tail', (tester) async {
      await open(tester, 'usr_rohan', dark: dark);
      await scrolled(tester, 'counter_order_new_$tail', 3);
    });
    testWidgets('order rx $tail', (tester) async {
      await open(tester, 'usr_pooja', dark: dark);
      await scrolled(tester, 'counter_order_rx_$tail', 2);
    });
    testWidgets('order packing $tail', (tester) async {
      await open(tester, 'usr_lalitha', dark: dark);
      await scrolled(tester, 'counter_order_packing_$tail', 3);
    });
    testWidgets('order packed $tail', (tester) async {
      await open(tester, 'usr_meenakshi', dark: dark);
      await scrolled(tester, 'counter_order_packed_$tail', 2);
    });
    testWidgets('order road $tail', (tester) async {
      await open(tester, 'usr_gurpreet', dark: dark);
      await scrolled(tester, 'counter_order_road_$tail', 3);
    });
    testWidgets('order done $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome, dark: dark);
      final done = app.all.all(Col.orders).where((o) => o.status == OrderStatus.delivered);
      await app.push(Paths.shopOrder(done.lastWhere((o) => !o.isCounter && o.rating != null).id));
      await scrolled(tester, 'counter_order_done_$tail', 2);
      await app.push(Paths.shopOrder(done.lastWhere((o) => o.isCounter && o.needsRx).id));
      await scrolled(tester, 'counter_order_sale_$tail', 2);
    });
  }
}
