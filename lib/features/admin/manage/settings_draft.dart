import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:pharmacy_core/pharmacy_core.dart';

/// The groups of the shop's settings, in the order of the page: who the shop is, when it is
/// open, where it delivers and for how much, what riders get for a trip, what customers
/// collect, and how amounts are written.
enum SettingsGroup { shop, hours, delivery, riders, points, currency }

/// Changes one or more settings of the draft.
typedef EditSettings = void Function(ShopSettings Function(ShopSettings now) change);

/// Changes to the shop's settings that are not saved yet. What nobody touched here goes on
/// following the record, also when somebody changes it on another phone meanwhile.
final class SettingsDraft {
  SettingsDraft(ShopSettings live) : _base = live, _now = live;

  /// The record these changes were made to.
  ShopSettings _base;
  ShopSettings _now;

  /// The settings as they stand on the page.
  ShopSettings get now => _now;

  /// The settings as they are saved.
  ShopSettings get saved => _base;

  /// Every setting on the page by its name in the record, with its group and the words for it.
  /// A setting that is not in here never counts as changed.
  static const _fields = <String, (SettingsGroup, String)>{
    'name': (SettingsGroup.shop, 'name'),
    'tagline': (SettingsGroup.shop, 'tagline'),
    'phone': (SettingsGroup.shop, 'phone number'),
    'whatsapp': (SettingsGroup.shop, 'WhatsApp number'),
    'email': (SettingsGroup.shop, 'email'),
    'addressLine': (SettingsGroup.shop, 'address'),
    'licenceNo': (SettingsGroup.shop, 'licence number'),
    'gstin': (SettingsGroup.shop, 'GSTIN'),
    'upiId': (SettingsGroup.shop, 'UPI ID'),
    'privacyUrl': (SettingsGroup.shop, 'privacy policy'),
    'opensAt': (SettingsGroup.hours, 'opening hours'),
    'closesAt': (SettingsGroup.hours, 'opening hours'),
    'closedWeekdays': (SettingsGroup.hours, 'days off'),
    'closedDates': (SettingsGroup.hours, 'holidays'),
    'at': (SettingsGroup.delivery, 'place on the map'),
    'radiusKm': (SettingsGroup.delivery, 'delivery area'),
    'deliveryFee': (SettingsGroup.delivery, 'delivery fee'),
    'freeDeliveryAbove': (SettingsGroup.delivery, 'free delivery'),
    'expressFee': (SettingsGroup.delivery, 'express fee'),
    'handlingFee': (SettingsGroup.delivery, 'handling fee'),
    'minOrder': (SettingsGroup.delivery, 'smallest order'),
    'riderBase': (SettingsGroup.riders, 'rider pay'),
    'riderPerKm': (SettingsGroup.riders, 'rider pay'),
    'pointsPer100': (SettingsGroup.points, 'points'),
    'pointValue': (SettingsGroup.points, 'points'),
    'referralReward': (SettingsGroup.points, 'invite reward'),
    'currency': (SettingsGroup.currency, 'currency'),
    'wholeBills': (SettingsGroup.currency, 'rounding'),
  };

  Iterable<(SettingsGroup, String)> get _changed sync* {
    final before = _base.toJson(), after = _now.toJson();
    for (final MapEntry(:key, :value) in _fields.entries) {
      if (!_same(before[key], after[key])) yield value;
    }
  }

  /// The place on the map is made of two numbers, and there can be several days off.
  static bool _same(Object? a, Object? b) => switch ((a, b)) {
    (final Map<Object?, Object?> a, final Map<Object?, Object?> b) => mapEquals(a, b),
    (final List<Object?> a, final List<Object?> b) => listEquals(a, b),
    _ => a == b,
  };

  bool get isEmpty => _changed.isEmpty;

  /// The groups with something new in them.
  Set<SettingsGroup> get groups => {for (final (group, _) in _changed) group};

  /// What changed, in words: "opening hours", "delivery fee".
  List<String> get words => {for (final (_, name) in _changed) name}.toList();

  void edit(ShopSettings Function(ShopSettings now) change) => _now = change(_now);

  /// Takes over what changed in the record and keeps what changed here.
  void follow(ShopSettings live) {
    if (identical(live, _base)) return;
    final next = merged(live, from: _base, to: _now);
    _base = live;
    _now = next;
  }

  /// Counts what [sent] changed about [before] as saved. The shop tidies what people type, so the
  /// next [follow] brings it the way it is kept.
  void settle(ShopSettings before, ShopSettings sent) =>
      _base = merged(_base, from: before, to: sent);

  /// Forgets the changes.
  void reset() => _now = _base;

  /// The [live] settings with everything that differs between [from] and [to] set as in [to].
  static ShopSettings merged(
    ShopSettings live, {
    required ShopSettings from,
    required ShopSettings to,
  }) {
    final before = from.toJson(), after = to.toJson(), next = live.toJson();
    for (final key in _fields.keys) {
      if (!_same(after[key], before[key])) next[key] = after[key];
    }
    return ShopSettings.fromJson(next);
  }
}

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _upi = RegExp(r'^[\w.-]{2,}@[A-Za-z][\w.-]+$');

/// Says what is wrong with a setting, in the words that stand next to its field, or null when
/// nothing is. The shop checks the same again when it saves.
abstract final class SettingsRules {
  static String? name(String? text) => _isBlank(text) ? 'Give the shop a name.' : null;

  static String? address(String? text) => _isBlank(text) ? "Add the shop's address." : null;

  static String? phone(String? text) =>
      _digits(text) ? null : 'Add a phone number customers can call.';

  static String? whatsapp(String? text) =>
      _isBlank(text) || _digits(text) ? null : 'Check the number, or leave it empty.';

  static String? email(String? text) => _isBlank(text) || _email.hasMatch(text!.trim())
      ? null
      : 'Check the email address, or leave it empty.';

  static String? upi(String? text) =>
      _isBlank(text) || _upi.hasMatch(text!.trim()) ? null : 'It looks like name@bank.';

  static String? privacy(String? text) =>
      _isBlank(text) || webAddress(text!) != null ? null : 'It looks like yourshop.com/privacy.';

  static String? hours(ShopSettings s) => s.opensAt == s.closesAt
      ? 'It opens and closes at the same time. Choose another time, or open all day.'
      : s.closedWeekdays.length == 7
      ? 'The shop has to open on one day of the week. To close it for longer, pull the shutter down.'
      : null;

  /// More points for a purchase than it cost would be free money.
  static String? points(ShopSettings s) =>
      s.pointsPer100 > 10000 ~/ (s.pointValue.minor < 1 ? 1 : s.pointValue.minor)
      ? 'These points would be worth more than what customers spend.'
      : null;

  static String? currency(String? text) => _isBlank(text) ? 'Choose a currency sign.' : null;

  static bool _isBlank(String? text) => text == null || text.trim().isEmpty;

  static bool _digits(String? text) => switch ((text ?? '').replaceAll(RegExp(r'\D'), '').length) {
    >= 8 && <= 15 => true,
    _ => false,
  };

  /// The first group that cannot be saved as it is.
  static SettingsGroup? firstWrong(ShopSettings s) {
    final shop = [
      name(s.name),
      phone(s.phone),
      whatsapp(s.whatsapp),
      email(s.email),
      address(s.addressLine),
      upi(s.upiId),
      privacy(s.privacyUrl),
    ];
    if (shop.any((problem) => problem != null)) return SettingsGroup.shop;
    if (hours(s) != null) return SettingsGroup.hours;
    if (points(s) != null) return SettingsGroup.points;
    if (currency(s.currency) != null) return SettingsGroup.currency;
    return null;
  }
}
