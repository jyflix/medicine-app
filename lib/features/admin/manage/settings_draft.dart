import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:pharmacy_core/pharmacy_core.dart';

/// The groups of the shop's settings. Each has a page of its own.
enum SettingsGroup {
  shop,
  hours,
  holidays,
  invoice,
  area,
  fees,
  riders,
  payments,
  points,
  currency,
}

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

  /// Every setting that has a field somewhere, by its name in the record. One that is not in here
  /// never counts as changed.
  static const _fields = {
    'name',
    'tagline',
    'phone',
    'whatsapp',
    'email',
    'addressLine',
    'licenceNo',
    'gstin',
    'upiId',
    'privacyUrl',
    'opensAt',
    'closesAt',
    'closedWeekdays',
    'closedDates',
    'at',
    'radiusKm',
    'deliveryFee',
    'freeDeliveryAbove',
    'expressFee',
    'handlingFee',
    'minOrder',
    'riderBase',
    'riderPerKm',
    'pointsPer100',
    'pointValue',
    'referralReward',
    'currency',
    'wholeBills',
  };

  /// The place on the map is made of two numbers, and there can be several days off.
  static bool _same(Object? a, Object? b) => switch ((a, b)) {
    (final Map<Object?, Object?> a, final Map<Object?, Object?> b) => mapEquals(a, b),
    (final List<Object?> a, final List<Object?> b) => listEquals(a, b),
    _ => a == b,
  };

  /// The names of the settings that are different now.
  Set<String> get changed {
    final before = _base.toJson(), after = _now.toJson();
    return {
      for (final key in _fields)
        if (!_same(before[key], after[key])) key,
    };
  }

  bool get isEmpty => changed.isEmpty;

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
    for (final key in _fields) {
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
  static String? name(String? text) => _isBlank(text) ? 'Enter the shop name' : null;

  static String? address(String? text) => _isBlank(text) ? 'Enter the shop address' : null;

  static String? phone(String? text) => _digits(text) ? null : 'Enter a valid phone number';

  static String? whatsapp(String? text) =>
      _isBlank(text) || _digits(text) ? null : 'Enter a valid number, or leave it empty';

  static String? email(String? text) => _isBlank(text) || _email.hasMatch(text!.trim())
      ? null
      : 'Enter a valid email, or leave it empty';

  static String? upi(String? text) =>
      _isBlank(text) || _upi.hasMatch(text!.trim()) ? null : 'Enter it like name@bank';

  static String? privacy(String? text) =>
      _isBlank(text) || webAddress(text!) != null ? null : 'Enter it like yourshop.com/privacy';

  static String? hours(ShopSettings s) => s.opensAt == s.closesAt
      ? 'Opening and closing time are the same'
      : s.closedWeekdays.length == 7
      ? 'Open on at least one day'
      : null;

  /// More points for a purchase than it cost would be free money.
  static String? points(ShopSettings s) =>
      s.pointsPer100 > 10000 ~/ (s.pointValue.minor < 1 ? 1 : s.pointValue.minor)
      ? 'Points are worth more than the order'
      : null;

  static String? currency(String? text) => _isBlank(text) ? 'Enter a currency sign' : null;

  static bool _isBlank(String? text) => text == null || text.trim().isEmpty;

  static bool _digits(String? text) => switch ((text ?? '').replaceAll(RegExp(r'\D'), '').length) {
    >= 8 && <= 15 => true,
    _ => false,
  };
}
