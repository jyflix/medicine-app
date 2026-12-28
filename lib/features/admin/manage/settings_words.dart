import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../staff/coupon_words.dart' show basketOf;
import 'delivery_area.dart' show kmWords;
import 'hours_strip.dart';
import 'settings_draft.dart';

/// What the shop's settings mean, read back in plain sentences.
extension SettingsWords on ShopSettings {
  /// One line for each group, shown while it is closed.
  String summaryOf(SettingsGroup group) => switch (group) {
    SettingsGroup.shop => [name, phoneLabel(phone)].where((s) => s.isNotEmpty).join('\n'),
    SettingsGroup.hours => [
      open ? hours : 'Closed for now, usually ${_inside(hours)}',
      if (closedWeekdays.isNotEmpty)
        'closed on ${joinWords([for (final d in closedWeekdays) '${weekdayLabel(d)}s'])}',
    ].join(', '),
    SettingsGroup.delivery when !onTheMap => 'Not on the map yet',
    SettingsGroup.delivery => [
      'Up to ${kmWords(radiusKm)}',
      if (_alwaysFree) 'free for everybody' else '$deliveryFee, free from $freeDeliveryAbove',
    ].join(', '),
    SettingsGroup.riders => switch ((riderBase.isPositive, riderPerKm.isPositive)) {
      (true, true) => '$riderBase a trip and $riderPerKm for each km',
      (true, false) => '$riderBase a trip',
      (false, true) => '$riderPerKm for each km',
      _ => 'Nothing for a trip',
    },
    SettingsGroup.points => [
      if (pointsPer100 > 0) '${count(pointsPer100, 'point')} for every ${Money.of(100)}',
      if (referralReward.isPositive) '$referralReward for an invite',
      if (pointsPer100 == 0 && !referralReward.isPositive) 'Switched off',
    ].join(', '),
    SettingsGroup.currency => wholeBills ? '$currency, bills are rounded' : currency,
  };

  String get hours => hoursWords(this);

  static String _inside(String words) => words[0].toLowerCase() + words.substring(1);

  bool get _alwaysFree => deliveryFee.isZero || freeDeliveryAbove.isZero;

  /// A usual order that is too small for free delivery, if there is one.
  Money get _usual {
    final half = (freeDeliveryAbove.major * 0.8 / 50).floor() * 50;
    return Money.max(Money.of(half < 50 ? 50 : half), minOrder);
  }

  /// What an order costs besides the goods, worked out like at the checkout.
  String get deliveryInWords {
    final now = DateTime(2020);
    final basket = _alwaysFree ? Money.of(300) : _usual;
    Bill bill(SlotKind slot) =>
        quote(shop: this, items: basketOf(basket, now), now: now, slot: slot).bill;
    final later = bill(SlotKind.scheduled), atOnce = bill(SlotKind.express);
    final pays = [
      if (later.deliveryFee.isPositive) '${later.deliveryFee} for delivery',
      if (later.handlingFee.isPositive) '${later.handlingFee} for handling',
    ];
    final more = atOnce.total - later.total;
    return [
      if (minOrder.isPositive) 'Orders start at $minOrder.',
      if (pays.isNotEmpty) 'With goods for $basket a customer pays ${joinWords(pays)}.',
      if (_alwaysFree)
        'Delivery is free for everybody.'
      else
        'From $freeDeliveryAbove the delivery is free.',
      if (more.isPositive) 'Bringing it at once costs $more more.',
    ].join(' ');
  }

  /// What a rider gets for a trip of [km] kilometres.
  Money tripPay(double km) => riderPayFor(this, km);

  /// What customers collect with an order, and what an invite brings.
  String get pointsInWords {
    final basket = Money.of(500), points = pointsFor(basket, this);
    return [
      if (points == 0)
        'Nobody collects points.'
      else if (pointValue.isZero)
        'An order for $basket earns ${count(points, 'point')}, but they are worth nothing.'
      else
        'An order for $basket earns ${count(points, 'point')}. '
            'They take ${pointValue * points} off a later one.',
      if (referralReward.isPositive)
        'When somebody new comes with an invite and their first order is delivered, '
            'both of them get $referralReward.'
      else
        'There is no reward for inviting somebody.',
    ].join(' ');
  }
}
