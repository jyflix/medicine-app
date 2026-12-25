import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart' show DayDoses;
import '../../core/state/reads.dart';
import 'every_minute.dart';
import 'removals.dart';

/// What the app works out from reminders and the doses that were ticked off.

/// The parts of a day that doses are listed under.
enum DayPart {
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening'),
  night('Night');

  const DayPart(this.label);

  final String label;

  /// A night runs past midnight, so 1 am still belongs to one.
  static DayPart of(int minutes) => switch (minutes) {
    < 4 * 60 => night,
    < 12 * 60 => morning,
    < 17 * 60 => afternoon,
    < 21 * 60 => evening,
    _ => night,
  };
}

/// How long before and after its time a dose is simply due.
const dueFor = Duration(hours: 1);

/// How an open dose stands to the clock.
enum Timing { early, due, late }

extension DoseFacts on Dose {
  String get id => 'dose_${reminder.id}_${dueAt.millisecondsSinceEpoch}';
  bool get isTaken => log?.state == DoseState.taken;
  bool get isSkipped => log?.state == DoseState.skipped;
  bool get isOpen => log == null;

  Timing timing(DateTime now) => now.difference(dueAt) > dueFor
      ? Timing.late
      : dueAt.difference(now) > dueFor
      ? Timing.early
      : Timing.due;

  /// Its time passed a while ago and nobody said what happened.
  bool isLate(DateTime now) => isOpen && timing(now) == Timing.late;

  /// Its time has come, not long ago, and it waits for an answer.
  bool isNow(DateTime now) => isOpen && !dueAt.isAfter(now) && timing(now) == Timing.due;

  DayPart get part => DayPart.of(dueAt.hour * 60 + dueAt.minute);

  /// "Taken at 8:04 am". Somebody who ticks a dose off much later may well have taken it on
  /// time, so then this says when it was marked.
  String get outcome {
    final log = this.log;
    if (log == null) return '';
    if (log.state == DoseState.skipped) return 'Skipped';
    final time = clockLabel(log.at);
    return switch (timing(log.at)) {
      Timing.early => 'Taken early at $time',
      Timing.due => 'Taken at $time',
      Timing.late => dayOf(log.at) == dayOf(dueAt) ? 'Marked taken at $time' : 'Marked taken later',
    };
  }
}

/// The doses of [day], soonest first. [logs] are the ones ticked off that day, by reminder.
///
/// What was ticked off always counts, also when the reminder was changed or paused since.
List<Dose> dosesOf(
  DateTime day, {
  required DateTime today,
  required Iterable<Reminder> reminders,
  required Map<String, List<DoseLog>> logs,
}) {
  final doses = <Dose>[];
  for (final r in reminders) {
    final done = {for (final log in logs[r.id] ?? const <DoseLog>[]) log.dueAt: log};
    final due = {
      for (final at in r.dosesOn(day))
        // Nobody could have been reminded before the reminder was there.
        if (done.containsKey(at) || at.isAfter(r.createdAt.subtract(dueFor))) at,
    };
    if (day.isBefore(today)) {
      // On an earlier day the times may have been others. A dose taken then stands for one of
      // today's times, or changing a reminder would look like having missed it all along.
      var spare = done.keys.where((at) => !due.contains(at)).length;
      due.removeWhere((at) => !done.containsKey(at) && spare-- > 0);
    }
    for (final at in {...due, ...done.keys}) {
      doses.add((reminder: r, dueAt: at, log: done[at]));
    }
  }
  return doses..sort((a, b) {
    final byTime = a.dueAt.compareTo(b.dueAt);
    return byTime != 0 ? byTime : a.reminder.medicine.compareTo(b.reminder.medicine);
  });
}

/// How [day] went, for the ring, the week and the calendar.
DayDoses tally(DateTime day, List<Dose> doses) => DayDoses(
  day,
  taken: doses.where((d) => d.isTaken).length,
  skipped: doses.where((d) => d.isSkipped).length,
  total: doses.length,
);

/// What to take next: every open dose that shares the first moment from about now on. Looks
/// a week ahead, because reminders repeat by weekday.
List<Dose> upNext(DateTime now, List<Dose> Function(DateTime day) dosesOn) {
  for (var d = 0; d <= 7; d++) {
    final open = dosesOn(DateTime(now.year, now.month, now.day + d))
        .where((dose) => dose.isOpen && !dose.isLate(now));
    if (open.isEmpty) continue;
    return [...open.where((dose) => dose.dueAt == open.first.dueAt)];
  }
  return const [];
}

/// When [r] is first due after [now]. Null when it is paused or over.
DateTime? nextDue(Reminder r, DateTime now) {
  final from = r.startsOn.isAfter(now) ? r.startsOn : now;
  for (var d = 0; d <= 7; d++) {
    for (final at in r.dosesOn(DateTime(from.year, from.month, from.day + d))) {
      if (at.isAfter(now)) return at;
    }
  }
  return null;
}

/// Whole days on the calendar from [a] to [b], also across a change of the clocks.
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

// ── Counting what is left ───────────────────────────────────────────────────

/// How many tablets, capsules or sachets a pack holds, read from words such as "Strip of 15
/// chewable tablets". Null for anything that is not counted out.
int? unitsInPack(Product p) => int.tryParse(
  RegExp(
        r'(\d{1,4})\s+(?:[a-z]+\s+)?(?:tablet|capsule|sachet)',
        caseSensitive: false,
      ).firstMatch(p.pack)?[1] ??
      '',
);

/// What is counted: tablets, capsules or sachets, and otherwise doses.
String unitOf(DosageForm form) => switch (form) {
  DosageForm.tablet || DosageForm.capsule || DosageForm.sachet => form.label.toLowerCase(),
  _ => 'dose',
};

/// "6 tablets left, about 3 days".
String stockWords(Reminder r) {
  final left = r.stockLeft;
  if (left == null) return '';
  if (left == 0) return 'None left at home';
  final days = r.daysLeft!;
  return '${count(left, unitOf(r.form))} left, '
      '${days == 0 ? 'less than a day' : 'about ${count(days, 'day')}'}';
}

/// The order that brings more of what is running low, and how many tablets came with it. Those
/// are 0 while it is on its way. Null when nothing was ordered.
({Order order, int units})? supplyOf(
  Reminder r, {
  required Product? product,
  required Iterable<Order> orders,
  required DateTime now,
}) {
  if (product == null) return null;
  for (final order in orders) {
    final packs = order.lines.where((l) => l.productId == product.id).firstOrNull?.qty;
    if (packs == null || order.status.isFailed) continue;
    if (order.status.isOpen) return (order: order, units: 0);
    final came = order.timeOf(OrderStatus.delivered), inPack = unitsInPack(product);
    if (came == null || inPack == null || !came.isAfter(r.createdAt)) continue;
    // Counted in, it is no longer low, so this can never offer the same packs twice.
    final fills = (r.stockLeft ?? 0) + packs * inPack > r.refillAt;
    if (fills && now.difference(came) < const Duration(days: 3)) {
      return (order: order, units: packs * inPack);
    }
  }
  return null;
}

// ── Words ───────────────────────────────────────────────────────────────────

/// What the button says that takes [doses] at once: "Take now", "Take both", "Take all 3".
String takeWords(int doses) => switch (doses) {
  1 => 'Take now',
  2 => 'Take both',
  _ => 'Take all $doses',
};

/// "1 tablet, with food".
String doseWords(Reminder r) =>
    [r.dose, if (r.meal != MealTiming.any) r.meal.label.toLowerCase()].join(', ');

/// "8:30 am and 8:30 pm".
String timesWords(Iterable<int> times) => joinWords([for (final m in times) minuteLabel(m)]);

/// "Every day", "Monday to Friday", "Mon, Wed and Fri".
String daysWords(List<int> weekdays) => switch (weekdays) {
  [] || [1, 2, 3, 4, 5, 6, 7] => 'Every day',
  [1, 2, 3, 4, 5] => 'Monday to Friday',
  [6, 7] => 'Weekends',
  _ => joinWords([for (final d in weekdays) weekdayShort(d)]),
};

/// "8:30 am and 8:30 pm", "Mon, Wed and Fri at 8 am".
String scheduleWords(Reminder r) => r.weekdays.isEmpty || r.weekdays.length == 7
    ? timesWords(r.times)
    : '${daysWords(r.weekdays)} at ${timesWords(r.times)}';

/// Why a reminder is quiet, or what else there is to know about it. Often nothing.
String standing(Reminder r, DateTime today) {
  final end = r.endsOn;
  if (end != null && end.isBefore(today)) return 'Ended on ${dateLabel(end, today)}';
  if (!r.active) return 'Paused';
  if (r.startsOn.isAfter(today)) return 'Starts on ${dateLabel(r.startsOn, today)}';
  if (r.needsRefill) return stockWords(r);
  return end == null ? '' : 'Until ${dateLabel(end, today)}';
}

/// "Today, 18 Jun", "Mon, 15 Jun".
String dayTitle(DateTime day, DateTime now) {
  final name = dayLabel(day, now), date = dateLabel(day, now);
  return '${name == date ? weekdayShort(day.weekday) : name}, $date';
}

/// A moment inside a sentence: "at 8:30 pm", "tomorrow at 6:30 am", "on Sunday at 1:30 pm".
String whenWords(DateTime at, DateTime now) {
  final day = dayLabel(at, now), time = clockLabel(at);
  return switch (day) {
    'Today' => 'at $time',
    'Tomorrow' || 'Yesterday' => '${day.toLowerCase()} at $time',
    _ => 'on $day at $time',
  };
}

/// Somebody a reminder can be for, and the language their doses are written in once more.
typedef Person = ({String id, String name, int tint, bool isMe, DoseLanguage? reads});

/// Customers can put themselves on their own list of people.
bool _isSelf(Patient p) => p.relation.toLowerCase() == 'self';

/// Who a reminder is for. An empty [patientId] is the account holder.
Person personOf(AppUser me, String patientId) {
  final p = patientOf(me, patientId);
  if (patientId.isEmpty || (p != null && _isSelf(p))) {
    return (id: '', name: me.name, tint: me.tint, isMe: true, reads: p?.reads);
  }
  return (
    id: patientId,
    name: p?.name ?? 'Family member',
    tint: tintOf(patientId),
    isMe: false,
    reads: p?.reads,
  );
}

/// What is written down about the person with [patientId]. An empty one is the account holder,
/// about whom there may be nothing.
Patient? patientOf(AppUser me, String patientId) =>
    me.patients.where((p) => patientId.isEmpty ? _isSelf(p) : p.id == patientId).firstOrNull;

/// Everyone a reminder can be for, the account holder first.
List<Person> everyoneAt(AppUser me) => [
  personOf(me, ''),
  for (final p in me.patients)
    if (!_isSelf(p)) personOf(me, p.id),
];

/// The first word of a name: "Lakshmi".
String firstWord(String name) => name.trim().split(RegExp(r'\s+')).first;

/// "For Lakshmi". Empty for the account holder, who knows.
String forWhom(AppUser? me, Reminder r) {
  final person = me == null ? null : personOf(me, r.patientId);
  return person == null || person.isMe ? '' : 'For ${firstWord(person.name)}';
}

/// The reminders of each person who has any, the account holder first.
Map<Person, List<Reminder>> byPerson(AppUser me, Iterable<Reminder> reminders) {
  final lists = <Person, List<Reminder>>{for (final p in everyoneAt(me)) p: []};
  for (final r in reminders) {
    (lists[personOf(me, r.patientId)] ??= []).add(r);
  }
  return lists..removeWhere((_, list) => list.isEmpty);
}

// ── Live reads ──────────────────────────────────────────────────────────────

/// Every reminder, the earliest in the day first.
final remindersProvider = Provider<List<Reminder>>((ref) {
  final gone = ref.watch(removedProvider);
  return ref.rows(Col.reminders)
    ..removeWhere((r) => gone.contains(r.id))
    ..sort((a, b) {
      final byTime = (a.times.firstOrNull ?? 0).compareTo(b.times.firstOrNull ?? 0);
      return byTime != 0 ? byTime : a.medicine.toLowerCase().compareTo(b.medicine.toLowerCase());
    });
});

/// Refill plans, the next one due first and paused ones last.
final refillsProvider = Provider<List<RefillPlan>>((ref) {
  final gone = ref.watch(removedProvider);
  return ref.rows(Col.refills)
    ..removeWhere((p) => gone.contains(p.id))
    ..sort((a, b) => a.active == b.active ? a.nextOn.compareTo(b.nextOn) : (a.active ? -1 : 1));
});

/// The customer's prescriptions, the newest first.
final papersProvider = Provider<List<Prescription>>((ref) {
  final gone = ref.watch(removedProvider);
  return [...ref.watch(prescriptionsProvider).where((rx) => !gone.contains(rx.id))];
});

/// Orders that cannot go on before they have another prescription than the one with this id: the
/// pharmacist did not accept it, or not for them.
final stuckOrdersProvider = Provider.autoDispose.family<List<Order>, String>(
  (ref, rxId) => [
    for (final o in ref.watch(ordersProvider))
      if (o.prescriptionId == rxId && ref.watch(rxNeedProvider(o.id)) == RxNeed.another) o,
  ],
);

/// Reminders whose medicine is running out, the most urgent first.
final runningLowProvider = Provider<List<Reminder>>(
  (ref) =>
      [...ref.watch(remindersProvider).where((r) => r.active && r.needsRefill)]
        ..sort((a, b) => a.daysLeft!.compareTo(b.daysLeft!)),
);

/// An answer on its way to the pharmacy's records.
typedef Answer = ({DoseState? state, DateTime at});

/// Ticks doses off. The answer shows at once and is taken back if it is refused.
final answersProvider = NotifierProvider<Answers, Map<String, Answer>>(Answers.new);

final class Answers extends Notifier<Map<String, Answer>> {
  @override
  Map<String, Answer> build() => const {};

  /// Null [answer] takes back what was said before.
  Future<void> give(Dose dose, DoseState? answer) async {
    final Answer mine = (state: answer, at: ref.read(clockProvider)());
    state = {...state, dose.id: mine};
    try {
      await ref.read(apiProvider).logDose(dose.reminder.id, dose.dueAt, answer);
    } finally {
      // Somebody quick may have changed their mind already, and then the newer one counts.
      if (ref.mounted && state[dose.id] == mine) state = {...state}..remove(dose.id);
    }
  }

  /// The same answer for several doses at once.
  Future<void> giveAll(Iterable<Dose> doses, DoseState? answer) =>
      Future.wait([for (final dose in doses) give(dose, answer)]);
}

/// Everything ticked off, by day and reminder, so a look back does not search all of it.
final _logsProvider = Provider<Map<DateTime, Map<String, List<DoseLog>>>>((ref) {
  final days = <DateTime, Map<String, List<DoseLog>>>{};
  for (final log in ref.rows(Col.doses)) {
    ((days[dayOf(log.dueAt)] ??= {})[log.reminderId] ??= []).add(log);
  }
  return days;
});

/// The doses of one day, with the answers that are still on their way.
final dosesProvider = Provider.autoDispose.family<List<Dose>, DateTime>((ref, day) {
  final answers = ref.watch(answersProvider);
  return [
    for (final dose in dosesOf(
      day,
      today: dayOf(ref.watch(clockProvider)()),
      reminders: ref.watch(remindersProvider),
      logs: ref.watch(_logsProvider)[day] ?? const {},
    ))
      switch (answers[dose.id]) {
        null => dose,
        (state: null, at: _) => (reminder: dose.reminder, dueAt: dose.dueAt, log: null),
        (:final state?, :final at) => (
          reminder: dose.reminder,
          dueAt: dose.dueAt,
          log: DoseLog(
            id: dose.id,
            userId: dose.reminder.userId,
            reminderId: dose.reminder.id,
            dueAt: dose.dueAt,
            state: state,
            at: at,
          ),
        ),
      },
  ];
});

/// Today's doses whose time has come and that nobody has answered, the earliest first.
final waitingDosesProvider = Provider.autoDispose<List<Dose>>((ref) {
  final now = ref.watch(minuteProvider);
  return [
    ...ref
        .watch(dosesProvider(dayOf(now)))
        .where((dose) => dose.isOpen && !dose.dueAt.isAfter(now)),
  ];
});
