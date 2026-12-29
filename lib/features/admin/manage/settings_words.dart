import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../staff/coupon_words.dart' show basketOf;
import 'delivery_area.dart' show kmWords;
import 'hours_strip.dart';
import 'settings_draft.dart';

/// An order as an example: what is in the basket, and what comes on top of it.
typedef FeeExample = ({String name, Money goods, Money fees});

/// What the shop's settings come to, in a few words and in examples.
extension SettingsWords on ShopSettings {
  /// What stands beside a group in the list of all of them. So short that it stays there with large
  /// letters on a small phone. Null for a group that has no single value.
  String? valueOf(SettingsGroup group, DateTime now) => switch (group) {
    SettingsGroup.holidays => switch (holidaysFrom(now)) {
      [] => 'None',
      [final day] => dateLabel(day, now),
      final days => '${days.length} days',
    },
    SettingsGroup.hours => hoursWords(this),
    SettingsGroup.area => onTheMap ? kmWords(radiusKm) : null,
    SettingsGroup.fees => alwaysFree ? 'Free' : '$deliveryFee',
    SettingsGroup.riders =>
      riderBase.isPositive || riderPerKm.isZero ? '$riderBase' : '$riderPerKm',
    SettingsGroup.payments => upiId.isEmpty ? 'Off' : 'On',
    SettingsGroup.points => pointsPer100 == 0 && referralReward.isZero ? 'Off' : 'On',
    SettingsGroup.currency => currency,
    _ => null,
  };

  /// The holidays that are still to come.
  List<DateTime> holidaysFrom(DateTime now) => [
    for (final day in closedDates)
      if (!day.isBefore(dayOf(now))) day,
  ];

  bool get alwaysFree => deliveryFee.isZero || freeDeliveryAbove.isZero;

  /// A usual order that is too small for free delivery, if there is one.
  Money get _usual {
    if (alwaysFree) return Money.max(Money.of(300), minOrder);
    final half = (freeDeliveryAbove.major * 0.8 / 50).floor() * 50;
    return Money.max(Money.of(half < 50 ? 50 : half), minOrder);
  }

  /// Three orders with what they cost besides the goods, worked out like at the checkout: a usual
  /// one, the same one in a hurry, and one that is large enough for free delivery.
  List<FeeExample> get feeExamples {
    final now = DateTime(2020);
    FeeExample example(Money goods, SlotKind slot, String kind) => (
      name: '$goods $kind',
      goods: goods,
      fees:
          quote(shop: this, items: basketOf(goods, now), now: now, slot: slot).bill.total -
          goods.roundedLike(this),
    );
    final large = alwaysFree ? _usual * 2 : Money.max(freeDeliveryAbove, _usual);
    return [
      example(_usual, SlotKind.scheduled, 'order'),
      example(_usual, SlotKind.express, 'express'),
      if (large != _usual) example(large, SlotKind.scheduled, 'order'),
    ];
  }

  /// What a rider gets for a trip of [km] kilometres.
  Money tripPay(double km) => riderPayFor(this, km);
}

extension on Money {
  /// As the total of a bill is written in [shop].
  Money roundedLike(ShopSettings shop) => shop.wholeBills ? round() : this;
}
