import '../enums.dart';
import '../geo.dart';
import '../json.dart';
import '../money.dart';

/// Everything an admin can tune. There is exactly one, with id `shop`.
final class ShopSettings implements Entity {
  const ShopSettings({
    required this.id,
    required this.name,
    this.tagline = '',
    required this.phone,
    this.whatsapp = '',
    this.email = '',
    required this.addressLine,
    required this.at,
    this.licenceNo = '',
    this.gstin = '',
    this.currency = '₹',
    this.open = true,
    this.opensAt = 480,
    this.closesAt = 1320,
    this.closedWeekdays = const [],
    this.closedDates = const [],
    this.openDates = const [],
    this.minOrder = Money.zero,
    required this.deliveryFee,
    required this.freeDeliveryAbove,
    this.expressFee = Money.zero,
    this.handlingFee = Money.zero,
    this.radiusKm = 8,
    required this.riderBase,
    required this.riderPerKm,
    this.pointsPer100 = 2,
    this.pointValue = const Money(100),
    this.referralReward = Money.zero,
    this.upiId = '',
    this.privacyUrl = '',
    bool? wholeBills,
    required this.updatedAt,
  }) : wholeBills = wholeBills ?? currency == '₹';

  factory ShopSettings.fromJson(Json j) => ShopSettings(
    id: j.str('id'),
    name: j.str('name'),
    tagline: j.str('tagline', or: ''),
    phone: j.str('phone'),
    whatsapp: j.str('whatsapp', or: ''),
    email: j.str('email', or: ''),
    addressLine: j.str('addressLine'),
    at: j.obj('at', GeoPoint.fromJson),
    licenceNo: j.str('licenceNo', or: ''),
    gstin: j.str('gstin', or: ''),
    currency: j.str('currency', or: '₹'),
    open: j.flag('open', or: true),
    opensAt: j.integer('opensAt', or: 480),
    closesAt: j.integer('closesAt', or: 1320),
    closedWeekdays: j.ints('closedWeekdays'),
    closedDates: j.dates('closedDates'),
    openDates: j.dates('openDates'),
    minOrder: j.money('minOrder', or: Money.zero),
    deliveryFee: j.money('deliveryFee'),
    freeDeliveryAbove: j.money('freeDeliveryAbove'),
    expressFee: j.money('expressFee', or: Money.zero),
    handlingFee: j.money('handlingFee', or: Money.zero),
    radiusKm: j.number('radiusKm', or: 8),
    riderBase: j.money('riderBase'),
    riderPerKm: j.money('riderPerKm'),
    pointsPer100: j.integer('pointsPer100', or: 2),
    pointValue: j.money('pointValue', or: const Money(100)),
    referralReward: j.money('referralReward', or: Money.zero),
    upiId: j.str('upiId', or: ''),
    privacyUrl: j.str('privacyUrl', or: ''),
    wholeBills: j['wholeBills'] == null ? null : j.flag('wholeBills'),
    updatedAt: j.date('updatedAt'),
  );

  @override
  final String id;
  final String name;
  final String tagline;
  final String phone;
  final String whatsapp;
  final String email;
  final String addressLine;
  final GeoPoint at;

  /// Drug licence number, printed on invoices.
  final String licenceNo;
  final String gstin;
  final String currency;

  /// Flipped by the shopkeeper. Express delivery needs an open shop.
  final bool open;

  /// Minutes after midnight.
  final int opensAt;
  final int closesAt;

  /// Days off that come back every week. Monday is 1, as in [DateTime.weekday].
  final List<int> closedWeekdays;

  /// Holidays, each written as the first moment of the day.
  final List<DateTime> closedDates;

  /// Days off on which somebody has pulled the shutter up all the same.
  final List<DateTime> openDates;
  final Money minOrder;
  final Money deliveryFee;
  final Money freeDeliveryAbove;
  final Money expressFee;
  final Money handlingFee;
  final double radiusKm;
  final Money riderBase;
  final Money riderPerKm;

  /// Points earned for every 100 major units spent.
  final int pointsPer100;

  /// What one point is worth when redeemed.
  final Money pointValue;
  final Money referralReward;

  /// UPI address customers pay to, such as `shop@bank`.
  final String upiId;

  /// Where the pharmacy says what it does with what it knows about people. Both app stores want
  /// to see it. Empty until there is one.
  final String privacyUrl;

  /// Whether bills are rounded to whole units, so that they can be paid in coins. Usual for
  /// rupees, unless the shop decides otherwise.
  final bool wholeBills;
  final DateTime updatedAt;

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'tagline': tagline,
    'phone': phone,
    'whatsapp': whatsapp,
    'email': email,
    'addressLine': addressLine,
    'at': at.toJson(),
    'licenceNo': licenceNo,
    'gstin': gstin,
    'currency': currency,
    'open': open,
    'opensAt': opensAt,
    'closesAt': closesAt,
    // These two are always written, or nobody could take the last day off the list: a form that
    // says nothing about them comes from an app that has never heard of them.
    'closedWeekdays': closedWeekdays,
    'closedDates': [for (final d in closedDates) d.millisecondsSinceEpoch],
    if (openDates.isNotEmpty) 'openDates': [for (final d in openDates) d.millisecondsSinceEpoch],
    'minOrder': minOrder.minor,
    'deliveryFee': deliveryFee.minor,
    'freeDeliveryAbove': freeDeliveryAbove.minor,
    'expressFee': expressFee.minor,
    'handlingFee': handlingFee.minor,
    'radiusKm': radiusKm,
    'riderBase': riderBase.minor,
    'riderPerKm': riderPerKm.minor,
    'pointsPer100': pointsPer100,
    'pointValue': pointValue.minor,
    'referralReward': referralReward.minor,
    'upiId': upiId,
    'privacyUrl': privacyUrl,
    if (wholeBills != (currency == '₹')) 'wholeBills': wholeBills,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  /// Another [currency] starts with what is usual for it.
  ShopSettings copyWith({
    String? id,
    String? name,
    String? tagline,
    String? phone,
    String? whatsapp,
    String? email,
    String? addressLine,
    GeoPoint? at,
    String? licenceNo,
    String? gstin,
    String? currency,
    bool? open,
    int? opensAt,
    int? closesAt,
    List<int>? closedWeekdays,
    List<DateTime>? closedDates,
    List<DateTime>? openDates,
    Money? minOrder,
    Money? deliveryFee,
    Money? freeDeliveryAbove,
    Money? expressFee,
    Money? handlingFee,
    double? radiusKm,
    Money? riderBase,
    Money? riderPerKm,
    int? pointsPer100,
    Money? pointValue,
    Money? referralReward,
    String? upiId,
    String? privacyUrl,
    bool? wholeBills,
    DateTime? updatedAt,
  }) => ShopSettings(
    id: id ?? this.id,
    name: name ?? this.name,
    tagline: tagline ?? this.tagline,
    phone: phone ?? this.phone,
    whatsapp: whatsapp ?? this.whatsapp,
    email: email ?? this.email,
    addressLine: addressLine ?? this.addressLine,
    at: at ?? this.at,
    licenceNo: licenceNo ?? this.licenceNo,
    gstin: gstin ?? this.gstin,
    currency: currency ?? this.currency,
    open: open ?? this.open,
    opensAt: opensAt ?? this.opensAt,
    closesAt: closesAt ?? this.closesAt,
    closedWeekdays: closedWeekdays ?? this.closedWeekdays,
    closedDates: closedDates ?? this.closedDates,
    openDates: openDates ?? this.openDates,
    minOrder: minOrder ?? this.minOrder,
    deliveryFee: deliveryFee ?? this.deliveryFee,
    freeDeliveryAbove: freeDeliveryAbove ?? this.freeDeliveryAbove,
    expressFee: expressFee ?? this.expressFee,
    handlingFee: handlingFee ?? this.handlingFee,
    radiusKm: radiusKm ?? this.radiusKm,
    riderBase: riderBase ?? this.riderBase,
    riderPerKm: riderPerKm ?? this.riderPerKm,
    pointsPer100: pointsPer100 ?? this.pointsPer100,
    pointValue: pointValue ?? this.pointValue,
    referralReward: referralReward ?? this.referralReward,
    upiId: upiId ?? this.upiId,
    privacyUrl: privacyUrl ?? this.privacyUrl,
    wholeBills:
        wholeBills ?? ((currency ?? this.currency) == this.currency ? this.wholeBills : null),
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// A record of who changed what. Never edited.
final class AuditEntry implements Entity {
  const AuditEntry({
    required this.id,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.action,
    this.details = '',
    this.subjectId,
    required this.at,
  });

  factory AuditEntry.fromJson(Json j) => AuditEntry(
    id: j.str('id'),
    actorId: j.str('actorId'),
    actorName: j.str('actorName'),
    actorRole: j.pick('actorRole', Role.values),
    action: j.str('action'),
    details: j.str('details', or: ''),
    subjectId: j.strOrNull('subjectId'),
    at: j.date('at'),
  );

  @override
  final String id;
  final String actorId;
  final String actorName;
  final Role actorRole;
  final String action;
  final String details;

  /// Id of the account or the order that this was done to. [details] only say its name or number,
  /// and names can change or belong to two people.
  final String? subjectId;
  final DateTime at;

  @override
  Json toJson() => {
    'id': id,
    'actorId': actorId,
    'actorName': actorName,
    'actorRole': actorRole.name,
    'action': action,
    'details': details,
    if (subjectId != null) 'subjectId': subjectId,
    'at': at.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(subjectId: () => null)`.
  AuditEntry copyWith({
    String? id,
    String? actorId,
    String? actorName,
    Role? actorRole,
    String? action,
    String? details,
    String? Function()? subjectId,
    DateTime? at,
  }) => AuditEntry(
    id: id ?? this.id,
    actorId: actorId ?? this.actorId,
    actorName: actorName ?? this.actorName,
    actorRole: actorRole ?? this.actorRole,
    action: action ?? this.action,
    details: details ?? this.details,
    subjectId: subjectId == null ? this.subjectId : subjectId(),
    at: at ?? this.at,
  );
}
