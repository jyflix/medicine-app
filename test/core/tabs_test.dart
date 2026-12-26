import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/stock/counter_screen.dart';
import 'package:pharmacy/features/stock/stock_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

void main() {
  Finder button(String label) =>
      find.descendant(of: find.byType(CapsuleNavBar), matching: find.text(label));

  group('from tab to tab', () {
    /// How far the page that says [title] is from its place.
    double away(WidgetTester tester, String title) =>
        tester.getTopLeft(find.descendant(of: find.byType(AppPage), matching: find.text(title))).dx;

    testWidgets('a page comes from the side of its button, and the last one is gone', (
      tester,
    ) async {
      final app = await startApp(tester, role: Role.customer);
      await app.settle();
      await tester.tap(button('Orders'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final first = away(tester, 'Orders');
      expect(find.byType(SearchPill), findsNothing);
      await app.settle();
      final place = away(tester, 'Orders');
      expect(first, greaterThan(place + 4));

      await tester.tap(button('Shop'));
      await app.settle();
      await tester.tap(button('Care'));
      await app.settle();
      await tester.tap(button('Orders'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(away(tester, 'Orders'), lessThan(place - 4));
      await app.settle(12000);
    });

    testWidgets('with less motion it is just there', (tester) async {
      final app = await startApp(tester, role: Role.customer, lessMotion: true);
      await app.settle();
      await tester.tap(button('Orders'));
      await tester.pump();
      final first = away(tester, 'Orders');
      await app.settle();
      expect(away(tester, 'Orders'), first);
    });
  });

  testWidgets('a page opens over the second tab of a very narrow phone', (tester) async {
    final app = await startApp(
      tester,
      role: Role.shopkeeper,
      path: Paths.shopStock,
      size: const Size(320, 640),
    );
    await tester.tap(find.text('Make an order list'));
    await app.settle();
    // The page below used to break the tree for screen readers in the first frame.
    expect(tester.takeException(), isNull);
    expect(find.text('Order list'), findsOne);
  });

  group('the owner in the shop', () {
    for (final (path, screen, title) in [
      (Paths.shopStock, StockScreen, 'Stock'),
      (Paths.shopCounter, CounterScreen, 'Counter'),
    ]) {
      testWidgets('$title is a page with a way back, not a second set of tabs', (tester) async {
        final app = await startApp(tester, role: Role.admin, path: Paths.adminMore);
        await app.settle();
        await app.push(path);
        await app.settle();
        expect(find.byType(screen), findsOneWidget);
        expect(find.byType(CapsuleNavBar), findsNothing);
        await tester.tap(find.bySemanticsLabel('Back'));
        await app.settle();
        expect(app.path, Paths.adminMore);
        expect(button('Manage'), findsOneWidget);

        // Whatever sends them there instead of opening it leaves them a way back as well.
        await app.go(Paths.adminPeople);
        await app.go(path);
        await app.settle();
        expect(find.byType(screen), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Back'));
        await app.settle();
        expect(app.path, Paths.adminMore);
      });
    }

    testWidgets('the other tabs of the shop have their like in their own part', (tester) async {
      final app = await startApp(tester, role: Role.admin);
      for (final (path, own) in [
        (Paths.shopHome, Paths.adminHome),
        (Paths.shopOrders, Paths.adminOrders),
        (Paths.shopMore, Paths.adminMore),
      ]) {
        await app.go(path);
        expect(app.path, own);
      }
    });

    testWidgets('a shopkeeper keeps the tabs', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper);
      await app.go(Paths.shopStock);
      expect(app.path, Paths.shopStock);
      expect(button('Counter'), findsOneWidget);
    });
  });
}
