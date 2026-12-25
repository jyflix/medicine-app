import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';

/// When the shop is open and how soon something from it is at a door, in the words customers
/// read on every page.

/// For a shop that does not say yet where it is. Nobody can order from it.
const notReadyTitle = 'We are still setting up';
const notReadyBody = 'Please order in a few days.';

/// Whether the shop never closes.
bool isAllDay(ShopSettings shop) => shop.opensAt == 0 && shop.closesAt == 24 * 60;

/// "Open day and night", "Open until 10 pm". For a shop that is open.
String openWords(ShopSettings shop) =>
    isAllDay(shop) ? 'Open day and night' : 'Open until ${minuteLabel(shop.closesAt)}';

/// "Closed now. We open at 8 am", as exact as the shop's own settings allow.
String closedWords(ShopSettings shop, DateTime now) => switch (opensWhen(shop, now)) {
  null => 'Closed for the moment',
  final moment => 'Closed now. We open $moment',
};

/// "at 8 am", "tomorrow at 8 am". Null while the shutter is down during opening hours, because
/// only the shopkeeper knows for how long.
String? opensWhen(ShopSettings shop, DateTime now) {
  if (shop.withinHours(now)) return null;
  final later = now.hour * 60 + now.minute >= shop.opensAt;
  return '${later ? 'tomorrow ' : ''}at ${minuteLabel(shop.opensAt)}';
}

/// Minutes until an order leaves the shop and reaches [address], as the shop plans it. Roads
/// are about a third longer than a straight line.
int minutesTo(ShopSettings shop, Address address) =>
    10 + etaMinutes(shop.at.kmTo(address.at) * 1.35);

/// The same as people are told it: to five minutes, because a promise to the minute would be
/// made up.
int aboutMinutesTo(ShopSettings shop, Address address) =>
    (minutesTo(shop, address) / 5).round() * 5;
