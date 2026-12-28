// A dose in the language that somebody at home reads better than English.
//
// Only the amounts that the app offers itself are here. Whatever people typed stays as it is: a
// wrong word about a medicine is worse than none. Somebody who speaks the language and knows
// medicines should read it before anything is changed or added.

import 'dart:ui' show Locale;

import 'package:pharmacy_core/pharmacy_core.dart';

/// "1 tablet, after food" in [language], or null when [r] has a dose of its own words.
String? doseIn(DoseLanguage language, Reminder r) {
  final words = _words[language]!;
  final amount = words.amount(r.dose.trim());
  return amount == null ? null : [amount, ?words.meals[r.meal]].join(', ');
}

/// "Take it now", or only "Now": in these languages one takes what goes in at the mouth, and
/// nobody may do that with a cream or with drops for the eyes.
String takeNowIn(DoseLanguage language, DosageForm form) => switch (form) {
  DosageForm.tablet ||
  DosageForm.capsule ||
  DosageForm.syrup ||
  DosageForm.sachet ||
  DosageForm.inhaler => _words[language]!.takeNow,
  DosageForm.cream ||
  DosageForm.drops ||
  DosageForm.spray ||
  DosageForm.injection ||
  DosageForm.device ||
  DosageForm.care => _words[language]!.now,
};

/// "Take it now: 1 tablet, after food", for a dose whose time has come.
String dueNowIn(DoseLanguage language, Reminder r) =>
    [takeNowIn(language, r.form), ?doseIn(language, r)].join(': ');

/// Who in the family of [me] reads their doses in another language too, by the id that reminders
/// have for them. That is empty for the account holder.
Map<String, DoseLanguage> readersOf(AppUser me) => {
  for (final p in me.patients)
    if (p.reads case final language?) ...{
      p.id: language,
      if (p.relation.toLowerCase() == 'self') '': language,
    },
};

/// For the letters of [language], and for a voice that reads them out in it.
Locale localeOf(DoseLanguage language) => Locale(switch (language) {
  DoseLanguage.hindi => 'hi',
  DoseLanguage.kannada => 'kn',
  DoseLanguage.tamil => 'ta',
  DoseLanguage.telugu => 'te',
});

/// The words of one language.
final class _Words {
  const _Words({
    required this.now,
    required this.takeNow,
    required this.meals,
    required this.units,
    required this.halves,
    required this.others,
  });

  final String now, takeNow;
  final Map<MealTiming, String> meals;

  /// What one is called, and several.
  final Map<String, (String, String)> units;

  /// Half of one, and one and a half. The figure comes first, as with all the others: a word for
  /// half can look much like another number.
  final Map<String, (String, String)> halves;

  /// Amounts that are not counted, such as "A thin layer", by their English words.
  final Map<String, String> others;

  static final _counted = RegExp(r'^(½|1½|\d{1,2}) ([a-z]+?)s?$');
  static final _measured = RegExp(r'^\d{1,3}(?:\.\d)? ml$');

  String? amount(String dose) {
    // The cup in the box has these letters on it.
    if (_measured.hasMatch(dose)) return dose;
    if (others[dose] case final other?) return other;
    final match = _counted.firstMatch(dose);
    if (match == null) return null;
    final count = match[1]!, unit = match[2]!;
    return switch (count) {
      '½' => halves[unit]?.$1,
      '1½' => halves[unit]?.$2,
      '0' => null,
      '1' => switch (units[unit]) {
        null => null,
        final names => '1 ${names.$1}',
      },
      _ => switch (units[unit]) {
        null => null,
        final names => '$count ${names.$2}',
      },
    };
  }
}

const _words = {
  DoseLanguage.hindi: _Words(
    now: 'अभी',
    takeNow: 'अभी लें',
    meals: {
      MealTiming.before: 'खाने से पहले',
      MealTiming.after: 'खाने के बाद',
      MealTiming.withFood: 'खाने के साथ',
    },
    units: {
      'tablet': ('गोली', 'गोलियाँ'),
      'capsule': ('कैप्सूल', 'कैप्सूल'),
      'sachet': ('पैकेट', 'पैकेट'),
      'drop': ('बूँद', 'बूँदें'),
      'puff': ('पफ़', 'पफ़'),
      'injection': ('इंजेक्शन', 'इंजेक्शन'),
    },
    halves: {
      'tablet': ('½ (आधी) गोली', '1½ (डेढ़) गोली'),
      'sachet': ('½ (आधा) पैकेट', '1½ (डेढ़) पैकेट'),
    },
    others: {'A thin layer': 'पतली परत लगाएँ', 'Once': 'एक बार'},
  ),
  DoseLanguage.kannada: _Words(
    now: 'ಈಗ',
    takeNow: 'ಈಗ ತೆಗೆದುಕೊಳ್ಳಿ',
    meals: {
      MealTiming.before: 'ಊಟಕ್ಕೆ ಮೊದಲು',
      MealTiming.after: 'ಊಟದ ನಂತರ',
      MealTiming.withFood: 'ಊಟದ ಜೊತೆ',
    },
    units: {
      'tablet': ('ಮಾತ್ರೆ', 'ಮಾತ್ರೆಗಳು'),
      'capsule': ('ಕ್ಯಾಪ್ಸೂಲ್', 'ಕ್ಯಾಪ್ಸೂಲ್‌ಗಳು'),
      'sachet': ('ಪ್ಯಾಕೆಟ್', 'ಪ್ಯಾಕೆಟ್‌ಗಳು'),
      'drop': ('ಹನಿ', 'ಹನಿಗಳು'),
      'puff': ('ಪಫ್', 'ಪಫ್‌ಗಳು'),
      'injection': ('ಇಂಜೆಕ್ಷನ್', 'ಇಂಜೆಕ್ಷನ್‌ಗಳು'),
    },
    halves: {
      'tablet': ('½ (ಅರ್ಧ) ಮಾತ್ರೆ', '1½ (ಒಂದೂವರೆ) ಮಾತ್ರೆ'),
      'sachet': ('½ (ಅರ್ಧ) ಪ್ಯಾಕೆಟ್', '1½ (ಒಂದೂವರೆ) ಪ್ಯಾಕೆಟ್'),
    },
    others: {'A thin layer': 'ತೆಳುವಾಗಿ ಹಚ್ಚಿ', 'Once': 'ಒಮ್ಮೆ'},
  ),
  DoseLanguage.tamil: _Words(
    now: 'இப்போது',
    takeNow: 'இப்போது எடுத்துக்கொள்ளுங்கள்',
    meals: {
      MealTiming.before: 'உணவுக்கு முன்',
      MealTiming.after: 'உணவுக்குப் பின்',
      MealTiming.withFood: 'உணவுடன்',
    },
    units: {
      'tablet': ('மாத்திரை', 'மாத்திரைகள்'),
      'capsule': ('கேப்ஸ்யூல்', 'கேப்ஸ்யூல்கள்'),
      'sachet': ('பாக்கெட்', 'பாக்கெட்டுகள்'),
      'drop': ('சொட்டு', 'சொட்டுகள்'),
      'puff': ('பஃப்', 'பஃப்கள்'),
      'injection': ('ஊசி', 'ஊசிகள்'),
    },
    halves: {
      'tablet': ('½ (அரை) மாத்திரை', '1½ (ஒன்றரை) மாத்திரை'),
      'sachet': ('½ (அரை) பாக்கெட்', '1½ (ஒன்றரை) பாக்கெட்'),
    },
    others: {'A thin layer': 'மெல்லிய அடுக்காகத் தடவவும்', 'Once': 'ஒரு முறை'},
  ),
  DoseLanguage.telugu: _Words(
    now: 'ఇప్పుడు',
    takeNow: 'ఇప్పుడు తీసుకోండి',
    meals: {
      MealTiming.before: 'భోజనానికి ముందు',
      MealTiming.after: 'భోజనం తర్వాత',
      MealTiming.withFood: 'భోజనంతో పాటు',
    },
    units: {
      'tablet': ('మాత్ర', 'మాత్రలు'),
      'capsule': ('క్యాప్సూల్', 'క్యాప్సూల్స్'),
      'sachet': ('ప్యాకెట్', 'ప్యాకెట్లు'),
      'drop': ('చుక్క', 'చుక్కలు'),
      'puff': ('పఫ్', 'పఫ్‌లు'),
      'injection': ('ఇంజెక్షన్', 'ఇంజెక్షన్లు'),
    },
    halves: {
      'tablet': ('½ (సగం) మాత్ర', '1½ (ఒకటిన్నర) మాత్ర'),
      'sachet': ('½ (సగం) ప్యాకెట్', '1½ (ఒకటిన్నర) ప్యాకెట్'),
    },
    others: {'A thin layer': 'పలుచగా రాయండి', 'Once': 'ఒకసారి'},
  ),
};
