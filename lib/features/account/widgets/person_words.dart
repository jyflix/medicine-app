// How people and what they take are put into words, for the family page and the medical card.

import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';

/// How someone the customer looks after is described.
extension PersonWords on Patient {
  /// "68 years", or null when the year of birth is not known.
  String? age(DateTime now) => switch (birthYear) {
    null => null,
    final born when born >= now.year => 'Under 1 year',
    final born => count(now.year - born, 'year'),
  };

  /// The figure alone, for where it stands beside a word that explains it.
  String? years(DateTime now) => switch (birthYear) {
    null => null,
    final born when born >= now.year => 'Under 1',
    final born => '${now.year - born}',
  };

  /// "Mother, 68".
  String line(DateTime now) {
    final who = isSelf ? 'You' : relation;
    return who.isEmpty ? age(now) ?? '' : [who, ?years(now)?.toLowerCase()].join(', ');
  }

  /// What they take at the moment, by the reminders set for them.
  List<Reminder> medicines(Iterable<Reminder> all, DateTime now) {
    final today = dayOf(now);
    return [
      for (final r in all)
        if ((r.patientId == id || (isSelf && r.patientId.isEmpty)) &&
            r.active &&
            !dayOf(r.startsOn).isAfter(today) &&
            (r.endsOn == null || !dayOf(r.endsOn!).isBefore(today)))
          r,
    ]..sort((a, b) => a.medicine.toLowerCase().compareTo(b.medicine.toLowerCase()));
  }
}

/// How a medicine is taken, as one line on the medical card.
extension MedicineWords on Reminder {
  /// "1 tablet, 8:30 am and 8:30 pm, with food".
  String get howTaken => [
    dose,
    [
      joinWords([for (final t in times) minuteLabel(t)]),
      if (weekdays.isNotEmpty && weekdays.length < 7)
        'on ${joinWords([for (final d in weekdays) weekdayShort(d)])}',
    ].join(' '),
    if (meal != MealTiming.any) meal.label.toLowerCase(),
  ].join(', ');
}

/// A medical card as plain words, for a message to a doctor.
String medicalCardText(Patient who, List<Reminder> medicines, DateTime now) => [
  'Medical card of ${who.name}',
  if (who.birthYear case final born?) '${who.age(now)}, born $born',
  'Blood group: ${who.bloodGroup ?? 'not recorded'}',
  'Allergies: ${who.allergies.isEmpty ? 'not recorded' : who.allergies.join(', ')}',
  'Conditions: ${who.conditions.isEmpty ? 'not recorded' : who.conditions.join(', ')}',
  if (medicines.isEmpty)
    'Current medicines: not recorded'
  else ...[
    'Current medicines:',
    for (final r in medicines) '- ${r.medicine}, ${r.howTaken}',
  ],
  '',
  'Entered by the family, ${fullDateLabel(now)}',
].join('\n');
