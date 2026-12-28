// What customers keep to take their medicines: reminders, the doses they answered, and plans to
// order again. Nobody else sees any of it.

import '../enums.dart';
import '../json.dart';
import 'orders.dart';

/// A medicine the customer wants to be reminded to take.
final class Reminder implements Entity {
  const Reminder({
    required this.id,
    required this.userId,
    this.patientId = '',
    required this.medicine,
    this.form = DosageForm.tablet,
    this.dose = '1 tablet',
    required this.times,
    this.weekdays = const [],
    this.meal = MealTiming.any,
    required this.startsOn,
    this.endsOn,
    this.stockLeft,
    this.refillAt = 5,
    this.productId,
    this.colorA = 0xFF087F5B,
    this.colorB = 0xFFFFD76A,
    this.note = '',
    this.active = true,
    required this.createdAt,
  });

  factory Reminder.fromJson(Json j) => Reminder(
    id: j.str('id'),
    userId: j.str('userId'),
    patientId: j.str('patientId', or: ''),
    medicine: j.str('medicine'),
    form: j.pick('form', DosageForm.values, or: DosageForm.tablet),
    dose: j.str('dose', or: '1 tablet'),
    times: j.ints('times'),
    weekdays: j.ints('weekdays'),
    meal: j.pick('meal', MealTiming.values, or: MealTiming.any),
    startsOn: j.date('startsOn'),
    endsOn: j.dateOrNull('endsOn'),
    stockLeft: j.integerOrNull('stockLeft'),
    refillAt: j.integer('refillAt', or: 5),
    productId: j.strOrNull('productId'),
    colorA: j.integer('colorA', or: 0xFF087F5B),
    colorB: j.integer('colorB', or: 0xFFFFD76A),
    note: j.str('note', or: ''),
    active: j.flag('active', or: true),
    createdAt: j.date('createdAt'),
  );

  @override
  final String id;
  final String userId;

  /// Empty for the account holder.
  final String patientId;
  final String medicine;
  final DosageForm form;

  /// "1 tablet", "10 ml".
  final String dose;

  /// Minutes after midnight, sorted.
  final List<int> times;

  /// 1 = Monday to 7 = Sunday. Empty means every day.
  final List<int> weekdays;
  final MealTiming meal;
  final DateTime startsOn;

  /// The last day, itself included. Null when it goes on for good.
  final DateTime? endsOn;

  /// Units left at home. Null when not tracked.
  final int? stockLeft;

  /// Suggest a refill at or below this many units.
  final int refillAt;

  /// The product to buy again. Null when the shop does not have it.
  final String? productId;

  /// Pack colours, ARGB.
  final int colorA;
  final int colorB;
  final String note;

  /// False while it is paused.
  final bool active;
  final DateTime createdAt;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'patientId': patientId,
    'medicine': medicine,
    'form': form.name,
    'dose': dose,
    'times': times,
    'weekdays': weekdays,
    'meal': meal.name,
    'startsOn': startsOn.millisecondsSinceEpoch,
    if (endsOn != null) 'endsOn': endsOn!.millisecondsSinceEpoch,
    if (stockLeft != null) 'stockLeft': stockLeft,
    'refillAt': refillAt,
    if (productId != null) 'productId': productId,
    'colorA': colorA,
    'colorB': colorB,
    'note': note,
    'active': active,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(endsOn: () => null)`.
  Reminder copyWith({
    String? id,
    String? userId,
    String? patientId,
    String? medicine,
    DosageForm? form,
    String? dose,
    List<int>? times,
    List<int>? weekdays,
    MealTiming? meal,
    DateTime? startsOn,
    DateTime? Function()? endsOn,
    int? Function()? stockLeft,
    int? refillAt,
    String? Function()? productId,
    int? colorA,
    int? colorB,
    String? note,
    bool? active,
    DateTime? createdAt,
  }) => Reminder(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    patientId: patientId ?? this.patientId,
    medicine: medicine ?? this.medicine,
    form: form ?? this.form,
    dose: dose ?? this.dose,
    times: times ?? this.times,
    weekdays: weekdays ?? this.weekdays,
    meal: meal ?? this.meal,
    startsOn: startsOn ?? this.startsOn,
    endsOn: endsOn == null ? this.endsOn : endsOn(),
    stockLeft: stockLeft == null ? this.stockLeft : stockLeft(),
    refillAt: refillAt ?? this.refillAt,
    productId: productId == null ? this.productId : productId(),
    colorA: colorA ?? this.colorA,
    colorB: colorB ?? this.colorB,
    note: note ?? this.note,
    active: active ?? this.active,
    createdAt: createdAt ?? this.createdAt,
  );
}

/// What happened to one dose.
final class DoseLog implements Entity {
  const DoseLog({
    required this.id,
    required this.userId,
    required this.reminderId,
    required this.dueAt,
    required this.state,
    this.used = 0,
    required this.at,
  });

  factory DoseLog.fromJson(Json j) => DoseLog(
    id: j.str('id'),
    userId: j.str('userId'),
    reminderId: j.str('reminderId'),
    dueAt: j.date('dueAt'),
    state: j.pick('state', DoseState.values),
    used: j.integer('used', or: 0),
    at: j.date('at'),
  );

  @override
  final String id;
  final String userId;
  final String reminderId;

  /// The moment it was due.
  final DateTime dueAt;
  final DoseState state;

  /// How much it took off [Reminder.stockLeft], so that undoing it puts the same back.
  final int used;

  /// When it was answered.
  final DateTime at;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'reminderId': reminderId,
    'dueAt': dueAt.millisecondsSinceEpoch,
    'state': state.name,
    if (used != 0) 'used': used,
    'at': at.millisecondsSinceEpoch,
  };

  DoseLog copyWith({
    String? id,
    String? userId,
    String? reminderId,
    DateTime? dueAt,
    DoseState? state,
    int? used,
    DateTime? at,
  }) => DoseLog(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    reminderId: reminderId ?? this.reminderId,
    dueAt: dueAt ?? this.dueAt,
    state: state ?? this.state,
    used: used ?? this.used,
    at: at ?? this.at,
  );
}

/// A basket the customer wants again every few weeks.
final class RefillPlan implements Entity {
  const RefillPlan({
    required this.id,
    required this.userId,
    required this.title,
    required this.items,
    this.everyDays = 30,
    required this.nextOn,
    this.active = true,
    required this.createdAt,
  });

  factory RefillPlan.fromJson(Json j) => RefillPlan(
    id: j.str('id'),
    userId: j.str('userId'),
    title: j.str('title'),
    items: j.list('items', CartItem.fromJson),
    everyDays: j.integer('everyDays', or: 30),
    nextOn: j.date('nextOn'),
    active: j.flag('active', or: true),
    createdAt: j.date('createdAt'),
  );

  @override
  final String id;
  final String userId;
  final String title;
  final List<CartItem> items;

  /// From 7 to 180.
  final int everyDays;

  /// The day of the next notice. Nothing is ordered by itself: the customer puts [items] in the
  /// basket and orders. After that day it moves on by [everyDays].
  final DateTime nextOn;

  /// False while it is paused.
  final bool active;
  final DateTime createdAt;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'title': title,
    'items': [for (final e in items) e.toJson()],
    'everyDays': everyDays,
    'nextOn': nextOn.millisecondsSinceEpoch,
    'active': active,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  RefillPlan copyWith({
    String? id,
    String? userId,
    String? title,
    List<CartItem>? items,
    int? everyDays,
    DateTime? nextOn,
    bool? active,
    DateTime? createdAt,
  }) => RefillPlan(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    title: title ?? this.title,
    items: items ?? this.items,
    everyDays: everyDays ?? this.everyDays,
    nextOn: nextOn ?? this.nextOn,
    active: active ?? this.active,
    createdAt: createdAt ?? this.createdAt,
  );
}
