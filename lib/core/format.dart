// Dates, times and numbers in the words people use. Everything the app says about time goes through
// here, so it always sounds the same.

import 'package:pharmacy_core/pharmacy_core.dart';

/// Whether times are written with 24 hours. The app copies the phone's own setting here whenever it
/// builds.
bool use24HourClock = false;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// "9:41 am", or "09:41" on a 24-hour phone. A whole hour is "9 am".
String clockLabel(DateTime t) => minuteLabel(t.hour * 60 + t.minute);

/// A time of day given as minutes after midnight.
String minuteLabel(int minutes) {
  final h = minutes ~/ 60 % 24, m = minutes % 60;
  final mm = m.toString().padLeft(2, '0');
  if (use24HourClock) return '${h.toString().padLeft(2, '0')}:$mm';
  final twelve = h % 12 == 0 ? 12 : h % 12;
  return '$twelve${m == 0 ? '' : ':$mm'} ${h < 12 ? 'am' : 'pm'}';
}

int _daysApart(DateTime a, DateTime b) =>
    // Counted in UTC, so a day with 23 or 25 hours is still one day.
    DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays;

/// "Today", "Tomorrow", "Friday", "3 Mar" or "3 Mar 2025".
String dayLabel(DateTime t, DateTime now) => switch (_daysApart(t, now)) {
  0 => 'Today',
  1 => 'Tomorrow',
  -1 => 'Yesterday',
  > 1 && < 7 => _days[t.weekday - 1],
  _ => dateLabel(t, now),
};

/// "3 Mar", with the year when it is not this one.
String dateLabel(DateTime t, DateTime now) =>
    '${t.day} ${_months[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'}';

/// "3 Mar 2027", always with the year.
String fullDateLabel(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}';

/// "Mar 2027", for expiry dates.
String monthLabel(DateTime t) => '${_months[t.month - 1]} ${t.year}';

/// "Monday" for 1 to "Sunday" for 7.
String weekdayLabel(int weekday) => _days[weekday - 1];

/// "Mon" for 1 to "Sun" for 7.
String weekdayShort(int weekday) => _days[weekday - 1].substring(0, 3);

/// "Today, 9:41 am".
String dayTimeLabel(DateTime t, DateTime now) => '${dayLabel(t, now)}, ${clockLabel(t)}';

/// "Just now", "5 min ago", "2 h ago", then the day.
String agoLabel(DateTime t, DateTime now) {
  final gone = now.difference(t);
  if (gone.inMinutes < 1) return 'Just now';
  if (gone.inMinutes < 60) return '${gone.inMinutes} min ago';
  if (gone.inHours < 12 && t.day == now.day) return '${gone.inHours} h ago';
  return dayTimeLabel(t, now);
}

/// What one of the functions above says, for the middle of a sentence: "just now" and
/// "yesterday, 4 pm". Names keep their capital: "Monday, 4 pm", "14 Jun".
String midSentence(String time) => time.startsWith(RegExp('Just|Today|Tomorrow|Yesterday|As soon'))
    ? time[0].toLowerCase() + time.substring(1)
    : time;

/// "12 min", "1 h 5 min", "3 days".
String spanLabel(Duration span) {
  if (span.inMinutes < 1) return 'less than a minute';
  if (span.inMinutes < 60) return '${span.inMinutes} min';
  if (span.inHours < 24) {
    final m = span.inMinutes % 60;
    return '${span.inHours} h${m == 0 ? '' : ' $m min'}';
  }
  return count(span.inDays, 'day');
}

/// "Today, 4 pm to 6 pm", or how soon for express.
String slotLabel(DeliverySlot? slot, DateTime now) => slot == null || slot.kind == SlotKind.express
    ? 'As soon as possible'
    : '${dayLabel(slot.start, now)}, ${clockLabel(slot.start)} to ${clockLabel(slot.end)}';

/// "850 m", "2.4 km".
String distanceLabel(double km) => km < 1
    ? '${((km * 1000 / 50).round() * 50).clamp(50, 950)} m'
    : '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';

/// "1 item", "3 items", "1,250 items".
String count(int n, String one, [String? many]) =>
    '${Money.group(n)} ${n == 1 ? one : many ?? '${one}s'}';

/// "1 pack", "3 packs": how much is in a bag or a basket. An "item" is one line of an order,
/// however many packs of it there are.
String packs(int n) => count(n, 'pack');

/// "4 x strip of 15 tablets": so many of one kind of pack.
String packWords(int n, String pack) =>
    pack.isEmpty ? packs(n) : '$n x ${pack[0].toLowerCase()}${pack.substring(1)}';

/// "A", "A and B", "A, B and C".
String joinWords(List<String> words) => words.length < 2
    ? words.join()
    : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';

/// "98765 43210", or "+91 98765 43210" when the country code was given. Other countries group their
/// numbers in other ways, so theirs stay as they are, with every digit.
String phoneLabel(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  final hasCode = phone.trim().startsWith('+');
  final isIndian = hasCode ? digits.length == 12 && digits.startsWith('91') : digits.length == 10;
  if (!isIndian) return phone;
  final local = digits.substring(digits.length - 10);
  return '${hasCode ? '+91 ' : ''}${local.substring(0, 5)} ${local.substring(5)}';
}

/// "Good morning", "Good afternoon" or "Good evening".
String greeting(DateTime now) => switch (now.hour) {
  >= 4 && < 12 => 'Good morning',
  >= 12 && < 17 => 'Good afternoon',
  _ => 'Good evening',
};
