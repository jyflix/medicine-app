// The settings of the shop, and the audit log of what its team did.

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
    this.utcOffset,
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
    closedDates: _days(j, 'closedDates'),
    openDates: _days(j, 'openDates'),
    utcOffset: _offset(j),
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

  /// Empty when there is none.
  final String whatsapp;
  final String email;
  final String addressLine;

  /// Where the shop is on the map. A new one is at 0, 0, and nobody can order until that is
  /// changed.
  final GeoPoint at;

  /// Drug licence number, printed on invoices.
  final String licenceNo;

  /// GST number, printed on invoices. Empty when there is none.
  final String gstin;

  /// The sign in front of prices, such as ₹.
  final String currency;

  /// Whether the shutter is up, which only the shop itself can say. Express delivery needs an open
  /// shop.
  final bool open;

  /// Minutes after midnight.
  final int opensAt;

  /// Earlier than [opensAt] when the shop stays open past midnight.
  final int closesAt;

  /// Days off that come back every week. Monday is 1, as in [DateTime.weekday].
  final List<int> closedWeekdays;

  /// Holidays, each written as the first moment of the day on this device. In JSON it is that
  /// moment in the shop, which can be on another day elsewhere.
  final List<DateTime> closedDates;

  /// Days off on which somebody has pulled the shutter up all the same.
  final List<DateTime> openDates;

  /// How far the clock in the shop is ahead of UTC, in minutes, as its server says. A phone can be
  /// in another time zone, and the shop opens and delivers by its own clock. Null in the demo.
  final int? utcOffset;

  /// What the goods of an order have to cost at least, before any discount.
  final Money minOrder;
  final Money deliveryFee;

  /// Delivery is free when the goods cost this much or more after a coupon.
  final Money freeDeliveryAbove;

  /// On top of [deliveryFee], for orders that are wanted as soon as possible.
  final Money expressFee;

  /// A flat fee on every order that is delivered.
  final Money handlingFee;

  /// How far the shop delivers, in a straight line.
  final double radiusKm;

  /// What a rider earns for a trip, before [riderPerKm] for the road. Only admins see these two.
  final Money riderBase;
  final Money riderPerKm;

  /// Points earned for every 100 major units spent.
  final int pointsPer100;

  /// What one point is worth when redeemed.
  final Money pointValue;

  /// What both get when an invited customer has received their first order. Zero when there is no
  /// reward.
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
    'closedDates': [for (final d in closedDates) _startOf(d)],
    if (openDates.isNotEmpty) 'openDates': [for (final d in openDates) _startOf(d)],
    'utcOffset': ?utcOffset,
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

  static int? _offset(Json j) {
    final minutes = j.integerOrNull('utcOffset');
    if ((minutes ?? 0).abs() > 24 * 60) throw const FormatException('Bad value for "utcOffset"');
    return minutes;
  }

  /// Days that are written down as their first moment in the shop.
  static List<DateTime> _days(Json j, String key) {
    final offset = _offset(j), starts = j.dates(key);
    if (offset == null) return starts;
    DateTime dayOf(DateTime start) {
      // From the middle of the day, because the shop may put its clock forward or back by then.
      final noon = start.toUtc().add(Duration(hours: 12, minutes: offset));
      return DateTime(noon.year, noon.month, noon.day);
    }

    return [...starts.map(dayOf)];
  }

  /// The first moment of [day] in the shop.
  int _startOf(DateTime day) {
    final isHere = utcOffset == null || utcOffset == DateTime.now().timeZoneOffset.inMinutes;
    final start = isHere ? day : DateTime.utc(day.year, day.month, day.day, 0, -utcOffset!);
    return start.millisecondsSinceEpoch;
  }

  /// Another [currency] starts with what is usual for it. Nullable fields take a closure so they
  /// can be cleared: `copyWith(utcOffset: () => null)`.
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
    int? Function()? utcOffset,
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
    utcOffset: utcOffset == null ? this.utcOffset : utcOffset(),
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

/// A record of who changed what, for admins only. Nobody can edit one. When a customer deletes
/// their account, what names them goes from here too.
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

  /// What they were called at the time.
  final String actorName;
  final Role actorRole;

  /// What they did, such as "Changed a price".
  final String action;

  /// What they did it to, such as "Cetirizine 10 mg: ₹20 to ₹18". Can be empty.
  final String details;

  /// Id of what this was done to, mostly an account or an order. [details] only say its name or
  /// number, and names can change or belong to two people. Null when no id was written down, as
  /// for a coupon.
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
