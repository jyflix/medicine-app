// What the app works out from reminders and the doses that were ticked off.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart' show DayDoses;
import '../../core/state/reads.dart';
import 'every_minute.dart';
import 'removals.dart';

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

/// How long before and after its time a dose counts as due.
const dueFor = Duration(hours: 1);

/// How an open dose stands to the clock: more than [dueFor] before its time, around it, or more
/// than [dueFor] past it.
enum Timing { early, due, late }

/// What became of a dose, and what the clock says about one that is still open.
extension DoseFacts on Dose {
  /// The id of its [DoseLog], also before there is one.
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
  /// time, so then this names no time.
  String get outcome => switch (log) {
    null => '',
    final log when log.state == DoseState.skipped => 'Skipped',
    final log => timing(log.at) == Timing.late ? 'Taken' : 'Taken at ${clockLabel(log.at)}',
  };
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
    final open = r.openOn(day, done.values, isOver: day.isBefore(today));
    for (final at in {...open, ...done.keys}) {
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

/// What is counted: tablets, capsules or sachets, and otherwise doses.
String unitOf(DosageForm form) => switch (form) {
  DosageForm.tablet || DosageForm.capsule || DosageForm.sachet => form.label.toLowerCase(),
  _ => 'dose',
};

/// "2 days left".
String lastsWords(Reminder r) => switch (r.daysLeft) {
  null => '',
  _ when r.stockLeft == 0 => 'None left',
  0 => 'Runs out today',
  final days => '${count(days, 'day')} left',
};

/// "6 tablets left, about 3 days".
String stockWords(Reminder r) {
  final left = r.stockLeft;
  if (left == null) return '';
  if (left == 0) return 'None left';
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

/// When [r] is due in a few words, for a list: "8:30 am, 8:30 pm", "4 times a day",
/// "Sun, 1:30 pm", "3 days a week, 8 am".
String rhythmWords(Reminder r) {
  final days = switch (r.weekdays) {
    [] || [1, 2, 3, 4, 5, 6, 7] => '',
    [1, 2, 3, 4, 5] => 'Mon to Fri',
    [6, 7] => 'Weekends',
    final some when some.length > 2 => '${some.length} days a week',
    final some => some.map(weekdayShort).join(', '),
  };
  final times = switch (r.times.length) {
    final many when many > (days.isEmpty ? 2 : 1) => '$many times${days.isEmpty ? ' a day' : ''}',
    _ => r.times.map(minuteLabel).join(', '),
  };
  return days.isEmpty ? times : '$days, $times';
}

/// Why a reminder is not running: "Ended 10 Jun", "Starts 21 Jun". Empty for one that is, and for
/// one that is paused, which its switch shows.
String standing(Reminder r, DateTime today) => switch (r.endsOn) {
  final end? when end.isBefore(today) => 'Ended ${dateLabel(end, today)}',
  _ when r.active && r.startsOn.isAfter(today) => 'Starts ${dateLabel(r.startsOn, today)}',
  _ => '',
};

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

/// Who a reminder is for. An empty [patientId] is the account holder.
Person personOf(AppUser me, String patientId) {
  final p = patientOf(me, patientId);
  if (patientId.isEmpty || (p != null && p.isSelf)) {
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
    me.patients.where((p) => patientId.isEmpty ? p.isSelf : p.id == patientId).firstOrNull;

/// Id of the person with this [name], empty for the account holder. Null when there is nobody of
/// that name.
String? whoIs(AppUser? me, String name) => me == null
    ? null
    : everyoneAt(me)
          .where((p) => p.name.toLowerCase() == name.trim().toLowerCase())
          .firstOrNull
          ?.id;

/// Everyone a reminder can be for, the account holder first.
List<Person> everyoneAt(AppUser me) => [
  personOf(me, ''),
  for (final p in me.patients)
    if (!p.isSelf) personOf(me, p.id),
];

/// "For Lakshmi". Empty for the account holder, who knows.
String forWhom(AppUser? me, Reminder r) {
  final person = me == null ? null : personOf(me, r.patientId);
  return person == null || person.isMe ? '' : 'For ${givenNameOf(person.name)}';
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

/// Whether there is a reminder for somebody else. Then pages say whom a medicine is for. Somebody
/// who only looks after themselves needs no names.
final isSharedProvider = Provider<bool>((ref) {
  final me = ref.watch(meProvider);
  return me != null && ref.watch(remindersProvider).any((r) => !personOf(me, r.patientId).isMe);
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

/// The answers that are on their way, by the id of their dose.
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

/// The doses of one day, with the answers that are still on their way. The day comes without a
/// time, see [dayOf].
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
