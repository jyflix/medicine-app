// How people and what they take are put into words, for the family page and the medical card.

import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';

/// The relation of the account holder, when they are on their own list of people.
const selfRelation = 'Self';

/// How someone the customer looks after is described.
extension PersonWords on Patient {
  bool get isSelf => relation.toLowerCase() == selfRelation.toLowerCase();

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  /// "68 years", or null when the year of birth is not known.
  String? age(DateTime now) => switch (birthYear) {
    null => null,
    final born when born >= now.year => 'Under 1 year',
    final born => count(now.year - born, 'year'),
  };

  /// "Mother, 68 years".
  String line(DateTime now) =>
      [if (isSelf) 'You' else if (relation.isNotEmpty) relation, ?age(now)].join(', ');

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
  'Blood group: ${who.bloodGroup ?? 'not noted'}',
  'Allergies: ${who.allergies.isEmpty ? 'none noted' : who.allergies.join(', ')}',
  'Conditions: ${who.conditions.isEmpty ? 'none noted' : who.conditions.join(', ')}',
  if (medicines.isEmpty)
    'Medicines now: none noted'
  else ...[
    'Medicines now:',
    for (final r in medicines) '- ${r.medicine}, ${r.howTaken}',
  ],
  '',
  'Written down by the family on ${fullDateLabel(now)}.',
].join('\n');
