import 'dart:convert';

import 'money.dart';

/// A JSON object. Money in it is a whole number of minor units, and a moment is the number of
/// milliseconds since 1970 in UTC.
typedef Json = Map<String, Object?>;

/// Anything kept in a `Db` table.
abstract interface class Entity {
  String get id;
  Json toJson();
}

/// Typed reads that fail with a clear [FormatException] on bad input, so data from the network is
/// checked at the edge.
///
/// A field that is missing or null uses `or`, and is an error without one. The methods that end in
/// `OrNull` give null for it. A list or a map that is missing is empty.
extension JsonReads on Json {
  T _read<T extends Object>(String key, T? or) {
    final v = this[key];
    if (v is T) return v;
    if (v == null && or != null) return or;
    throw FormatException(v == null ? 'Missing "$key"' : 'Bad value for "$key"');
  }

  T? _readOrNull<T extends Object>(String key) {
    final v = this[key];
    if (v == null || v is T) return v as T?;
    throw FormatException('Bad value for "$key"');
  }

  String str(String key, {String? or}) => _whole(_read<String>(key, or));
  String? strOrNull(String key) => switch (_readOrNull<String>(key)) {
    null => null,
    final text => _whole(text),
  };

  /// Half an emoji, cut off by a length limit or sent by a broken client, would crash the
  /// screen that shows it. The half becomes a replacement mark; whole text is left as it is.
  static String _whole(String text) =>
      text.codeUnits.any((u) => u & 0xF800 == 0xD800) ? utf8.decode(utf8.encode(text)) : text;

  int integer(String key, {int? or}) => _read<int>(key, or);
  int? integerOrNull(String key) => _readOrNull<int>(key);
  bool flag(String key, {bool? or}) => _read<bool>(key, or);

  /// Also takes a whole number. One too large to hold is an error.
  double number(String key, {num? or}) {
    final v = _read<num>(key, or).toDouble();
    if (!v.isFinite) throw FormatException('Bad value for "$key"');
    return v;
  }

  /// The moment, in this device's time zone.
  DateTime date(String key) => _date(key, integer(key));
  DateTime? dateOrNull(String key) => switch (integerOrNull(key)) {
    null => null,
    final ms => _date(key, ms),
  };

  /// Dart throws a different error for dates it cannot hold, so those stop here too.
  DateTime _date(String key, int ms) {
    const endOfYear9999 = 253402300799999;
    if (ms < -endOfYear9999 || ms > endOfYear9999) throw FormatException('Bad value for "$key"');
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Money money(String key, {Money? or}) => Money(integer(key, or: or?.minor));
  Money? moneyOrNull(String key) => switch (integerOrNull(key)) {
    null => null,
    final minor => Money(minor),
  };

  /// One of [values] by its name. An unknown name is an error, also when there is an [or].
  E pick<E extends Enum>(String key, List<E> values, {E? or}) =>
      pickOrNull(key, values) ?? or ?? (throw FormatException('Missing "$key"'));

  E? pickOrNull<E extends Enum>(String key, List<E> values) {
    final name = strOrNull(key);
    if (name == null) return null;
    for (final v in values) {
      if (v.name == name) return v;
    }
    // Not what was sent: that can be anything, of any length, and goes back in the refusal.
    throw FormatException('Unknown "$key"');
  }

  T obj<T>(String key, T Function(Json) read) => read(asJson(this[key], key));
  T? objOrNull<T>(String key, T Function(Json) read) =>
      this[key] == null ? null : read(asJson(this[key], key));

  List<T> list<T>(String key, T Function(Json) read) => [
    for (final e in _read<List<Object?>>(key, const [])) read(asJson(e, key)),
  ];

  List<String> strings(String key) => [for (final s in _all<String>(key)) _whole(s)];
  List<int> ints(String key) => _all<int>(key);
  List<DateTime> dates(String key) => [for (final ms in ints(key)) _date(key, ms)];
  List<T> _all<T>(String key) => [
    for (final e in _read<List<Object?>>(key, const []))
      if (e is T) e else throw FormatException('Bad value in "$key"'),
  ];

  Map<String, int> intMap(String key) => {
    for (final e in _read<Map<String, Object?>>(key, const {}).entries)
      e.key: switch (e.value) {
        final int v => v,
        _ => throw FormatException('Bad value in "$key"'),
      },
  };
}

/// [value] as a JSON object. Fails with a [FormatException] that names [what] when it is something
/// else.
Json asJson(Object? value, [String what = 'value']) => value is Json
    ? value
    : value is Map
    ? value.cast<String, Object?>()
    : throw FormatException('Expected an object for "$what"');
