part of 'engine.dart';

/// The cash in the shop at the end of the day.
extension DrawerWork on Engine {
  Map<String, _Command> get _drawerCommands => {'closeDay': _Command(_staff, _closeDay)};

  Object? _closeDay(AppUser me, Json args) {
    Money typed(String key, String need) {
      final sum = args.money(key);
      if (sum.isNegative || sum > ShopWork._mostMoney) Engine._refuse('bad-input', need);
      return sum;
    }

    final counted = typed('counted', 'Enter how much is in the drawer. Zero is fine.');
    final opening = args['opening'] == null
        ? null
        : typed('opening', 'Enter how much was in it before the first sale. Zero is fine.');
    final note = Engine._text(args, 'note', or: '', max: 200);
    final due = drawerSince(
      db.all(Col.dayCloses),
      shop: db.shop,
      orders: db.all(Col.orders),
      ledger: db.all(Col.ledger),
      now: now,
      opening: opening,
    );
    // Somebody may have sold something while the drawer was being counted.
    if (args.moneyOrNull('expected') case final seen? when seen != due.expected) {
      Engine._refuse(
        'changed',
        'Money came or went while you counted. It should be ${due.expected} now. Count again.',
      );
    }
    final close = due.copyWith(counted: counted, note: note, byName: me.name);
    // The same count once more, from a phone that did not hear the answer.
    if (db.find(Col.dayCloses, close.id) case final first?
        when '${first.copyWith(at: close.at).toJson()}' == '${close.toJson()}') {
      return first.toJson();
    }
    _put(Col.dayCloses, close);
    _log(
      me,
      'Counted the drawer',
      ['$counted. ${close.verdict}', if (note.isNotEmpty) note].join('. '),
      close.id,
    );
    return close.toJson();
  }
}
