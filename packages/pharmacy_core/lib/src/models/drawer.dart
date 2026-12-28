import '../json.dart';
import '../money.dart';

/// Somebody counted the cash in the drawer at the end of a day. There is one for each day.
final class DayClose implements Entity {
  const DayClose({
    required this.id,
    required this.day,
    required this.since,
    this.opening = Money.zero,
    this.sales = Money.zero,
    this.fromRiders = Money.zero,
    this.toRiders = Money.zero,
    this.back = Money.zero,
    required this.counted,
    this.note = '',
    this.byName = '',
    required this.at,
  });

  factory DayClose.fromJson(Json j) => DayClose(
    id: j.str('id'),
    day: j.date('day'),
    since: j.date('since'),
    opening: j.money('opening', or: Money.zero),
    sales: j.money('sales', or: Money.zero),
    fromRiders: j.money('fromRiders', or: Money.zero),
    toRiders: j.money('toRiders', or: Money.zero),
    back: j.money('back', or: Money.zero),
    counted: j.money('counted'),
    note: j.str('note', or: ''),
    byName: j.str('byName', or: ''),
    at: j.date('at'),
  );

  /// The id of the count for [day], which a second one on the same day replaces.
  static String idOf(DateTime day) => 'day_${day.toIso8601String().substring(0, 10)}';

  @override
  final String id;

  /// The day that it is for. A count before the shop opens is for the day before, see `drawerDay`.
  final DateTime day;

  /// The last count of an earlier day. The sums are of what came and went after it.
  final DateTime since;

  /// What was in it before the first sale.
  final Money opening;

  /// Cash that customers paid in the shop, also for sales that were undone later.
  final Money sales;

  /// What riders handed in, and what they were paid out of the drawer.
  final Money fromRiders, toRiders;

  /// Cash that went back to customers.
  final Money back;

  /// What was in it.
  final Money counted;
  final String note;
  final String byName;

  /// When it was counted.
  final DateTime at;

  /// What should be in it.
  Money get expected => opening + sales + fromRiders - toRiders - back;

  /// Negative when money is missing.
  Money get difference => counted - expected;

  /// "It fits", "₹20 short" or "₹20 too much".
  String get verdict => difference.isZero
      ? 'It fits'
      : difference.isNegative
      ? '${-difference} short'
      : '$difference too much';

  @override
  Json toJson() => {
    'id': id,
    'day': day.millisecondsSinceEpoch,
    'since': since.millisecondsSinceEpoch,
    'opening': opening.minor,
    'sales': sales.minor,
    'fromRiders': fromRiders.minor,
    'toRiders': toRiders.minor,
    'back': back.minor,
    'counted': counted.minor,
    if (note.isNotEmpty) 'note': note,
    if (byName.isNotEmpty) 'byName': byName,
    'at': at.millisecondsSinceEpoch,
  };

  DayClose copyWith({
    String? id,
    DateTime? day,
    DateTime? since,
    Money? opening,
    Money? sales,
    Money? fromRiders,
    Money? toRiders,
    Money? back,
    Money? counted,
    String? note,
    String? byName,
    DateTime? at,
  }) => DayClose(
    id: id ?? this.id,
    day: day ?? this.day,
    since: since ?? this.since,
    opening: opening ?? this.opening,
    sales: sales ?? this.sales,
    fromRiders: fromRiders ?? this.fromRiders,
    toRiders: toRiders ?? this.toRiders,
    back: back ?? this.back,
    counted: counted ?? this.counted,
    note: note ?? this.note,
    byName: byName ?? this.byName,
    at: at ?? this.at,
  );
}
