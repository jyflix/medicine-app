import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/staff/decisions.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _shop = 'usr_ravi', _tablet = 'azithromycin-500';

/// A big button, by its words.
Finder _button(String label) => find.widgetWithText(CapsuleButton, label);

/// Any words that contain [part].
Finder _words(String part) => find.textContaining(part, findRichText: true);

/// Exactly [words], also where some of them are tied together to stay on one line.
Finder _line(String words) =>
    find.byWidgetPredicate((w) => w is Text && w.data?.replaceAll('\u00a0', ' ') == words);

/// What the pharmacist copies from a paper about taking a medicine.
void main() {
  Future<(TestApp, String)> open(WidgetTester tester, String patient) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
    final id = app.all.all(Col.prescriptions).lastWhere((rx) => rx.patientName == patient).id;
    await app.push(Paths.shopPrescription(id));
    return (app, id);
  }

  /// Scrolls down until [what] is there.
  Future<void> reach(TestApp app, Finder what) async {
    for (var i = 0; i < 10 && what.evaluate().isEmpty; i++) {
      await app.tester.drag(find.byType(CustomScrollView).last, const Offset(0, -240));
      await app.settle(300);
    }
  }

  Future<void> press(TestApp app, Finder what) async {
    await reach(app, what);
    Scrollable.ensureVisible(app.tester.element(what.first), alignment: 0.5).ignore();
    await app.settle();
    await app.tester.tap(what.first);
    await app.settle();
  }

  /// Chooses how much of it is for one time of the day.
  Future<void> amount(TestApp app, String time, String much) => press(
    app,
    find.descendant(
      of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == time),
      matching: find.text(much),
    ),
  );

  Directions? told(TestApp app, String id) =>
      app.all.get(Col.prescriptions, id).directions[_tablet];

  Future<void> letItStand(TestApp app) => app.settle(Decisions.regret.inMilliseconds + 400);

  group('directions', () {
    testWidgets('go along with a yes, and an undo keeps them', (tester) async {
      final (app, id) = await open(tester, 'Pooja Patil');
      // Two medicines are on this paper.
      expect(find.text('Add directions'), findsExactly(2));
      await press(app, find.text('Add directions'));
      expect(tester.widget<CapsuleButton>(_button('Save')).onPressed, isNull);
      await amount(app, 'Morning', '1');
      await amount(app, 'Night', '½');
      await press(app, find.text('After food'));
      // Nobody can overlook the end of a course.
      expect(tester.widget<CapsuleButton>(_button('Select days')).onPressed, isNull);
      expect(_words('every day'), findsNothing);
      await press(app, find.text('5 days'));
      const words = '1 in the morning and ½ at night, after food, for 5 days';
      expect(_line(words), findsOne);
      await press(app, _button('Save'));
      expect(_line(words), findsOne);
      expect(find.text('Add directions'), findsOne);

      await tester.tap(_button('Approve order'));
      await app.settle(2600);
      expect(told(app, id), isNull);
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(_line(words), findsOne);
      await tester.tap(_button('Approve order'));
      await app.settle(2600);
      await letItStand(app);
      expect(told(app, id)?.short, '1-0-½, after food, 5 days');
      // Whoever opens the paper later reads them there.
      await app.push(Paths.shopPrescription(id));
      await reach(app, _line(words));
      expect(_line(words), findsOne);
      expect(find.text('Directions'), findsOne);
    });

    testWidgets('stand in the basket too, and can be taken off again', (tester) async {
      final (app, id) = await open(tester, 'Karthik Rao');
      app.as(_shop, 'reviewPrescription', {
        'id': id,
        'approve': true,
        'suggested': [
          {'productId': _tablet, 'qty': 1},
        ],
      });
      await app.settle();
      await press(app, find.text('Change decision'));
      await press(app, find.text('Add directions'));
      await tester.enterText(find.byType(EditableText).last, 'one when needed');
      await app.settle();
      await press(app, _button('Save'));
      expect(find.text('One when needed'), findsOne);
      await tester.tap(_button('Approve'));
      await app.settle(2600);
      await letItStand(app);
      expect(told(app, id)?.words, 'one when needed');
      await reach(app, _words('One when needed'));
      expect(_words('One when needed'), findsOne);

      await press(app, find.text('Change decision'));
      await press(app, find.text('One when needed'));
      await tester.enterText(find.byType(EditableText).last, '');
      await app.settle();
      await press(app, _button('Remove directions'));
      expect(find.text('Add directions'), findsOne);
      await tester.tap(_button('Approve'));
      await app.settle(2600);
      await letItStand(app);
      expect(told(app, id), isNull);
    });

    testWidgets('are never asked for', (tester) async {
      final (app, id) = await open(tester, 'Pooja Patil');
      await tester.tap(_button('Approve order'));
      await app.settle(2600);
      await letItStand(app);
      final rx = app.all.get(Col.prescriptions, id);
      expect((rx.status, rx.directions.isEmpty), (RxStatus.approved, true));
    });
  });
}
