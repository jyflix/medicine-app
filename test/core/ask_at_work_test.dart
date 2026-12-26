import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

/// Whether somebody who comes to work is asked if their phone may tell them about it.
void main() {
  const question = 'Hear about new work';

  /// Signed in as [role] at a real pharmacy, on a phone that was never asked.
  Future<TestApp> atWork(WidgetTester tester, Role role, {void Function(Db db)? prepare}) async {
    final app = await startApp(tester, prepare: prepare);
    app.alerts.answer = AlertAccess.denied;
    await app.connectTo(PharmacyServer.new, role);
    return app;
  }

  void open(Db db, {required bool isOpen}) => db.put(Col.settings, db.shop.copyWith(open: isOpen));

  Future<void> sayNo(TestApp app) async {
    await app.tester.tap(find.text('Not now'));
    await app.settle(5000);
  }

  for (final role in [Role.shopkeeper, Role.admin, Role.rider, Role.support]) {
    testWidgets('a ${role.name} who comes to an open shop is asked, but only once', (tester) async {
      final app = await atWork(tester, role);
      expect(find.text(question), findsNothing, reason: 'the page comes first');
      await app.settle(3500);
      expect(find.text(question), findsOne);
      await sayNo(app);
      expect(find.text(question), findsNothing);
      await app.connectTo(PharmacyServer.new, role);
      await app.settle(5000);
      expect(find.text(question), findsNothing);
    });
  }

  testWidgets('nobody is asked where it is settled, or has nothing to do with work', (
    tester,
  ) async {
    final app = await atWork(tester, Role.customer);
    await app.settle(5000);
    expect(find.text(question), findsNothing);
    app.alerts.answer = AlertAccess.granted;
    await app.connectTo(PharmacyServer.new, Role.support);
    await app.settle(5000);
    expect(find.text(question), findsNothing);
  });

  testWidgets('nobody is asked just for looking around in the demo', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper);
    app.alerts.answer = AlertAccess.denied;
    await app.settle(6000);
    expect(find.text(question), findsNothing);
  });

  testWidgets('somebody who comes before the doors open is asked too', (tester) async {
    final app = await atWork(
      tester,
      Role.shopkeeper,
      // It is twenty past eleven.
      prepare: (db) => db.put(Col.settings, db.shop.copyWith(opensAt: 14 * 60, closesAt: 22 * 60)),
    );
    await app.settle(4000);
    expect(app.all.shop.openOn(DateTime(2026, 6, 18, 11, 20)), isFalse);
    expect(find.text(question), findsOne);
  });

  testWidgets('it waits until the shop opens', (tester) async {
    final app = await startApp(tester, prepare: (db) => open(db, isOpen: false));
    app.alerts.answer = AlertAccess.denied;
    final server = await app.connectTo(PharmacyServer.new, Role.shopkeeper);
    await app.settle(6000);
    expect(find.text(question), findsNothing);
    // Somebody else opens it.
    server.inner.engine.run(app.person(Role.admin).id, 'setShopOpen', {'open': true});
    await app.settle(4000);
    expect(find.text(question), findsOne);
  });

  testWidgets('it waits for whoever is in the middle of something', (tester) async {
    final app = await atWork(tester, Role.support);
    app.router.push<void>(Paths.settings).ignore();
    await app.settle(8000);
    expect(find.text(question), findsNothing);
    app.router.pop();
    await app.settle(4500);
    expect(find.text(question), findsOne);
  });

  testWidgets('whoever opens the shop is asked there and then, and not again', (tester) async {
    final app = await atWork(tester, Role.shopkeeper, prepare: (db) => open(db, isOpen: false));
    tester.widget<ShopShutter>(find.byType(ShopShutter)).onChanged(true).ignore();
    await app.settle(1500);
    expect(find.text(question), findsOne);
    await sayNo(app);
    expect(find.text(question), findsNothing);
  });
}
