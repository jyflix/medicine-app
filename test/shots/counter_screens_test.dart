import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/features/counter/rx_register.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

/// Pictures of every page at the counter: light and dark, with very large text on a small
/// phone, on a tablet, and strips of what moves.
void main() {
  setUpAll(loadFonts);

  Order latestOf(TestApp app, String customer) => app.all
      .all(Col.orders)
      .where((o) => o.customer.id == customer)
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  String rxOf(TestApp app, bool Function(Prescription) test) =>
      app.all.all(Col.prescriptions).firstWhere(test).id;

  Order past(TestApp app, bool Function(Order) test) => app.all
      .all(Col.orders)
      .where((o) => o.status == OrderStatus.delivered && test(o))
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  /// Every page: its name, how to get there, and how many screens of it are worth a look.
  final pages = <String, (Future<void> Function(TestApp app), int)>{
    'today': ((app) => app.go(Paths.shopHome), 3),
    'orders_new': ((app) => app.go(Paths.shopOrders), 1),
    for (final (label, name) in [('Packing', 'packing'), ('On the way', 'road'), ('Done', 'done')])
      'orders_$name': (
        (app) async {
          await app.go(Paths.shopOrders);
          final tab = find.bySemanticsLabel(RegExp('^$label(, [0-9]+)?\$')).first;
          await app.tester.ensureVisible(tab);
          await app.tester.tap(tab);
          await app.settle();
        },
        1,
      ),
    for (final (customer, name, screens) in [
      ('usr_rohan', 'new', 3),
      ('usr_pooja', 'rx', 3),
      ('usr_lalitha', 'packing', 3),
      ('usr_meenakshi', 'packed', 2),
      ('usr_gurpreet', 'road', 3),
    ])
      'order_$name': ((app) => app.push(Paths.shopOrder(latestOf(app, customer).id)), screens),
    'order_done': (
      (app) => app.push(Paths.shopOrder(past(app, (o) => !o.isCounter && o.rating != null).id)),
      2,
    ),
    'order_sale': (
      (app) => app.push(Paths.shopOrder(past(app, (o) => o.isCounter && o.needsRx).id)),
      2,
    ),
    'queue': ((app) => app.push(Paths.shopPrescriptions), 2),
    'review': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.pending))),
      3,
    ),
    'review_rejected': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.rejected))),
      2,
    ),
    'review_approved': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.approved))),
      2,
    ),
    'register': (
      (app) async {
        await app.go(Paths.shopMore);
        final row = find.byType(RegisterRow);
        await app.tester.ensureVisible(row);
        await app.tester.tap(row);
        await app.settle();
      },
      2,
    ),
    'riders': ((app) => app.push(Paths.shopRiders), 2),
    'reports': ((app) => app.push(Paths.shopReports), 5),
    'more': ((app) => app.go(Paths.shopMore), 2),
  };

  Future<void> picture(
    WidgetTester tester,
    String name, {
    required String tail,
    bool dark = false,
    double text = 1,
    Size size = phone,
  }) async {
    final (open, screens) = pages[name]!;
    final app = await startApp(
      tester,
      role: Role.shopkeeper,
      path: Paths.shopHome,
      dark: dark,
      text: text,
      size: size,
    );
    await open(app);
    await shot(tester, 'counter_${name}_$tail');
    for (var i = 2; i <= screens; i++) {
      final step = size.height * 0.66;
      await tester.dragFrom(Offset(size.width / 2, size.height * 0.72), Offset(0, -step));
      await tester.pump(const Duration(milliseconds: 700));
      await shot(tester, 'counter_${name}_${tail}_$i');
    }
  }

  for (final name in pages.keys) {
    testWidgets('light $name', (t) => picture(t, name, tail: 'light'));
    testWidgets('dark $name', (t) => picture(t, name, tail: 'dark', dark: true));
    testWidgets(
      'large $name',
      (t) => picture(t, name, tail: 'large', text: 2, size: const Size(320, 640)),
    );
    testWidgets(
      'tablet $name',
      (t) => picture(t, name, tail: 'tablet', size: const Size(834, 1112)),
    );
  }
}
