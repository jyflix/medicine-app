// Medicines at home: reminders, the doses people tick off, and plans to buy the same again.

part of 'engine.dart';

/// Commands with which customers look after their own medicines and those of their family.
/// [Engine.tick] says when a refill is due.
extension CareWork on Engine {
  Map<String, _Command> get _careCommands => {
    'saveReminder': _Command(const {Role.customer}, _saveReminder),
    'deleteReminder': _Command(const {Role.customer}, _deleteReminder),
    'startReminders': _Command(const {Role.customer}, _startReminders),
    'removeReminders': _Command(const {Role.customer}, _removeReminders),
    'logDose': _Command(const {Role.customer}, _logDose),
    'saveRefill': _Command(const {Role.customer}, _saveRefill),
    'deleteRefill': _Command(const {Role.customer}, _deleteRefill),
  };

  Object? _saveReminder(AppUser me, Json args) {
    final typed = Reminder.fromJson(args);
    final mine = db.all(Col.reminders).where((r) => r.userId == me.id).toList();
    final old = mine.where((r) => r.id == typed.id).firstOrNull;
    if (old == null && typed.id.isNotEmpty) throw const AppFault.notFound();
    if (old == null) _requireRoom(mine.length + 1);
    _requireMine(me, typed.patientId);
    if (typed.times.isEmpty) Engine._refuse('bad-input', 'Pick at least one time.');
    if (typed.times.length > 8) Engine._refuse('bad-input', 'Pick up to 8 times a day.');
    _requireTimes(typed.times);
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

  static void _requireRoom(int reminders) {
    if (reminders > 50) {
      Engine._refuse('too-many', 'You can keep up to 50 reminders. Delete one you no longer need.');
    }
  }

  /// Refuses a [patientId] that is not in the family of [me]. An empty one stands for [me].
  static void _requireMine(AppUser me, String patientId) {
    if (patientId.isNotEmpty && me.patients.every((p) => p.id != patientId)) {
      Engine._refuse('bad-input', 'Choose who this reminder is for.');
    }
  }

  static void _requireTimes(List<int> times) {
    if (times.any((m) => m < 0 || m >= 1440)) {
      Engine._refuse('bad-input', 'One of the times is not valid.');
    }
  }

  /// Turns what the doctor wrote into reminders, all at once. The answer holds their ids, so that
  /// `removeReminders` can take them back.
  Object? _startReminders(AppUser me, Json args) {
    final rx = db.get(Col.prescriptions, args.str('prescriptionId'));
    if (rx.userId != me.id) throw const AppFault.notFound();
    final patientId = args.str('patientId', or: '');
    _requireMine(me, patientId);
    final times = args.containsKey('times') ? args.ints('times') : usualTimes;
    _requireTimes(times);
    if (times.length != 3 || {...times}.length != 3) {
      Engine._refuse('bad-input', 'Pick three different times, for the morning, noon and night.');
    }
    final asked = args.containsKey('productIds') ? {...args.strings('productIds')} : null;
    if (asked != null && asked.length > maxProducts) {
      Engine._refuse('too-many', 'You can start up to $maxProducts reminders at once.');
    }

    final mine = db.all(Col.reminders).where((r) => r.userId == me.id).toList();
    final ids = <String>{};
    final fresh = <Reminder>[];
    var hasTimes = false;
    for (final id in asked ?? {...rx.directions.keys}) {
      final p = db.get(Col.products, id), how = rx.directionsFor(id, _product);
      if (how == null || !how.hasTimes) {
        if (asked == null) continue;
        Engine._refuse(
          'no-directions',
          'The pharmacist wrote down no times for ${p.name}. Set that reminder yourself.',
        );
      }
      hasTimes = true;
      // Two reminders for one medicine would have somebody take it twice, whoever makes it.
      bool isFor(Reminder r) => switch (db.find(Col.products, r.productId)) {
        null => false,
        final other => other.id == p.id || p.strength.isNotEmpty && other.isSameMedicine(p),
      };
      if (fresh.any(isFor)) continue;
      final known = mine.where(
        (r) => r.active && !r.isOverOn(now) && r.patientId == patientId && isFor(r),
      );
      if (known.isEmpty) {
        fresh.addAll(_remindersFor(p, how, times, rx, patientId));
      } else {
        // When the same is asked again within minutes, the first answer got lost on its way.
        const again = Duration(minutes: 10);
        ids.addAll([
          for (final r in known)
            if (now.difference(r.createdAt) < again) r.id,
        ]);
      }
    }
    if (!hasTimes) {
      Engine._refuse(
        'no-directions',
        'The pharmacist wrote down no times on this prescription. Set the reminders yourself.',
      );
    }
    if (fresh.isEmpty && ids.isEmpty) {
      Engine._refuse('nothing-new', 'All of these have a reminder already.');
    }
    if (fresh.isNotEmpty) _requireRoom(mine.length + fresh.length);
    for (final r in fresh) {
      ids.add(_put(Col.reminders, r.copyWith(id: _newId('rem'), userId: me.id)).id);
    }
    return {'ids': ids.toList()};
  }

  /// One reminder for a medicine, or more when the times differ in how much is taken. A course of
  /// some days begins with the next time of the day, and each time of the day gets all its days:
  /// otherwise somebody who starts in the afternoon would stop a tablet too early.
  Iterable<Reminder> _remindersFor(
    Product p,
    Directions how,
    List<int> times,
    Prescription rx,
    String patientId,
  ) {
    final today = dayOf(now), minute = now.hour * 60 + now.minute;
    final rows = <(double amount, int wait), List<int>>{};
    for (final (i, amount) in how.amounts.indexed) {
      if (amount == 0) continue;
      final wait = how.days != null && times[i] <= minute ? 1 : 0;
      (rows[(amount, wait)] ??= []).add(times[i]);
    }
    final perDay = how.amounts.reduce((a, b) => a + b);
    final units = _unitsBought(p, rx);
    return rows.entries.map((row) {
      final (amount, wait) = row.key;
      final first = DateTime(today.year, today.month, today.day + wait), days = how.days;
      return Reminder(
        id: '',
        userId: '',
        patientId: patientId,
        medicine: p.name,
        form: p.form,
        dose: _dose(amount, p.form),
        times: [...row.value]..sort(),
        meal: how.meal,
        startsOn: first,
        endsOn: days == null ? null : DateTime(first.year, first.month, first.day + days - 1),
        // A course ends, so nobody has to buy more of it when the strip runs low.
        stockLeft: units == null || days != null
            ? null
            : (units * amount * row.value.length / perDay).floor(),
        productId: p.id,
        colorA: p.colorA,
        colorB: p.colorB,
        note: how.note,
        createdAt: now,
      );
    });
  }

  static String _dose(double amount, DosageForm form) {
    final unit = switch (form) {
      DosageForm.tablet || DosageForm.capsule || DosageForm.sachet => form.label.toLowerCase(),
      DosageForm.inhaler => 'puff',
      DosageForm.drops => 'drop',
      _ => 'dose',
    };
    return amount == 2 ? '2 ${unit}s' : '${amount == 0.5 ? '½' : 1} $unit';
  }

  /// How many tablets of [p] came with the latest order on [rx]. Null when there is no such order,
  /// or when the pack is not counted in pieces.
  int? _unitsBought(Product p, Prescription rx) {
    final latest = db
        .all(Col.orders)
        .where((o) => o.prescriptionId == rx.id && o.status != OrderStatus.cancelled)
        .where((o) => o.lineOf(p.id) != null)
        .fold<Order?>(null, (a, b) => a == null || b.createdAt.isAfter(a.createdAt) ? b : a);
    final inPack = unitsInPack(p);
    if (latest == null || inPack == null) return null;
    return min(latest.lineOf(p.id)!.qty * inPack, 10000);
  }

  /// Takes back what [_startReminders] made. Those that are gone already need nothing more.
  Object? _removeReminders(AppUser me, Json args) {
    final ids = {...args.strings('ids')};
    if (ids.length > 50) {
      Engine._refuse('too-many', 'You can remove up to 50 reminders at once.');
    }
    _dropReminders({
      for (final id in ids)
        if (db.find(Col.reminders, id)?.userId == me.id) id,
    });
    return null;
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
      // knows that. So this refuses only what no clock in the world could show.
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
    final used = state == DoseState.taken && stock != null ? min(r.unitsPerDose, had) : 0;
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

  /// Tells the owner of [r] that only [left] are left at home, once a day at most.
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
      Orders._requireRoom((product: p, qty: qty), items);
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
