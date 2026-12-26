import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/router.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/common/due_doses.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// The capsule of what is due now, on a page of its own.
void main() {
  final due = DateTime(2026, 6, 18, 20, 30), now = DateTime(2026, 6, 18, 20, 34);

  Future<TestApp> show(
    WidgetTester tester, {
    DateTime? at,
    double text = 1,
    bool lessMotion = false,
    void Function(Db db)? prepare,
  }) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerHome,
      now: at ?? now,
      text: text,
      lessMotion: lessMotion,
      prepare: prepare,
    );
    rootKey.currentState!
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const AppPage(title: 'Page', hero: DueDoses(), children: []),
          ),
        )
        .ignore();
    await app.settle();
    return app;
  }

  DoseLog? log(TestApp app, String reminder) =>
      app.all.find(Col.doses, 'dose_${reminder}_${due.millisecondsSinceEpoch}');
  Finder page(Finder what) => find.descendant(of: find.byType(DueDoses).last, matching: what);

  /// Without anything due it takes no room at all, which counts as out of sight.
  double high(WidgetTester tester) =>
      tester.getSize(find.byType(DueDoses, skipOffstage: false).last).height;

  testWidgets('it is there when something is due, and only then', (tester) async {
    await show(tester, at: DateTime(2026, 6, 18, 20, 28));
    expect(high(tester), 0);
    await tester.pump(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(page(find.text('Metformin 500, now')), findsOne);
    expect(page(find.text('For Lakshmi, 1 tablet, with food')), findsOne);
    await tester.pump(const Duration(minutes: 62));
    await tester.pump(const Duration(seconds: 1));
    expect(page(find.text('Metformin 500, now')), findsNothing, reason: 'Care asks about it now.');
  });

  testWidgets('one half takes it, and there is a way back', (tester) async {
    final app = await show(tester);
    await tester.tap(page(find.text('Take')));
    await app.settle(200);
    expect(log(app, 'rem_sugar')!.state, DoseState.taken);
    expect(high(tester), greaterThan(60), reason: 'It is still coming apart.');
    await app.settle(1800);
    expect(high(tester), 0);
    expect(find.text('Metformin 500 taken'), findsOne);
    await tester.tap(find.text('Undo'));
    await app.settle(1000);
    expect(log(app, 'rem_sugar'), isNull);
    expect(page(find.text('Metformin 500, now')), findsOne);
    await tester.tap(page(find.text('Take')));
    await app.settle(3000);
    expect(log(app, 'rem_sugar')!.state, DoseState.taken, reason: 'It is whole again.');
  });

  testWidgets('the other half opens Care', (tester) async {
    final app = await show(tester);
    await tester.tap(page(find.text('Metformin 500, now')));
    await app.settle();
    expect(app.path, Paths.customerCare);
  });

  testWidgets('several at once are one capsule', (tester) async {
    final app = await show(
      tester,
      prepare: (db) {
        final one = db.get(Col.reminders, 'rem_sugar');
        db.put(
          Col.reminders,
          one.copyWith(id: 'rem_own', patientId: '', medicine: 'Zinc 50', times: [20 * 60 + 30]),
        );
      },
    );
    expect(page(find.text('2 medicines, now')), findsOne);
    expect(page(find.text('Metformin 500 and Zinc 50')), findsOne, reason: 'For two people.');
    await tester.tap(page(find.text('Take all')));
    await app.settle(2000);
    expect(
      [log(app, 'rem_sugar')?.state, log(app, 'rem_own')?.state],
      [DoseState.taken, DoseState.taken],
    );
    expect(find.text('2 medicines taken'), findsOne);
  });

  testWidgets('a refused one is due again, with the reason', (tester) async {
    final app = await show(tester);
    app.all.remove(Col.reminders, 'rem_sugar');
    await tester.tap(page(find.text('Take')));
    await app.settle(3000);
    expect(find.text('That is no longer available.'), findsOne);
    expect(page(find.text('Metformin 500, now')), findsOne);
    expect(find.text('Metformin 500 taken'), findsNothing);
    await app.settle(6000);
  });

  testWidgets('large letters keep whose it is, and no word is torn', (tester) async {
    await show(tester, text: 2);
    expect(page(find.text('Lakshmi: Metformin 500, now')), findsOne);
    expect(page(find.text('1 tablet, with food')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without motion it counts at once', (tester) async {
    final app = await show(tester, lessMotion: true);
    await tester.tap(page(find.text('Take')));
    await app.settle(100);
    expect(log(app, 'rem_sugar')!.state, DoseState.taken);
    await app.settle(1500);
    expect(high(tester), 0);
  });

  testWidgets('it is read as two buttons', (tester) async {
    await show(tester);
    expect(find.bySemanticsLabel('Metformin 500, now. For Lakshmi, 1 tablet, with food'), findsOne);
    expect(find.bySemanticsLabel('Take Metformin 500'), findsOne);
  });
}
