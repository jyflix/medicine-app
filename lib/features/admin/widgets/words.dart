import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';

/// Totals without small change, which nobody needs in a large number.
Money whole(Money amount) => Money((amount.minor / 100).round() * 100);

/// "Thursday". The words come from [dayLabel], which names the days that are close by.
String weekdayName(DateTime day) => dayLabel(day, DateTime(day.year, day.month, day.day - 3));

/// What a function of format.dart says about a time, for the middle of a sentence: "just now",
/// "yesterday, 4 pm", but "Monday, 4 pm".
String inside(String time) => RegExp('^(Just|Today|Tomorrow|Yesterday|As soon)').hasMatch(time)
    ? time[0].toLowerCase() + time.substring(1)
    : time;

/// The same words at the beginning of a line.
String asLine(String words) => words[0].toUpperCase() + words.substring(1);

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
