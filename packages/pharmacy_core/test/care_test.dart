import 'dart:io';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

Reminder reminder({
  String id = '',
  String medicine = 'Metformin',
  DosageForm form = DosageForm.tablet,
  String dose = '1 tablet',
  List<int> times = const [480, 1200],
  List<int> weekdays = const [],
  DateTime? from,
  DateTime? to,
  int? left,
  int refillAt = 5,
  String patientId = '',
  String? productId,
}) => Reminder(
  id: id,
  userId: '',
  patientId: patientId,
  medicine: medicine,
  form: form,
  dose: dose,
  times: times,
  weekdays: weekdays,
  startsOn: from ?? DateTime(2026, 6, 15),
  endsOn: to,
  stockLeft: left,
  refillAt: refillAt,
  productId: productId,
  createdAt: DateTime(2020),
);

/// Reminders as their first and last day in June, times, dose, and how many are left.
List<List<Object?>> rows(Iterable<Reminder> reminders) => [
  for (final r in reminders) [r.startsOn.day, r.endsOn?.day, r.times, r.dose, r.stockLeft],
];

RefillPlan plan({
  String id = '',
  String title = 'Sugar and pressure',
  Map<String, int> items = const {'para': 2},
  int every = 30,
  DateTime? next,
}) => RefillPlan(
  id: id,
  userId: '',
  title: title,
  items: [for (final e in items.entries) CartItem(productId: e.key, qty: e.value)],
  everyDays: every,
  nextOn: next ?? DateTime(2026, 7),
  createdAt: DateTime(2020),
);

/// Set while this file runs again under another time zone.
final zone = Platform.environment['PHARMACY_TEST_ZONE'];

void main() {
  late World w;
  late Rpc me;
  setUp(() {
    w = World();
    me = w.as('cust');
  });

  Reminder saved(String id) => w.db.get(Col.reminders, id);
  List<Notice> notices() => w.db.all(Col.notices).toList();

  group('a reminder', () {
    test('is saved tidily, with its times in order', () async {
      final r = await me.saveReminder(
        reminder(
          medicine: ' Metformin 500 ',
          dose: ' 1 tablet ',
          times: [1200, 480, 480],
          weekdays: [5, 1, 5],
          productId: 'para',
        ),
      );
      expect((r.userId, r.medicine, r.dose), ('cust', 'Metformin 500', '1 tablet'));
      expect(r.times, [480, 1200]);
      expect(r.weekdays, [1, 5]);
      expect((r.createdAt, r.productId), (w.time, 'para'));
      expect(saved(r.id).toJson(), r.toJson());

      w.time = w.time.add(const Duration(days: 40));
      final edited = await me.saveReminder(r.copyWith(dose: '2 tablets', createdAt: w.time));
      expect((edited.id, edited.dose, edited.createdAt), (r.id, '2 tablets', r.createdAt));
      expect(w.db.all(Col.reminders), hasLength(1));
    });

    test('forgets a product the shop no longer has', () async {
      final r = await me.saveReminder(reminder(productId: 'made-up'));
      expect(r.productId, isNull);
    });

    test('is refused when it could never work', () async {
      final day = DateTime(2026, 6, 15);
      for (final bad in [
        reminder(medicine: ' '),
        reminder(times: []),
        reminder(times: [-1]),
        reminder(times: [1440]),
        reminder(times: [for (var i = 0; i < 9; i++) i * 60]),
        reminder(weekdays: [0, 1]),
        reminder(weekdays: [1, 8]),
        reminder(to: day.subtract(const Duration(days: 1))),
        reminder(from: DateTime(2027, 6, 17)),
        // Monday to Wednesday, but only on Sundays.
        reminder(to: DateTime(2026, 6, 17), weekdays: [7]),
        reminder(patientId: 'made-up'),
      ]) {
        await w.refuses('bad-input', () => me.saveReminder(bad));
      }
      await me.saveReminder(reminder(to: day));
      await me.saveReminder(reminder(to: DateTime(2026, 6, 17), weekdays: [3]));
      await me.saveReminder(reminder(from: DateTime(2027, 6, 16)));
      await me.saveReminder(
        reminder(times: [for (var i = 0; i < 8; i++) i * 60], weekdays: [1, 7]),
      );
    });

    test('can be paused and is kept to fifty', () async {
      final first = await me.saveReminder(reminder());
      for (var i = 1; i < 50; i++) {
        await me.saveReminder(reminder());
      }
      await w.refuses('too-many', () => me.saveReminder(reminder()));
      expect((await me.saveReminder(first.copyWith(active: false))).active, isFalse);
      await w.as('other').saveReminder(reminder());
    });

    test('belongs to one person, and so do its doses', () async {
      final r = await me.saveReminder(reminder(left: 10));
      final due = DateTime(2026, 6, 15, 8);
      await me.logDose(r.id, due, DoseState.taken);
      final other = w.as('other');
      await w.refuses('not-found', () => other.saveReminder(r));
      await w.refuses('not-found', () => other.deleteReminder(r.id));
      await w.refuses('not-found', () => other.logDose(r.id, due, null));
      await w.refuses('not-found', () => me.saveReminder(reminder(id: 'made-up')));
      await w.refuses('not-found', () => me.deleteReminder('made-up'));
      await w.refuses('not-found', () => me.logDose('made-up', due, null));

      final kept = await me.saveReminder(reminder());
      await me.logDose(kept.id, due, DoseState.skipped);
      await me.deleteReminder(r.id);
      expect(w.db.all(Col.reminders).single.id, kept.id);
      expect(w.db.all(Col.doses).single.reminderId, kept.id);
    });
  });

  group('the days of a reminder', () {
    test('follow its first day, last day and weekdays', () {
      final r = reminder(
        from: DateTime(2026, 6, 15, 18, 30),
        to: DateTime(2026, 6, 26),
        weekdays: [1, 5],
      );
      final due = [
        for (var d = 1; d <= 30; d++)
          if (r.dueOnDay(DateTime(2026, 6, d, 23, 59))) d,
      ];
      expect(due, [15, 19, 22, 26]);
      expect(r.copyWith(active: false).dueOnDay(DateTime(2026, 6, 15)), isFalse);
      expect(r.dosesOn(DateTime(2026, 6, 16)), isEmpty);
      expect(r.dosesOn(DateTime(2026, 6, 19, 22)), [
        DateTime(2026, 6, 19, 8),
        DateTime(2026, 6, 19, 20),
      ]);
    });

    test('does not ask twice for a dose that was taken a little earlier or later', () {
      List<String> open(
        List<double> hours, {
        List<int> times = const [480, 1200],
        DoseState state = DoseState.taken,
        bool isOver = false,
      }) => [
        for (final at in reminder(times: times).openOn(DateTime(2026, 6, 18), [
          for (final hour in hours)
            DoseLog(
              id: '$hour',
              userId: '',
              reminderId: '',
              dueAt: DateTime(2026, 6, 18, 0, (hour * 60).round()),
              state: state,
              at: DateTime(2026, 6, 18, 12),
            ),
        ], isOver: isOver))
          '${at.hour}:${at.minute}',
      ];
      expect(open([]), ['8:0', '20:0']);
      expect(open([8]), ['20:0']);
      expect(open([8], state: DoseState.skipped), ['20:0']);
      // Eight in India is half past six in Dubai. Or the dose was moved after it was taken.
      expect(open([6.5]), ['20:0']);
      expect(open([9]), ['20:0']);
      expect(open([6.5, 18.5]), isEmpty);
      expect(open([6.5], state: DoseState.skipped), ['8:0', '20:0'], reason: 'None was taken.');
      // Tonight's dose must ring, also when the one in the morning was dropped after it.
      expect(open([8], times: [1200]), ['20:0']);
      expect(open([8], times: [660]), ['11:0']);
      // One dose never stands for two.
      expect(open([8, 8.5], times: [480, 540, 600]), ['10:0']);
      expect(open([4.5, 7.5, 10.5], times: [360, 540, 720, 900]), ['15:0']);
      // What is over cannot be asked for any more, so there it counts for any time.
      expect(open([8], times: [1200], isOver: true), isEmpty);
      expect(open([12], state: DoseState.skipped, isOver: true), ['20:0']);
    });
  });

  group('logging a dose', () {
    final due = DateTime(2026, 6, 15, 8);

    test('keeps one record per dose, whatever is tapped', () async {
      final r = await me.saveReminder(reminder());
      await me.logDose(r.id, due, DoseState.taken);
      final log = w.db.all(Col.doses).single;
      expect(
        (log.userId, log.reminderId, log.dueAt, log.state, log.at),
        ('cust', r.id, due, DoseState.taken, w.time),
      );
      await me.logDose(r.id, due, DoseState.skipped);
      expect(w.db.all(Col.doses).single.state, DoseState.skipped);
      await me.logDose(r.id, due, null);
      expect(w.db.all(Col.doses), isEmpty);
      await me.logDose(r.id, due, null);
    });

    test('keeps the count at home right through every change of mind', () async {
      final r = await me.saveReminder(reminder(left: 20, times: [480, 840, 1200]));
      final random = Random(3);
      final truth = <DateTime, DoseState>{};
      final doses = [for (var d = 15; d < 20; d++) ...r.dosesOn(DateTime(2026, 6, d))];
      w.time = DateTime(2026, 6, 20, 11);
      for (var step = 0; step < 300; step++) {
        final at = doses[random.nextInt(doses.length)];
        final next = [DoseState.taken, DoseState.skipped, null][random.nextInt(3)];
        await me.logDose(r.id, at, next);
        next == null ? truth.remove(at) : truth[at] = next;
        final taken = truth.values.where((s) => s == DoseState.taken).length;
        expect(saved(r.id).stockLeft, 20 - taken, reason: 'step $step');
        expect({for (final d in w.db.all(Col.doses)) d.dueAt: d.state}, truth);
      }
    });

    test('uses as many units as the dose says', () async {
      for (final (form, dose, units) in [
        (DosageForm.tablet, '1 tablet', 1),
        (DosageForm.tablet, '2 tablets', 2),
        (DosageForm.tablet, '2', 2),
        (DosageForm.tablet, '3 x 500 mg', 3),
        (DosageForm.tablet, '500 mg', 1),
        (DosageForm.tablet, '10 mg', 1),
        (DosageForm.tablet, 'Half a tablet', 1),
        (DosageForm.tablet, '1/2 tablet', 1),
        (DosageForm.tablet, '½ tablet', 1),
        (DosageForm.tablet, '0.5 tablet', 1),
        // Better to refill a little early than to run out without a warning.
        (DosageForm.tablet, '1½ tablets', 2),
        (DosageForm.tablet, '1 1/2 tablets', 2),
        (DosageForm.tablet, '2.5 tablets', 3),
        (DosageForm.tablet, '0 tablets', 1),
        (DosageForm.tablet, '', 1),
        (DosageForm.capsule, '2 Capsules', 2),
        (DosageForm.sachet, '2 sachets', 2),
        (DosageForm.syrup, '10 ml', 1),
        (DosageForm.syrup, '10', 1),
        (DosageForm.drops, '2 drops', 1),
        (DosageForm.inhaler, '2 puffs', 1),
      ]) {
        final r = await me.saveReminder(reminder(form: form, dose: dose, left: 100));
        await me.logDose(r.id, due, DoseState.taken);
        expect(saved(r.id).stockLeft, 100 - units, reason: '$form "$dose"');
        await me.logDose(r.id, due, DoseState.skipped);
        expect(saved(r.id).stockLeft, 100, reason: '$form "$dose"');
      }
    });

    test('never counts below none, and leaves untracked medicines alone', () async {
      final few = await me.saveReminder(reminder(left: 1, dose: '2 tablets'));
      await me.logDose(few.id, due, DoseState.taken);
      expect(saved(few.id).stockLeft, 0);
      await me.logDose(few.id, due, null);
      expect(saved(few.id).stockLeft, 1, reason: 'there was only one to put back');
      await me.logDose(few.id, due, DoseState.taken);
      await me.saveReminder(saved(few.id).copyWith(dose: '4 tablets', stockLeft: () => 30));
      await me.logDose(few.id, due, DoseState.skipped);
      expect(saved(few.id).stockLeft, 31, reason: 'it was one, whatever the dose is now');
      final untracked = await me.saveReminder(reminder());
      await me.logDose(untracked.id, due, DoseState.taken);
      expect(saved(untracked.id).stockLeft, isNull);
      expect(saved(untracked.id).toJson(), untracked.toJson());
    });

    test('is refused when it cannot be part of the reminder', () async {
      final r = await me.saveReminder(
        reminder(from: DateTime(2026, 6, 10), to: DateTime(2026, 6, 14)),
      );
      Future<void> log(DateTime at) => me.logDose(r.id, at, DoseState.taken);
      for (final wrong in [
        // The time of the tap instead of the time of the dose.
        DateTime(2026, 6, 12, 8, 0, 1),
        DateTime(2026, 6, 12, 8, 0, 0, 1),
        DateTime(2026, 6, 8, 20),
        DateTime(2026, 6, 15, 8),
        DateTime(1970),
        DateTime(1, 1, 1, 8),
        DateTime(9999, 1, 1, 8),
      ]) {
        await w.refuses('bad-input', () => log(wrong));
      }
      await log(DateTime(2026, 6, 10, 8));
      await log(DateTime(2026, 6, 14, 20));
    });

    test('works for a paused reminder, and for doses from before its times moved', () async {
      final r = await me.saveReminder(reminder(left: 10));
      await me.logDose(r.id, due, DoseState.taken);
      await me.saveReminder(
        saved(r.id).copyWith(times: [540], startsOn: DateTime(2026, 6, 20), active: false),
      );
      await me.logDose(r.id, due, DoseState.skipped);
      expect(saved(r.id).stockLeft, 10);
      await me.logDose(r.id, due, null);
      await w.refuses('bad-input', () => me.logDose(r.id, due, DoseState.taken));
    });

    test('is possible all day, but not for days to come', () async {
      final r = await me.saveReminder(reminder(times: [30, 480, 1380]));
      Future<void> log(int day, int hour, [int minute = 0]) =>
          me.logDose(r.id, DateTime(2026, 6, day, hour, minute), DoseState.taken);
      w.time = DateTime(2026, 6, 15, 0, 5);
      await log(15, 23);
      await w.refuses('too-early', () => log(16, 8));
      await w.refuses('too-early', () => log(22, 8));
      w.time = DateTime(2026, 6, 15, 23, 50);
      await log(16, 0, 30);
    });

    test('is not possible for long ago', () async {
      final r = await me.saveReminder(reminder(from: DateTime(1900)));
      Future<void> log(DateTime at) => me.logDose(r.id, at, DoseState.taken);
      await w.refuses('too-late', () => log(DateTime(1900, 1, 1, 8)));
      await w.refuses('too-late', () => log(DateTime(2026, 3, 1, 8)));
      await log(DateTime(2026, 3, 15, 8));
    });

    test('is marked only so often in one day', () async {
      final r = await me.saveReminder(reminder());
      Future<void> log(int minute, [DoseState? state = DoseState.taken]) =>
          me.logDose(r.id, DateTime(2026, 6, 15, 8, minute), state);
      for (var i = 0; i < 24; i++) {
        await log(i);
      }
      await w.refuses('too-many', () => log(24));
      await log(0, DoseState.skipped);
      await log(0, null);
      await log(24);
      await me.logDose(r.id, DateTime(2026, 6, 16, 8), DoseState.taken);
    });

    test('works by the clock of the phone, wherever it is', () async {
      const times = [0, 8 * 60, 23 * 60 + 59];
      for (var offset = -12 * 60; offset <= 14 * 60; offset += 15) {
        // The instant that phone means when its clock reads this.
        DateTime there(int day, [int minutes = 0]) =>
            DateTime.utc(2026, 6, day).add(Duration(minutes: minutes - offset)).toLocal();
        final r = await me.saveReminder(
          reminder(times: times, from: there(15), to: there(16), left: 6),
        );
        for (final day in [15, 16]) {
          for (final minutes in times) {
            // At the very start of that day over there, and at the very end.
            w.time = there(day, minutes == 0 ? 24 * 60 - 1 : 0);
            await me.logDose(r.id, there(day, minutes), DoseState.taken);
          }
        }
        expect(saved(r.id).stockLeft, 0, reason: '$offset minutes ahead of UTC');
        await me.deleteReminder(r.id);
      }
    });

    test('works on every day of the year, also when the clocks change', () async {
      const times = [0, 60, 90, 150, 480, 1439];
      for (var d = 0; d < 365; d++) {
        final day = DateTime(2026, 1, 1 + d);
        // The shortest course there is: the first day is also the last.
        final r = await me.saveReminder(reminder(times: times, from: day, to: day));
        for (final dose in r.dosesOn(day)) {
          // Right when the day starts, and right before it ends.
          for (final at in [day, DateTime(2026, 1, 1 + d, 23, 59)]) {
            w.time = at;
            await me.logDose(r.id, dose, at == day ? DoseState.skipped : DoseState.taken);
          }
        }
        await me.deleteReminder(r.id);
      }
    });
  });

  group('running out', () {
    Future<void> take(Reminder r, int day, [DoseState? state = DoseState.taken]) {
      w.time = DateTime(2026, 6, day, 11);
      return me.logDose(r.id, DateTime(2026, 6, day, 8), state);
    }

    test('can be seen coming', () {
      expect(reminder().daysLeft, isNull, reason: 'nobody counts them');
      expect(reminder(left: 15).daysLeft, 7);
      expect(reminder(left: 15, dose: '2 tablets').daysLeft, 3);
      expect(reminder(left: 1).daysLeft, 0);
      expect(reminder(left: 6, times: const [480], weekdays: const [7]).daysLeft, 42);
    });

    test('is said once, on the dose that crosses the level', () async {
      final r = await me.saveReminder(reminder(left: 7, productId: 'para'));
      await take(r, 15);
      expect(notices(), isEmpty);
      await take(r, 16);
      expect(
        [for (final n in notices()) (n.userId, n.title, n.body, n.route)],
        [
          (
            'cust',
            'Metformin is running out',
            '5 left at home. Order a refill now.',
            Paths.product('para'),
          ),
        ],
      );
      for (var day = 17; day < 22; day++) {
        await take(r, day);
      }
      expect(saved(r.id).stockLeft, 0);
      expect(notices(), hasLength(1), reason: 'they know');
    });

    test('is not repeated when a tap is undone and done again', () async {
      final r = await me.saveReminder(reminder(left: 6));
      await take(r, 15);
      await take(r, 15, null);
      await take(r, 15);
      await take(r, 15, DoseState.skipped);
      await take(r, 15);
      expect(notices(), hasLength(1));
      expect(notices().single.route, Paths.customerCare, reason: 'the shop does not sell it');
    });

    test('is said again after a refill', () async {
      final r = await me.saveReminder(reminder(left: 6));
      await take(r, 15);
      await me.saveReminder(saved(r.id).copyWith(stockLeft: () => 6));
      await take(r, 16);
      expect(notices(), hasLength(2));
    });

    test('is said to everyone who takes the same medicine', () async {
      final r = await me.saveReminder(reminder(left: 6));
      await take(r, 15);
      final theirs = await w.as('other').saveReminder(reminder(left: 6));
      await w.as('other').logDose(theirs.id, DateTime(2026, 6, 15, 8), DoseState.taken);
      expect([for (final n in notices()) n.userId], ['cust', 'other']);
    });

    test('says so when the last ones are gone', () async {
      final r = await me.saveReminder(reminder(left: 2, dose: '2 tablets', refillAt: 0));
      await take(r, 15);
      expect(notices().single.body, 'None left at home. Order a refill now.');
    });

    test('does not lead to a product that is off sale', () async {
      final r = await me.saveReminder(reminder(left: 6, productId: 'para'));
      await w.as('shop1').setProductActive('para', false);
      await take(r, 15);
      expect(notices().single.route, Paths.customerCare);
    });
  });

  group('reminders from a prescription', () {
    late String rx;
    List<Reminder> mine([Iterable<String>? ids]) => [
      for (final r in w.db.all(Col.reminders))
        if (r.userId == 'cust' && (ids == null || ids.contains(r.id))) r,
    ];
    Future<void> write(Map<String, Directions> how) =>
        w.as('shop1').reviewPrescription(rx, approve: true, found: {'amox': true}, directions: how);

    setUp(() async => rx = await w.prescription());

    test('are all made at once, just as it stands there', () async {
      await write(const {
        'para': Directions(morning: 1, night: 1, meal: MealTiming.after, note: 'With water'),
        'amox': Directions(noon: 0.5),
      });
      await me.placeOrder(w.draft({'para': 3, 'amox': 1}, rx: rx));
      final made = mine(await me.startReminders(rx));
      expect(rows(made), [
        [
          15,
          null,
          [480, 1260],
          '1 tablet',
          30,
        ],
        [
          15,
          null,
          [780],
          '½ tablet',
          10,
        ],
      ]);
      final first = made.first;
      expect(
        (first.medicine, first.productId, first.meal, first.note, first.active),
        (w.product('para').name, 'para', MealTiming.after, 'With water', true),
      );
    });

    test('have a row for each amount, and share the strip', () async {
      await write(const {'para': Directions(morning: 1, night: 2)});
      await me.placeOrder(w.draft({'para': 3, 'amox': 1}, rx: rx));
      final ids = await me.startReminders(rx, times: const [420, 780, 1290]);
      expect(rows(mine(ids)), [
        [
          15,
          null,
          [420],
          '1 tablet',
          10,
        ],
        [
          15,
          null,
          [1290],
          '2 tablets',
          20,
        ],
      ]);
    });

    test('give a course all its days, whenever it begins', () async {
      await write(const {'amox': Directions(morning: 1, noon: 1, night: 1, days: 5)});
      w.time = DateTime(2026, 6, 15, 14);
      final made = mine(await me.startReminders(rx));
      expect(rows(made), [
        [
          16,
          20,
          [480, 780],
          '1 tablet',
          null,
        ],
        [
          15,
          19,
          [1260],
          '1 tablet',
          null,
        ],
      ]);
      var doses = 0;
      for (var day = 15; day < 30; day++) {
        for (final r in made) {
          doses += r.dosesOn(DateTime(2026, 6, day)).length;
        }
      }
      expect(doses, 15);
    });

    test('are for whom they were chosen, and only once', () async {
      await me.savePatient(const Patient(id: '', name: 'Asha', relation: 'Mother'));
      final asha = w.user('cust').patients.last;
      await write(const {'para': Directions(morning: 1), 'amox': Directions(night: 1)});
      final some = await me.startReminders(rx, patientId: asha.id, productIds: ['para']);
      expect(mine(some).single.patientId, asha.id);
      expect(await me.startReminders(rx, patientId: asha.id, productIds: ['para']), some);
      w.time = w.time.add(const Duration(hours: 1));
      final rest = await me.startReminders(rx, patientId: asha.id);
      expect(mine(rest).single.productId, 'amox');
      w.time = w.time.add(const Duration(hours: 1));
      final fault = await w.refuses('nothing-new', () => me.startReminders(rx, patientId: asha.id));
      expect(fault.message, 'All of these have a reminder already.');
    });

    test('are not made twice for one medicine by two makers', () async {
      w.db.put(Col.products, w.product('para').copyWith(strength: '650 mg'));
      w.db.put(Col.products, w.product('para').copyWith(id: 'twin', maker: 'Another'));
      await write(const {'para': Directions(morning: 1)});
      final made = await me.startReminders(rx, productIds: ['para', 'twin']);
      expect(made, hasLength(1));
      expect(await me.startReminders(rx, productIds: ['para', 'twin']), made);
      w.time = w.time.add(const Duration(hours: 1));
      await w.refuses('nothing-new', () => me.startReminders(rx, productIds: ['twin']));
    });

    test('start again once the course before is over', () async {
      await write(const {'para': Directions(morning: 1, days: 5)});
      await me.startReminders(rx);
      final last = w.db.all(Col.reminders).single.endsOn!;
      w.time = last.add(const Duration(hours: 22));
      await w.refuses('nothing-new', () => me.startReminders(rx));
      w.time = w.time.add(const Duration(hours: 10));
      expect(await me.startReminders(rx), hasLength(1));
      expect(w.db.all(Col.reminders), hasLength(2));
    });

    test('can be taken back, also twice', () async {
      await write(const {'para': Directions(morning: 1)});
      final other = await me.saveReminder(reminder());
      final ids = await me.startReminders(rx);
      await w.as('other').removeReminders(ids);
      expect(mine(ids), hasLength(1), reason: 'they are not theirs');
      await me.removeReminders(ids);
      await me.removeReminders(ids);
      expect(mine().single.id, other.id);
    });

    test('are refused when somebody has to set them', () async {
      await write(const {'amox': Directions(note: 'As shown at the clinic')});
      final fault = await w.refuses(
        'no-directions',
        () => me.startReminders(rx, productIds: ['amox']),
      );
      expect(fault.message, contains('Set that reminder yourself.'));
      final none = await w.refuses('no-directions', () => me.startReminders(rx));
      expect(none.message, contains('no times on this prescription'));
      await w.refuses('no-directions', () => me.startReminders(rx, productIds: ['para']));
      await w.refuses('not-found', () => w.as('other').startReminders(rx));
      await write(const {'amox': Directions(morning: 1)});
      await w.refuses('bad-input', () => me.startReminders(rx, patientId: 'made-up'));
      for (final times in const [
        [480, 780],
        [480, 780, 1440],
        [480, 480, 1260],
      ]) {
        await w.refuses('bad-input', () => me.startReminders(rx, times: times));
      }
      for (var i = 0; i < 50; i++) {
        await me.saveReminder(reminder());
      }
      await w.refuses('too-many', () => me.startReminders(rx));
    });
  });

  group('a refill plan', () {
    RefillPlan kept(String id) => w.db.get(Col.refills, id);

    test('is saved tidily, with repeats joined', () async {
      final p = await me.saveRefill(
        plan(title: ' Sugar ', next: DateTime(2026, 7, 1, 18, 30)).copyWith(
          items: const [
            CartItem(productId: 'para', qty: 2),
            CartItem(productId: 'amox', qty: 1),
            CartItem(productId: 'para', qty: 3),
          ],
        ),
      );
      expect(
        (p.userId, p.title, p.nextOn, p.createdAt),
        ('cust', 'Sugar', DateTime(2026, 7), w.time),
      );
      expect([for (final i in p.items) (i.productId, i.qty)], [('para', 5), ('amox', 1)]);
      expect(kept(p.id).toJson(), p.toJson());
      expect((await me.saveRefill(plan(title: ' '))).title, 'Regular medicines');
      final edited = await me.saveRefill(p.copyWith(everyDays: 45, createdAt: DateTime(2020)));
      expect((edited.id, edited.everyDays, edited.createdAt), (p.id, 45, p.createdAt));
    });

    test('is refused when it could never be filled', () async {
      Future<void> save(RefillPlan p) => me.saveRefill(p);
      await w.refuses('bad-input', () => save(plan(items: {})));
      await w.refuses('bad-input', () => save(plan(items: {'para': 0})));
      await w.refuses('bad-input', () => save(plan(items: {'para': -2})));
      await w.refuses('bad-input', () => save(plan(next: DateTime(2027, 6, 17))));
      await w.refuses('bad-input', () => save(plan(next: DateTime(2025, 6, 13))));
      await w.refuses('not-found', () => save(plan(items: {'made-up': 1})));
      await w.refuses('too-many', () => save(plan(items: {'para': 11})));
      await save(plan(next: DateTime(2027, 6, 16), items: {'para': 10}));
      await save(plan(next: DateTime(2025, 6, 14)));
    });

    test('counts two brands of a medicine as one, like the checkout does', () async {
      w.db.put(Col.products, w.product('para').copyWith(id: 'dolo', name: 'Dolo', maxPerOrder: 6));
      final p = await me.saveRefill(plan(items: {'para': 4, 'dolo': 2, 'amox': 10}));
      final fault = await w.refuses(
        'too-many',
        () => me.saveRefill(plan(id: p.id, items: {'para': 4, 'dolo': 3})),
      );
      expect(
        fault.message,
        'Dolo and para are the same medicine. You can order up to 6 of them together.',
      );
      final home = w.db.get(Col.addresses, 'home');
      await w.as('cust').placeOrder(w.draft({'para': 4, 'dolo': 2}, address: home.id));
    });

    test('can still be paused after one of its products is gone', () async {
      final p = await me.saveRefill(plan(items: {'para': 2, 'amox': 1}));
      await w.as('shop1').setProductActive('para', false);
      expect((await me.saveRefill(p.copyWith(active: false))).active, isFalse);
      // Less of it is fine too, but not more.
      await w.refuses('not-found', () => me.saveRefill(plan(id: p.id, items: {'para': 3})));
      await me.saveRefill(plan(id: p.id, items: {'para': 1}));
      await w.refuses('not-found', () => me.saveRefill(plan(items: {'para': 1})));
      await w.as('shop1').setProductActive('para', true);
      await w.refuses('too-many', () => me.saveRefill(plan(id: p.id, items: {'para': 11})));
    });

    test('belongs to one person, who can have twenty', () async {
      final p = await me.saveRefill(plan());
      final other = w.as('other');
      await w.refuses('not-found', () => other.saveRefill(p));
      await w.refuses('not-found', () => other.deleteRefill(p.id));
      await w.refuses('not-found', () => me.saveRefill(plan(id: 'made-up')));
      await w.refuses('not-found', () => me.deleteRefill('made-up'));
      for (var i = 1; i < 20; i++) {
        await me.saveRefill(plan());
      }
      await w.refuses('too-many', () => me.saveRefill(plan()));
      await me.deleteRefill(p.id);
      await me.saveRefill(plan());
    });

    test('speaks up on its day, once, and moves on', () async {
      final p = await me.saveRefill(plan(next: DateTime(2026, 6, 17)));
      void tickAt(DateTime at) {
        w.time = at;
        w.engine.tick();
      }

      tickAt(DateTime(2026, 6, 16, 23, 59));
      expect(notices(), isEmpty);
      tickAt(DateTime(2026, 6, 17));
      expect(notices(), isEmpty, reason: 'nobody wants to hear about it at midnight');
      tickAt(DateTime(2026, 6, 17, 8));
      final n = notices().single;
      expect(
        (n.userId, n.title, n.route),
        ('cust', 'Time to refill Sugar and pressure', Paths.customerCare),
      );
      expect(kept(p.id).nextOn, DateTime(2026, 7, 17));
      for (var hour = 9; hour < 24; hour++) {
        tickAt(DateTime(2026, 6, 17, hour));
      }
      expect(notices(), hasLength(1));
      tickAt(DateTime(2026, 7, 17, 11));
      expect(notices(), hasLength(2));
      expect(kept(p.id).nextOn, DateTime(2026, 8, 16));
    });

    test('that missed several dates speaks up once and catches up', () async {
      final p = await me.saveRefill(plan(next: DateTime(2026, 7), every: 7));
      w.time = DateTime(2026, 9, 1, 11);
      w.engine.tick();
      expect(notices(), hasLength(1));
      // Still on Wednesdays.
      expect(kept(p.id).nextOn, DateTime(2026, 9, 2));
      w.time = DateTime(2026, 9, 2, 11);
      w.engine.tick();
      expect(notices(), hasLength(2));
      expect(kept(p.id).nextOn, DateTime(2026, 9, 9));
    });

    test('that is paused stays quiet, and plans do not disturb each other', () async {
      final quiet = await me.saveRefill(plan(next: DateTime(2026, 6, 15)).copyWith(active: false));
      final later = await w.as('other').saveRefill(plan(next: DateTime(2026, 6, 20)));
      final now = await w.as('other').saveRefill(plan(next: DateTime(2026, 6, 15)));
      final changes = <Touched>[];
      w.engine.changes.listen(changes.add);
      w.engine.tick();
      expect(notices().single.userId, 'other');
      expect(kept(quiet.id).nextOn, DateTime(2026, 6, 15));
      expect(kept(later.id).nextOn, DateTime(2026, 6, 20));
      expect(kept(now.id).nextOn, DateTime(2026, 7, 15));
      expect(changes.single[Col.refills], {now.id});
      w.engine.tick();
      expect(changes, hasLength(1), reason: 'a tick with nothing to do changes nothing');
    });

    test('lands on a real day across months, leap days and clock changes', () async {
      for (final (from, every, next) in [
        (DateTime(2027), 30, DateTime(2027, 1, 31)),
        (DateTime(2027, 1, 31), 30, DateTime(2027, 3, 2)),
        (DateTime(2028, 1, 31), 30, DateTime(2028, 3)),
        (DateTime(2026, 12, 15), 30, DateTime(2027, 1, 14)),
        (DateTime(2026, 9), 90, DateTime(2026, 11, 30)),
      ]) {
        w.time = DateTime(from.year, from.month, from.day, 11);
        final p = await me.saveRefill(plan(next: from, every: every));
        w.engine.tick();
        expect(kept(p.id).nextOn, next, reason: '$from');
        await me.deleteRefill(p.id);
      }
      // Two years of hourly ticks: always midnight, always the same number of days apart.
      w.time = DateTime(2028, 3, 2);
      final p = await me.saveRefill(plan(next: DateTime(2028, 3, 2), every: 7));
      final dates = [kept(p.id).nextOn];
      await me.clearNotices();
      var said = 0;
      while (w.time.isBefore(DateTime(2030, 3, 2))) {
        w.engine.tick();
        if (kept(p.id).nextOn != dates.last) dates.add(kept(p.id).nextOn);
        said += notices().length;
        if (notices().isNotEmpty) await me.clearNotices();
        w.time = w.time.add(const Duration(hours: 1));
      }
      expect(dates, [for (var i = 0; i <= 105; i++) DateTime(2028, 3, 2 + 7 * i)]);
      expect(said, 105);
    });
  });

  if (zone != null) {
    test('the clocks really change in this run', () {
      expect(DateTime(2026).timeZoneOffset, isNot(DateTime(2026, 7).timeZoneOffset), reason: zone);
    });
    return;
  }
  test(
    'all of this holds where the clocks change',
    () async {
      final dir = Directory.systemTemp.createTempSync('pharmacy_care');
      addTearDown(() => dir.deleteSync(recursive: true));
      final program = '${dir.path}/care.dill';
      final dart = Platform.resolvedExecutable;
      final compile = ['compile', 'kernel', '-o', program, 'test/care_test.dart'];
      final built = await Process.run(dart, compile);
      expect(built.exitCode, 0, reason: '${built.stderr}');
      // At 2 in the morning, at midnight, and by half an hour.
      for (final tz in ['America/New_York', 'Africa/Cairo', 'Australia/Lord_Howe']) {
        final run = await Process.run(
          dart,
          [program],
          environment: {'TZ': tz, 'PHARMACY_TEST_ZONE': tz},
        );
        expect(run.stdout, contains('All tests passed'), reason: '$tz ${run.stderr}');
        expect(run.exitCode, 0, reason: tz);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
    // The TZ variable means nothing to Windows.
    testOn: '!windows',
  );
}
