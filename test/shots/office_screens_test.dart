import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/features/admin/admin_paths.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Pictures of the owner's books: the reports, and what the shop owes.

const _looks = [
  ('light', phone, false, 1.0),
  ('dark', phone, true, 1.0),
  ('tablet', Size(834, 1112), false, 1.0),
  ('large', Size(320, 640), false, 2.0),
];

extension on TestApp {
  /// Taps on [words], further down on the page if need be.
  Future<void> say(String words, {bool settled = true}) async {
    for (var i = 0; i < 24 && find.text(words).evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -260));
      await settle(200);
    }
    final target = find.text(words).last;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
      await settle(200);
    }
    await tester.tap(target, warnIfMissed: false);
    if (settled) await settle();
  }
}

/// Lets the books begin in April, so that there is something to compare a month with.
void _longBooks(Db db) {
  final o = db.all(Col.orders).firstWhere((o) => o.isCounter);
  final day = DateTime(2026, 4, 1, 10);
  db.put(Col.orders, o.copyWith(id: 'first', number: 'C-1', createdAt: day, updatedAt: day));
}

void main() {
  for (final (look, size, dark, text) in _looks) {
    testWidgets('reports, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.admin,
        path: Paths.shopReports,
        dark: dark,
        text: text,
        size: size,
        prepare: _longBooks,
      );
      await shot(tester, 'office_reports_$look');
      await app.say('Day');
      await shot(tester, 'office_reports_day_$look');
      await app.say('Month');
      await shot(tester, 'office_reports_month_$look');
      await tester.tap(find.bySemanticsLabel('Export'));
      await app.settle();
      await shot(tester, 'office_reports_share_$look');
    });
  }

  testWidgets('reports, all of a month', (tester) async {
    final app = await startApp(
      tester,
      role: Role.admin,
      path: Paths.shopReports,
      size: const Size(390, 3700),
    );
    await app.say('Day');
    await shot(tester, 'office_reports_whole_day_light');
    await app.say('Month');
    await shot(tester, 'office_reports_whole_light');
  });

  for (final (look, size, dark, text) in _looks) {
    testWidgets('how it adds up, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.admin,
        path: Paths.shopReports,
        dark: dark,
        text: text,
        size: size,
        prepare: (db) {
          for (final (i, o)
              in db.all(Col.orders).where((o) => o.status == OrderStatus.delivered).indexed) {
            if (i % 9 == 0) db.put(Col.orders, o.copyWith(refunded: Money.of(40)));
          }
        },
      );
      await app.say('30 days');
      await app.say('Breakdown', settled: false);
      if (look == 'light') {
        await filmstrip(tester, 'office_adding_film', const [
          160, 280, 400, 520, 640, 760, 900, 1200, //
        ], columns: 8);
      }
      await app.settle();
      await shot(tester, 'office_adding_$look');
    });
  }

  for (final (look, size, dark, text) in _looks) {
    testWidgets('customer wallets, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.admin,
        path: Paths.adminMore,
        dark: dark,
        text: text,
        size: size,
      );
      await shot(tester, 'office_manage_$look');
      await app.push(AdminPaths.wallets);
      await app.settle();
      await shot(tester, 'office_wallets_$look');
      if (look != 'light') return;
      await tester.tap(find.byIcon(Icons.chevron_left_rounded).first);
      await filmstrip(tester, 'office_wallets_month_film', const [
        60, 140, 240, 360, 500, 640, 780, 960, //
      ], columns: 8);
      await app.settle();
      await shot(tester, 'office_wallets_may');
    });
  }

  testWidgets('all of Manage, light', (tester) async {
    await startApp(tester, role: Role.admin, path: Paths.adminMore, size: const Size(390, 1900));
    await shot(tester, 'office_manage_whole_light');
  });

  testWidgets('the month bar unfolds', (tester) async {
    final app = await startApp(tester, role: Role.admin, path: Paths.shopReports);
    await app.say('Month', settled: false);
    await filmstrip(tester, 'office_month_film', const [
      16, 80, 160, 240, 320, 420, 560, 800, //
    ], columns: 8);
    await tester.tap(find.bySemanticsLabel('May 2026'));
    await filmstrip(tester, 'office_month_back_film', const [
      16, 80, 160, 240, 320, 420, 560, 800, //
    ], columns: 8);
  });
}
