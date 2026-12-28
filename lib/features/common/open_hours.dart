// When the shop is open and how soon something from it is at a door, in the words customers read on
// every page.

import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';

/// For a shop that does not say yet where it is. Nobody can order from it.
const notReadyTitle = 'We are still setting up';

/// The line below [notReadyTitle].
const notReadyBody = 'Please order in a few days.';

/// Whether the shop never closes.
bool isAllDay(ShopSettings shop) => shop.opensAt == 0 && shop.closesAt == 24 * 60;

/// Whether tomorrow is a day off. Nobody has to know before the afternoon.
bool closedTomorrow(ShopSettings shop, DateTime now) {
  final there = shop.otherClock(now) ?? now;
  return there.hour >= 12 && !shop.opensOnDay(DateTime(there.year, there.month, there.day + 1));
}

/// "Open day and night", "Open until 10 pm", and with [now] also "Open until 10 pm, closed
/// tomorrow". For a shop that is open.
String openWords(ShopSettings shop, [DateTime? now]) {
  final tomorrowOff = now != null && closedTomorrow(shop, now);
  final words = isAllDay(shop) && shop.closedWeekdays.isEmpty && !tomorrowOff
      ? 'Open day and night'
      : 'Open until ${minuteLabel(now == null ? shop.closesAt : shop.timeHere(shop.closesAt, now))}';
  return tomorrowOff ? '$words, closed tomorrow' : words;
}

/// "Closed now. We open at 8 am", as exact as the shop's own settings allow.
String closedWords(ShopSettings shop, DateTime now) => switch (opensWhen(shop, now)) {
  null => 'Closed for the moment',
  final moment => 'Closed now. We open $moment',
};

/// "at 8 am", "tomorrow at 8 am", "on Monday at 8 am". Null while the shutter is down during
/// opening hours, because only the shopkeeper knows for how long.
String? opensWhen(ShopSettings shop, DateTime now) {
  final next = shop.nextOpening(now);
  if (next == null) return null;
  final day = switch (dayLabel(next, now)) {
    'Today' => '',
    'Tomorrow' => 'tomorrow ',
    final day => 'on $day ',
  };
  return '${day}at ${minuteLabel(shop.timeHere(shop.opensAt, now))}';
}

/// "Closed on Sundays and on 1 Jan." Null for a shop without days off.
String? daysOffWords(ShopSettings shop, DateTime now) {
  final days = [
    for (final d in shop.closedWeekdays) 'on ${weekdayLabel(d)}s',
    for (final d in shop.closedDates)
      if (!d.isBefore(dayOf(now))) 'on ${dateLabel(d, now)}',
  ];
  if (days.isEmpty) return null;
  final last = days.removeLast();
  return 'Closed ${days.isEmpty ? '' : '${days.join(', ')} and '}$last.';
}

/// When somebody looks at a question that has just been sent.
String lookedAtWhen(ShopSettings shop, DateTime now) => shop.openOn(now)
    ? 'We look at it now.'
    : switch (opensWhen(shop, now)) {
        null => 'We look at it when we are open again.',
        final moment => 'We look at it when we open, $moment.',
      };

/// Minutes until an order leaves the shop and reaches [address], as the shop plans it. Roads
/// are about a third longer than a straight line.
int minutesTo(ShopSettings shop, Address address) =>
    10 + etaMinutes(shop.at.kmTo(address.at) * 1.35);

/// The same as people are told it: to five minutes, because a promise to the minute would be
/// made up.
int aboutMinutesTo(ShopSettings shop, Address address) =>
    (minutesTo(shop, address) / 5).round() * 5;
