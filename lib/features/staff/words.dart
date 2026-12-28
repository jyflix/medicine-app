import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';

// Words and sums that the pages of the staff write the same way.

/// Totals without small change, which nobody needs in a large number.
Money whole(Money amount) => Money((amount.minor / 100).round() * 100);

/// "Thursday". The words come from [dayLabel], which names the days that are close by.
String weekdayName(DateTime day) => dayLabel(day, DateTime(day.year, day.month, day.day - 3));

/// The same words at the beginning of a line.
String asLine(String words) => words[0].toUpperCase() + words.substring(1);

/// The same words further on in a line: "Last order 14 Jun" becomes "last order 14 Jun".
String asPart(String line) => line[0].toLowerCase() + line.substring(1);

/// When [o] came in, and how: "Ordered by phone today, 11:20 am".
String placedWords(Order o, DateTime now) {
  final how = o.isCounter
      ? 'Sold'
      : o.byPhone
      ? 'Ordered by phone'
      : 'Placed';
  return '$how ${midSentence(dayTimeLabel(o.createdAt, now))}';
}

/// Where an order is, to go after somebody's name: "on the way with Kiran".
String whereabouts(Order o) {
  final rider = o.rider?.name.split(' ').first;
  return switch (o.status) {
    OrderStatus.placed => 'not accepted yet',
    OrderStatus.accepted => 'being packed',
    OrderStatus.packed => rider == null ? 'packed, no rider yet' : 'packed, $rider collects it',
    OrderStatus.pickedUp => 'on the way with ${rider ?? 'a rider'}',
    OrderStatus.arrived => '${rider ?? 'the rider'} is at the door',
    OrderStatus.delivered => o.isCounter ? 'sold at the counter' : 'delivered',
    OrderStatus.cancelled => o.isCounter ? 'undone' : 'cancelled',
    OrderStatus.returned => 'brought back',
  };
}
