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
    final old = typed.id.isEmpty ? null : db.find(Col.reminders, typed.id);
    if (typed.id.isNotEmpty && old?.userId != me.id) throw const AppFault.notFound();
    if (typed.medicine.trim().isEmpty) Engine._refuse('bad-input', 'Which medicine is it?');
    if (typed.times.isEmpty) Engine._refuse('bad-input', 'Pick at least one time.');
    if (typed.times.length > 8) Engine._refuse('bad-input', 'Pick up to 8 times a day.');
    if (typed.times.any((m) => m < 0 || m >= 1440)) {
      Engine._refuse('bad-input', 'One of the times is not valid.');
    }
    if (typed.weekdays.any((d) => d < 1 || d > 7)) {
      Engine._refuse('bad-input', 'One of the days is not valid.');
    }
    if (typed.endsOn case final end? when dayOf(end).isBefore(dayOf(typed.startsOn))) {
      Engine._refuse('bad-input', 'The last day is before the first day.');
    }
    if ((typed.stockLeft ?? 0) < 0) {
      Engine._refuse('bad-input', 'The number left cannot be negative.');
    }
    final saved = _put(
      Col.reminders,
      typed.copyWith(
        id: old?.id ?? _newId('rem'),
        userId: me.id,
        medicine: typed.medicine.trim(),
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
    final r = _myReminder(me, args);
    _remove(Col.reminders, r.id);
    for (final d in db.all(Col.doses).where((d) => d.reminderId == r.id).toList()) {
      _remove(Col.doses, d.id);
    }
    return null;
  }

  Object? _logDose(AppUser me, Json args) {
    final r = _myReminder(me, args);
    final dueAt = args.date('dueAt');
    final state = args.pickOrNull('state', DoseState.values);
    if (!r.times.contains(dueAt.hour * 60 + dueAt.minute)) {
      Engine._refuse('bad-input', 'That dose is not part of this reminder.');
    }
    final id = 'dose_${r.id}_${dueAt.millisecondsSinceEpoch}';
    final old = db.find(Col.doses, id);
    if (state == null) {
      _remove(Col.doses, id);
    } else {
      _put(
        Col.doses,
        DoseLog(id: id, userId: me.id, reminderId: r.id, dueAt: dueAt, state: state, at: now),
      );
    }
    // Taking a dose uses one unit from the strip at home; undoing puts it back.
    final was = old?.state == DoseState.taken, isTaken = state == DoseState.taken;
    if (r.stockLeft != null && was != isTaken) {
      final left = max(0, r.stockLeft! + (isTaken ? -1 : 1));
      final next = _put(Col.reminders, r.copyWith(stockLeft: () => left));
      if (isTaken && !r.needsRefill && next.needsRefill) {
        _notify(
          me.id,
          NoticeKind.reminder,
          '${r.medicine} is running out',
          body: '$left left at home. Order a refill now.',
          route: r.productId == null ? Paths.customerCare : Paths.product(r.productId!),
        );
      }
    }
    return null;
  }

  Object? _saveRefill(AppUser me, Json args) {
    final typed = RefillPlan.fromJson(args);
    final old = typed.id.isEmpty ? null : db.find(Col.refills, typed.id);
    if (typed.id.isNotEmpty && old?.userId != me.id) throw const AppFault.notFound();
    if (typed.items.isEmpty) Engine._refuse('bad-input', 'Add at least one item.');
    if (typed.items.any((i) => i.qty < 1)) {
      Engine._refuse('bad-input', 'Quantities must be at least 1.');
    }
    if (typed.everyDays < 7 || typed.everyDays > 180) {
      Engine._refuse('bad-input', 'Choose between 7 and 180 days.');
    }
    final saved = _put(
      Col.refills,
      typed.copyWith(
        id: old?.id ?? _newId('ref'),
        userId: me.id,
        title: typed.title.trim().isEmpty ? 'Monthly medicines' : typed.title.trim(),
        nextOn: dayOf(typed.nextOn),
        createdAt: old?.createdAt ?? now,
      ),
    );
    return saved.toJson();
  }

  Object? _deleteRefill(AppUser me, Json args) {
    final r = db.get(Col.refills, args.str('id'));
    if (r.userId != me.id) throw const AppFault.notFound();
    _remove(Col.refills, r.id);
    return null;
  }

  /// Tells customers when a refill is due and moves the plan to its next date.
  void _remindRefills() {
    final today = dayOf(now);
    for (final r in db.all(Col.refills).where((r) => r.active).toList()) {
      if (dayOf(r.nextOn).isAfter(today)) continue;
      var next = r.nextOn;
      while (!dayOf(next).isAfter(today)) {
        next = DateTime(next.year, next.month, next.day + r.everyDays);
      }
      _put(Col.refills, r.copyWith(nextOn: next));
      _notify(
        r.userId,
        NoticeKind.reminder,
        'Time to refill ${r.title}',
        body: 'Add everything to your basket in one tap.',
        route: Paths.customerCare,
      );
    }
  }
}
