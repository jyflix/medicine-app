part of 'engine.dart';

extension CareWork on Engine {
  Map<String, _Command> get _careCommands => {
    'saveReminder': _Command(const {Role.customer}, _saveReminder),
    'deleteReminder': _Command(const {Role.customer}, _deleteReminder),
    'logDose': _Command(const {Role.customer}, _logDose),
    'saveRefill': _Command(const {Role.customer}, _saveRefill),
    'deleteRefill': _Command(const {Role.customer}, _deleteRefill),
  };

  Object? _saveReminder(AppUser me, Json args) {
    final typed = Reminder.fromJson(args);
    final mine = db.all(Col.reminders).where((r) => r.userId == me.id).toList();
    final old = mine.where((r) => r.id == typed.id).firstOrNull;
    if (old == null && typed.id.isNotEmpty) throw const AppFault.notFound();
    if (old == null && mine.length >= 50) {
      Engine._refuse('too-many', 'You can keep up to 50 reminders. Delete one you no longer need.');
    }
    if (typed.patientId.isNotEmpty && me.patients.every((p) => p.id != typed.patientId)) {
      Engine._refuse('bad-input', 'Choose who this reminder is for.');
    }
    if (typed.times.isEmpty) Engine._refuse('bad-input', 'Pick at least one time.');
    if (typed.times.length > 8) Engine._refuse('bad-input', 'Pick up to 8 times a day.');
    if (typed.times.any((m) => m < 0 || m >= 1440)) {
      Engine._refuse('bad-input', 'One of the times is not valid.');
    }
    if (typed.weekdays.any((d) => d < 1 || d > 7)) {
      Engine._refuse('bad-input', 'One of the days is not valid.');
    }
    if (_daysBetween(now, typed.startsOn) > 366) {
      Engine._refuse('bad-input', 'Choose a first day within the next year.');
    }
    final first = dayOf(typed.startsOn);
    if (typed.endsOn case final end? when dayOf(end).isBefore(first)) {
      Engine._refuse('bad-input', 'The last day is before the first day.');
    }
    // A short course on the wrong weekdays would never ring, and nobody would notice.
    final week = [for (var i = 0; i < 7; i++) DateTime(first.year, first.month, first.day + i)];
    if (!week.any(typed.copyWith(active: true).dueOnDay)) {
      Engine._refuse('bad-input', 'None of those days are between the first and last day.');
    }
    if (typed.stockLeft case final left? when left < 0 || left > 10000) {
      Engine._refuse('bad-input', 'Enter how many are left, from 0 to 10,000.');
    }
    if (typed.refillAt < 0 || typed.refillAt > 1000) {
      Engine._refuse('bad-input', 'Choose a refill level from 0 to 1,000.');
    }
    final saved = _put(
      Col.reminders,
      typed.copyWith(
        id: old?.id ?? _newId('rem'),
        userId: me.id,
        medicine: Engine._text(args, 'medicine', max: 80, need: 'Which medicine is it?'),
        dose: Engine._text(args, 'dose', or: '1 tablet', max: 40),
        note: Engine._text(args, 'note', or: '', max: 300, lines: true),
        productId: () => db.find(Col.products, typed.productId)?.id,
        times: ({...typed.times}.toList()..sort()),
        weekdays: ({...typed.weekdays}.toList()..sort()),
        createdAt: old?.createdAt ?? now,
      ),
    );
    return saved.toJson();
  }

  Reminder _myReminder(AppUser me, Json args) {
    final r = db.get(Col.reminders, args.str('id'));
    if (r.userId != me.id) throw const AppFault.notFound();
    return r;
  }

  Object? _deleteReminder(AppUser me, Json args) {
    _dropReminders({_myReminder(me, args).id});
    return null;
  }

  void _dropReminders(Set<String> ids) {
    if (ids.isEmpty) return;
    for (final id in ids) {
      _remove(Col.reminders, id);
    }
    for (final d in db.all(Col.doses).where((d) => ids.contains(d.reminderId)).toList()) {
      _remove(Col.doses, d.id);
    }
  }

  Object? _logDose(AppUser me, Json args) {
    final r = _myReminder(me, args);
    final dueAt = args.date('dueAt');
    final state = args.pickOrNull('state', DoseState.values);
    String idAt(DateTime due) => 'dose_${r.id}_${due.millisecondsSinceEpoch}';
    final id = idAt(dueAt);
    final old = db.find(Col.doses, id);
    // A dose that was logged can always be corrected.
    if (old == null) {
      // Which doses are due depends on the clock where the person is, and only their phone
      // knows that. So this refuses just what no clock in the world could show.
      const day = Duration(hours: 25); // The longest one, when the clocks go back.
      if (dueAt.second != 0 ||
          dueAt.millisecond != 0 ||
          r.startsOn.difference(dueAt) > day ||
          dueAt.difference(r.endsOn ?? dueAt) > day) {
        Engine._refuse('bad-input', 'That dose is not part of this reminder.');
      }
      if (dueAt.difference(now) > day) {
        Engine._refuse('too-early', 'You can mark this dose on the day it is due.');
      }
      if (now.difference(dueAt) >= markDosesFor) {
        Engine._refuse(
          'too-late',
          'You can only mark doses of the last ${markDosesFor.inDays} days.',
        );
      }
      // A reminder has up to 8 doses a day, and more of them when its times change.
      final near = Iterable.generate(1440, (m) => idAt(dueAt.add(Duration(minutes: m - 720))));
      if (near.where((id) => db.find(Col.doses, id) != null).length >= 24) {
        Engine._refuse(
          'too-many',
          'You can mark up to 24 doses of a medicine in one day. Undo a wrong one first.',
        );
      }
    }
    if (old?.state == state) return null;
    // Taking a dose uses up what is left at home; undoing it puts that back.
    final stock = r.stockLeft;
    final had = (stock ?? 0) + (old?.used ?? 0);
    final used = state == DoseState.taken && stock != null ? min(_unitsPerDose(r), had) : 0;
    if (state == null) {
      _remove(Col.doses, id);
    } else {
      _put(
        Col.doses,
        DoseLog(
          id: id,
          userId: me.id,
          reminderId: r.id,
          dueAt: dueAt,
          state: state,
          used: used,
          at: now,
        ),
      );
    }
    final left = had - used;
    if (stock != null && left != stock) {
      final next = _put(Col.reminders, r.copyWith(stockLeft: () => left));
      if (used > 0 && !r.needsRefill && next.needsRefill) _suggestRefill(next, left);
    }
    return null;
  }

  /// How many units a dose uses: 2 for "2 tablets", and also for "1½ tablets", so nobody runs
  /// out sooner than the count says. Medicines that are not counted out by the piece, such as
  /// syrups, count one unit a dose.
  static int _unitsPerDose(Reminder r) {
    const byThePiece = {DosageForm.tablet, DosageForm.capsule, DosageForm.sachet};
    if (!byThePiece.contains(r.form)) return 1;
    // "500 mg" is a strength, not a count, so the word after the number matters.
    final count = RegExp(
      r'^(\d{1,2})(\s*[¼½¾]|\s+\d/\d|[.,]\d+)?\s*(?:$|x\b|tab|cap|pill|sachet)',
      caseSensitive: false,
    ).firstMatch(r.dose.trim());
    if (count == null) return 1;
    return max(1, int.parse(count[1]!) + (count[2] == null ? 0 : 1));
  }

  void _suggestRefill(Reminder r, int left) {
    final title = '${r.medicine} is running out';
    // Undoing and taking the same dose again should not say it twice.
    final said = db
        .all(Col.notices)
        .any((n) => n.userId == r.userId && n.title == title && now.difference(n.at).inDays < 1);
    if (said) return;
    final onSale = db.find(Col.products, r.productId)?.active ?? false;
    _notify(
      r.userId,
      NoticeKind.reminder,
      title,
      body: left == 0
          ? 'None left at home. Order a refill now.'
          : '$left left at home. Order a refill now.',
      route: onSale ? Paths.product(r.productId!) : Paths.customerCare,
    );
  }

  Object? _saveRefill(AppUser me, Json args) {
    final typed = RefillPlan.fromJson(args);
    final mine = db.all(Col.refills).where((r) => r.userId == me.id).toList();
    final old = mine.where((r) => r.id == typed.id).firstOrNull;
    if (old == null && typed.id.isNotEmpty) throw const AppFault.notFound();
    if (old == null && mine.length >= 20) {
      Engine._refuse('too-many', 'You can keep up to 20 refill plans.');
    }
    if (typed.items.isEmpty) Engine._refuse('bad-input', 'Add at least one item.');
    if (typed.everyDays < 7 || typed.everyDays > 180) {
      Engine._refuse('bad-input', 'Choose between 7 and 180 days.');
    }
    if (_daysBetween(now, typed.nextOn).abs() > 366) {
      Engine._refuse('bad-input', 'Choose a date within the next year.');
    }
    final title = Engine._text(args, 'title', max: 60);
    final saved = _put(
      Col.refills,
      typed.copyWith(
        id: old?.id ?? _newId('ref'),
        userId: me.id,
        title: title.isEmpty ? 'Regular medicines' : title,
        items: _basket(typed.items, already: old?.items ?? const []),
        nextOn: dayOf(typed.nextOn),
        createdAt: old?.createdAt ?? now,
      ),
    );
    return saved.toJson();
  }

  /// A basket kept for later, with repeats merged and only things the shop sells. What is in
  /// [already] may stay, so a plan can still be paused after one of its products is gone.
  List<CartItem> _basket(List<CartItem> typed, {List<CartItem> already = const []}) {
    final counts = Orders._merged(typed);
    final items = [
      for (final MapEntry(key: id, value: qty) in counts.entries)
        if (db.find(Col.products, id) case final p?) (product: p, qty: qty),
    ];
    for (final MapEntry(key: id, value: qty) in counts.entries) {
      if (already.any((i) => i.productId == id && i.qty >= qty)) continue;
      final p = db.find(Col.products, id);
      if (p == null || !p.active) {
        throw AppFault.notFound('${p?.name ?? 'One of the items'} is no longer sold here.');
      }
      // The same limit as at the checkout, or this could be saved but never ordered.
      if (qty > p.roomBeside(items)) Engine._refuse('too-many', p.limitBeside(items));
    }
    return [for (final e in counts.entries) CartItem(productId: e.key, qty: e.value)];
  }

  Object? _deleteRefill(AppUser me, Json args) {
    final r = db.get(Col.refills, args.str('id'));
    if (r.userId != me.id) throw const AppFault.notFound();
    _remove(Col.refills, r.id);
    return null;
  }

  /// Tells customers when a refill is due and moves the plan to its next date. A plan that
  /// missed several dates, because nobody opened the app, still speaks up once.
  void _remindRefills() {
    // A plan falls due at midnight, but nobody wants to hear about it before breakfast.
    if (now.hour < 8) return;
    final today = dayOf(now);
    for (final r in db.all(Col.refills).where((r) => r.active).toList()) {
      final late = _daysBetween(r.nextOn, today);
      if (late < 0) continue;
      final every = max(1, r.everyDays);
      final ahead = (late ~/ every + 1) * every;
      _put(
        Col.refills,
        r.copyWith(nextOn: DateTime(r.nextOn.year, r.nextOn.month, r.nextOn.day + ahead)),
      );
      _notify(
        r.userId,
        NoticeKind.reminder,
        'Time to refill ${r.title}',
        body: 'Add everything to your basket in one tap.',
        route: Paths.customerCare,
      );
    }
  }

  /// Calendar days from [a] to [b]. Counting hours would lose a day when the clocks change.
  static int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}
