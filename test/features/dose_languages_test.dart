import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/features/care/reminder_edit_screen.dart' show doseChoices;
import 'package:pillion/features/common/dose_languages.dart';
import 'package:pillion_core/pillion_core.dart';

void main() {
  Reminder taking(String dose, [MealTiming meal = MealTiming.any]) => Reminder(
    id: 'r',
    userId: 'u',
    medicine: 'Metformin 500',
    dose: dose,
    times: const [480],
    meal: meal,
    startsOn: DateTime(2026),
    createdAt: DateTime(2026),
  );

  test('every amount the app offers is there in every language, in its own letters', () {
    final own = {
      DoseLanguage.hindi: RegExp(r'[\u0900-\u097F]'),
      DoseLanguage.kannada: RegExp(r'[\u0C80-\u0CFF]'),
      DoseLanguage.tamil: RegExp(r'[\u0B80-\u0BFF]'),
      DoseLanguage.telugu: RegExp(r'[\u0C00-\u0C7F]'),
    };
    for (final language in DoseLanguage.values) {
      void check(String? words, {bool measured = false}) {
        final rest = words!
            .replaceAll(own[language]!, '')
            .replaceAll(RegExp(r'\d+(\.\d)? ml'), '')
            // A joiner that keeps two letters apart, numbers and the comma before the meal.
            .replaceAll(RegExp('[\u200C0-9½(), ]'), '');
        expect(rest, isEmpty, reason: words);
        expect(own[language]!.hasMatch(words), !measured, reason: words);
      }

      expect(own[language]!.hasMatch(language.label), isTrue);
      for (final form in DosageForm.values) {
        check(takeNowIn(language, form));
        for (final dose in doseChoices(form)) {
          check(doseIn(language, taking(dose)), measured: dose.endsWith('ml'));
          for (final meal in MealTiming.values.skip(1)) {
            final words = doseIn(language, taking(dose, meal))!;
            check(words);
            expect(words, startsWith('${doseIn(language, taking(dose))}, '));
          }
        }
      }
    }
  });

  test('numbers stay numbers, and no two amounts read the same', () {
    String? hindi(String dose) => doseIn(DoseLanguage.hindi, taking(dose));
    expect(hindi('1 tablet'), '1 गोली');
    expect(hindi('2 tablets'), '2 गोलियाँ');
    expect(hindi('3 tablets'), '3 गोलियाँ');
    expect(hindi('7.5 ml'), '7.5 ml');
    expect(hindi('½ tablet'), '½ (आधी) गोली');
    expect(hindi('1½ tablets'), '1½ (डेढ़) गोली');
    for (final language in DoseLanguage.values) {
      final all = {
        for (final form in DosageForm.values)
          for (final dose in doseChoices(form)) (dose, doseIn(language, taking(dose))),
      };
      expect({for (final (_, words) in all) words}, hasLength(all.length));
      for (final (dose, words) in all) {
        final figure = RegExp(r'^[\d½.]+').stringMatch(dose);
        if (figure != null) expect(words, startsWith('$figure '), reason: 'Who reads no words.');
      }
    }
  });

  test('nobody is told to take what is not for swallowing', () {
    for (final language in DoseLanguage.values) {
      final take = takeNowIn(language, DosageForm.tablet);
      for (final form in [DosageForm.capsule, DosageForm.syrup, DosageForm.sachet]) {
        expect(takeNowIn(language, form), take);
      }
      for (final form in [
        DosageForm.cream, DosageForm.drops, DosageForm.injection, DosageForm.device, //
        DosageForm.spray, DosageForm.care,
      ]) {
        final now = takeNowIn(language, form);
        expect(take, startsWith('$now '), reason: 'Without "take" it is "now".');
        final due = dueNowIn(language, taking('Something of its own').copyWith(form: form));
        expect(due, now);
      }
    }
    final cream = taking('A thin layer').copyWith(form: DosageForm.cream);
    expect(dueNowIn(DoseLanguage.hindi, cream), 'अभी: पतली परत लगाएँ');
    expect(dueNowIn(DoseLanguage.hindi, taking('1 tablet')), 'अभी लें: 1 गोली');
  });

  test('a dose in words of its own is left alone', () {
    for (final typed in [
      '1 tsp', '0 tablets', '100 tablets', 'one tablet', '1 tablet at night', '½ capsule', //
      '1/2 tablet', '2 tablets SOS', '', '10 units',
    ]) {
      for (final language in DoseLanguage.values) {
        expect(doseIn(language, taking(typed, MealTiming.after)), isNull, reason: typed);
      }
    }
  });
}
