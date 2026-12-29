import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/dose_languages.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/care/widgets/dose_row.dart';
import 'package:pharmacy/features/common/in_language.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Doses in a second language, from the page where it is chosen to the places it shows.
void main() {
  final due = DateTime(2026, 6, 18, 20, 30), now = DateTime(2026, 6, 18, 20, 34);

  /// Lakshmi reads her doses in [language] too.
  void Function(Db db) reading(DoseLanguage language, {String? dose}) => (db) {
    final me = db.get(Col.users, 'usr_ananya');
    db.put(
      Col.users,
      me.copyWith(
        patients: [
          for (final p in me.patients)
            p.id == 'pat_lakshmi' ? p.copyWith(reads: () => language) : p,
        ],
      ),
    );
    if (dose == null) return;
    for (final r in db.all(Col.reminders).where((r) => r.patientId == 'pat_lakshmi').toList()) {
      db.put(Col.reminders, r.copyWith(dose: dose));
    }
  };

  Future<void> press(TestApp app, Finder what) async {
    await app.tester.ensureVisible(what);
    await app.settle(200);
    await app.tester.tap(what);
    await app.settle();
  }

  /// The second line of something, a number and what it counts held together.
  Finder second(String words) =>
      find.text(words.replaceAllMapped(RegExp(r'(\d) '), (m) => '${m[1]}\u00a0'));

  Patient lakshmi(TestApp app) => app.me.patients.firstWhere((p) => p.id == 'pat_lakshmi');

  testWidgets('it is chosen on the page of the person, who sees what it will be', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.family);
    await press(app, find.bySemanticsLabel('Edit Lakshmi'));
    expect(find.byType(InLanguage), findsNothing);
    await press(app, find.text('ಕನ್ನಡ Kannada'));
    expect(second('1 ಮಾತ್ರೆ, ಊಟದ ನಂತರ'), findsOne);
    await press(app, find.text('Save'));
    expect(lakshmi(app).reads, DoseLanguage.kannada);
    expect(lakshmi(app).allergies, isNotEmpty, reason: 'Nothing else may change.');

    await press(app, find.bySemanticsLabel('Edit Lakshmi'));
    await press(app, find.text('English only'));
    await press(app, find.text('Save'));
    expect(lakshmi(app).reads, isNull);
  });

  testWidgets('Care says a dose twice: beside the ring and in the list', (tester) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: now,
      prepare: reading(DoseLanguage.kannada),
    );
    const dose = '1 ಮಾತ್ರೆ, ಊಟದ ಜೊತೆ';
    final english = find.textContaining(RegExp(r'^1\stablet, with\sfood$'));
    expect(english, findsNWidgets(2), reason: 'The English stays.');
    expect(
      second('${takeNowIn(DoseLanguage.kannada, DosageForm.tablet)}: $dose'),
      findsOne,
      reason: 'It is time.',
    );
    expect(second(dose), findsOne);
    await tester.tap(find.text('Take now').first);
    await app.settle(2500);
    expect(second(dose), findsNothing, reason: 'It is taken.');
    // The next one is later, so nobody is told to take it now, and only the list says how much.
    expect(second('1 ಮಾತ್ರೆ, ಊಟದ ನಂತರ'), findsOne);
    expect(find.textContaining(takeNowIn(DoseLanguage.kannada, DosageForm.tablet)), findsNothing);
  });

  testWidgets('half a tablet has a figure to see, and is read out as one half', (tester) async {
    await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: now,
      prepare: reading(DoseLanguage.hindi, dose: '½ tablet'),
    );
    final line = find.descendant(of: find.byType(DoseRow), matching: find.byType(InLanguage));
    final text = tester.widget<Text>(find.descendant(of: line.first, matching: find.byType(Text)));
    expect((text.textSpan! as TextSpan).text, startsWith('½\u00a0(आधी)\u00a0गोली, '));
    expect(find.bySemanticsLabel(RegExp('अभी लें: आधी गोली, ')), findsOne);
    expect(find.bySemanticsLabel(RegExp('½ .आधी')), findsNothing);
  });

  testWidgets('a dose in words of its own is not translated', (tester) async {
    await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: now,
      prepare: reading(DoseLanguage.kannada, dose: 'Two spoons at bedtime'),
    );
    expect(
      find.descendant(of: find.byType(DoseRow), matching: find.byType(InLanguage)),
      findsNothing,
    );
    expect(
      find.text(takeNowIn(DoseLanguage.kannada, DosageForm.tablet)),
      findsOne,
      reason: 'That much is certain.',
    );
  });

  testWidgets('only the doses of whoever asked for it', (tester) async {
    await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: DateTime(2026, 6, 18, 6, 20),
      prepare: reading(DoseLanguage.tamil),
    );
    // Her own at half past six, two of her mother's later on.
    expect(find.text('Levothyroxine 50'), findsWidgets);
    final hers = find.ancestor(of: find.text('Levothyroxine 50'), matching: find.byType(DoseRow));
    expect(find.descendant(of: hers, matching: find.byType(InLanguage)), findsNothing);
    expect(find.byType(InLanguage), findsWidgets);
  });

  testWidgets('the account holder finds it in the settings', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.settings);
    Patient? me() => app.me.patients.where((p) => p.relation == 'Self').firstOrNull;
    expect(me(), isNull);
    await press(app, find.text('Dose language'));
    await press(app, find.text('हिन्दी'));
    expect(me()?.reads, DoseLanguage.hindi);
    expect(me()?.name, app.me.name);
    expect(find.text('हिन्दी'), findsOne, reason: 'The row says what is chosen.');
    await press(app, find.text('Dose language'));
    await press(app, find.text('English only'));
    expect(me()?.reads, isNull);
    expect(app.me.patients.where((p) => p.relation == 'Self'), hasLength(1));
  });

  group('the phone', () {
    Reminder dose({String id = 'r', String medicine = 'Metformin 500', String who = 'p'}) =>
        Reminder(
          id: id,
          userId: 'u',
          patientId: who,
          medicine: medicine,
          form: DosageForm.tablet,
          dose: '1 tablet',
          meal: MealTiming.after,
          times: const [20 * 60 + 30],
          startsOn: DateTime(2026, 6),
          colorA: 0,
          colorB: 0,
          createdAt: DateTime(2026, 6),
        );
    final early = due.subtract(const Duration(hours: 1));
    const reads = {'p': DoseLanguage.hindi}, names = {'p': 'Lakshmi Rao'};

    test('reminds in both languages', () {
      final one = planReminders([dose()], early, names: names, reads: reads).first;
      expect(one.title, 'Time for Metformin 500 for Lakshmi Rao');
      expect(one.body, '1 tablet, after food\nअभी लें: 1 गोली, खाने के बाद');
    });

    test('says it under each of several medicines, for whoever reads it', () {
      final all = [dose(), dose(id: 's', medicine: 'Thyroxine', who: '')];
      final one = planReminders(all, early, names: names, reads: reads).first;
      expect(one.body.split('\n'), [
        'Metformin 500 for Lakshmi Rao, 1 tablet, after food',
        'अभी लें: 1 गोली, खाने के बाद',
        'Thyroxine, 1 tablet, after food',
      ]);
    });

    test('gives nothing away when notifications are private', () {
      final one = planReminders([dose()], early, names: names, reads: reads, private: true).first;
      expect(one.body, isNot(contains('गोली')));
    });

    test('knows who reads what, the account holder too', () {
      final me = AppUser(
        id: 'u',
        role: Role.customer,
        name: 'Ananya Rao',
        phone: '55501 00000',
        createdAt: DateTime(2026),
        patients: const [
          Patient(id: 'a', name: 'Ananya Rao', relation: 'Self', reads: DoseLanguage.tamil),
          Patient(id: 'b', name: 'Lakshmi Rao', relation: 'Mother', reads: DoseLanguage.telugu),
          Patient(id: 'c', name: 'Karthik Rao', relation: 'Husband'),
        ],
      );
      expect(readersOf(me), {
        '': DoseLanguage.tamil,
        'a': DoseLanguage.tamil,
        'b': DoseLanguage.telugu,
      });
    });
  });

  testWidgets('a medicine that is not for a child says so, and can still be chosen', (
    tester,
  ) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.reminders);
    final product = app.all.all(Col.products).firstWhere((p) => p.name == 'Paracetamol 650');
    app.router.push<void>(Paths.newReminder, extra: product.id).ignore();
    await app.settle();
    expect(find.textContaining('Ask the pharmacist first'), findsNothing);
    await press(app, find.text('Vihaan'));
    expect(
      find.text(
        'Paracetamol 650 is for people from 12 years. Vihaan is 7. Ask the pharmacist first.',
      ),
      findsOne,
    );
    await press(app, find.text('Lakshmi'));
    expect(find.textContaining('Ask the pharmacist first'), findsNothing);
    await press(app, find.text('Vihaan'));
    await press(app, find.text('Save reminder'));
    expect(app.all.all(Col.reminders).where((r) => r.productId == product.id), hasLength(1));
  });
}
