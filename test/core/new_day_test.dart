import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/stock/receive_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Nobody closes the tablet of a shop in the evening, or the app on a phone. In the morning they
/// find the pages as they left them, and those have to know that it is another day.
void main() {
  setUpAll(loadFonts);

  bool shows(Pattern words) => find.textContaining(words, findRichText: true).evaluate().isNotEmpty;

  /// Opens the app late on the last evening of June.
  Future<TestApp> evening(WidgetTester tester, Role role, List<String> tabs) async {
    final app = await startApp(
      tester,
      role: role,
      now: DateTime(2026, 6, 30, 22, 30),
      size: const Size(390, 2600),
    );
    for (final tab in tabs) {
      await app.go(tab);
    }
    return app;
  }

  const night = Duration(hours: 10, minutes: 40);

  testWidgets('what a rider earned yesterday is not "today" any more', (tester) async {
    final app = await evening(tester, Role.rider, [Paths.riderEarnings, Paths.riderTrips]);
    Finder row(String title) => find.byWidgetPredicate((w) => w is PanelRow && w.title == title);
    expect(shows('Today'), isTrue);
    await app.go(Paths.riderHome);
    expect(find.bySemanticsLabel(RegExp("^Today's earnings ₹0")), findsNothing);

    await app.putAway(night);
    expect(find.bySemanticsLabel(RegExp("^Today's earnings ₹0, 0 trips")), findsOneWidget);
    await app.go(Paths.riderEarnings);
    expect(row('Today'), findsNothing);
    expect(row('Yesterday'), findsOneWidget);
    await app.go(Paths.riderTrips);
    expect(shows('Today'), isFalse);
    expect(shows('Yesterday'), isTrue);
  });

  testWidgets('the shop knows what was yesterday', (tester) async {
    const tabs = [Paths.shopStock, Paths.shopHome];
    final app = await evening(tester, Role.shopkeeper, tabs);
    // Of the shop's sales, which begin anew with the day.
    List<ChartPoint> sales() => tester.widget<BarChart>(find.byType(BarChart).first).points;
    expect(sales().any((hour) => hour.value > 0), isTrue);

    await app.putAway(night);
    expect(sales().every((hour) => hour.value == 0), isTrue);
  });

  testWidgets('a box that waits to be unpacked says when it was ordered', (tester) async {
    final app = await evening(tester, Role.shopkeeper, const [Paths.shopStock]);
    final box = app.all.all(Col.purchases).firstWhere((p) => p.createdAt.day == 29);
    openBox(tester.element(find.byType(AppPage).last), box.id);
    await app.settle();
    expect(shows('Ordered yesterday'), isTrue);
    await app.putAway(night);
    expect(shows('Ordered 29 Jun'), isTrue);
  });

  testWidgets('a page that stays open begins the new day at midnight', (tester) async {
    final app = await evening(tester, Role.shopkeeper, const []);
    await app.push(Paths.rxRegister);
    expect(find.text('Today'), findsOneWidget);
    await tester.pump(const Duration(hours: 1, minutes: 29));
    expect(find.text('Today'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await app.settle();
    expect(shows('Nothing sold in Jul'), isTrue, reason: 'The month turned as well');
    await tester.tap(find.byIcon(Icons.chevron_left_rounded).hitTestable().last);
    await app.settle();
    expect(find.text('Today'), findsNothing);
    expect(find.text('Yesterday'), findsOneWidget);

    app.router.pop();
    await app.push(Paths.shopReports);
    expect(shows('25 Jun to 1 Jul'), isTrue);
    await tester.pump(const Duration(days: 1));
    await app.settle();
    expect(shows('26 Jun to 2 Jul'), isTrue);
  });

  test('the clock of the app is a new one every time, so that pages notice', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final before = container.read(clockProvider);
    container.invalidate(clockProvider);
    expect(container.read(clockProvider), isNot(before));
  });
}
