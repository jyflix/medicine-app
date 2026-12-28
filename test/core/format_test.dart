import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

void main() {
  final now = DateTime(2026, 12, 24, 15, 30);
  tearDown(() => use24HourClock = false);

  test('times of day', () {
    expect(clockLabel(DateTime(2026, 1, 1, 9, 41)), '9:41 am');
    expect(minuteLabel(0), '12 am');
    expect(minuteLabel(12 * 60), '12 pm');
    expect(minuteLabel(20 * 60 + 5), '8:05 pm');
    expect(minuteLabel(24 * 60), '12 am');
    use24HourClock = true;
    expect(minuteLabel(9 * 60), '09:00');
  });

  test('days', () {
    expect(dayLabel(DateTime(2026, 12, 24, 0, 1), now), 'Today');
    expect(dayLabel(DateTime(2026, 12, 25, 23), now), 'Tomorrow');
    expect(dayLabel(DateTime(2026, 12, 23), now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 12, 28), now), 'Monday');
    expect(dayLabel(DateTime(2026, 12, 31), now), '31 Dec');
    expect(dayLabel(DateTime(2026, 12, 21), now), '21 Dec');
    expect(dayLabel(DateTime(2027, 1, 9), now), '9 Jan 2027');
    expect(monthLabel(DateTime(2027, 3)), 'Mar 2027');
    expect(weekdayShort(DateTime.sunday), 'Sun');
  });

  test('how long ago', () {
    expect(agoLabel(now, now), 'Just now');
    expect(agoLabel(now.add(const Duration(seconds: 20)), now), 'Just now');
    expect(agoLabel(now.subtract(const Duration(minutes: 5)), now), '5 min ago');
    expect(agoLabel(now.subtract(const Duration(hours: 2)), now), '2 h ago');
    expect(agoLabel(DateTime(2026, 12, 23, 20), now), 'Yesterday, 8 pm');
    expect(agoLabel(DateTime(2026, 12, 24, 1), now), 'Today, 1 am');
  });

  test('in the middle of a sentence', () {
    expect(midSentence('Just now'), 'just now');
    expect(midSentence('Yesterday, 8 pm'), 'yesterday, 8 pm');
    expect(midSentence('As soon as possible'), 'as soon as possible');
    expect(midSentence('Monday, 4 pm'), 'Monday, 4 pm');
    expect(midSentence('14 Jun'), '14 Jun');
    expect(midSentence('5 min ago'), '5 min ago');
  });

  test('spans, distances and slots', () {
    expect(spanLabel(const Duration(minutes: 65)), '1 h 5 min');
    expect(spanLabel(const Duration(hours: 2)), '2 h');
    expect(spanLabel(const Duration(days: 1)), '1 day');
    expect(distanceLabel(0.01), '50 m');
    expect(distanceLabel(0.84), '850 m');
    expect(distanceLabel(0.99), '950 m');
    expect(distanceLabel(2.44), '2.4 km');
    expect(slotLabel(null, now), 'As soon as possible');
    expect(
      slotLabel(
        DeliverySlot(
          kind: SlotKind.scheduled,
          start: DateTime(2026, 12, 25, 16),
          end: DateTime(2026, 12, 25, 18),
        ),
        now,
      ),
      'Tomorrow, 4 pm to 6 pm',
    );
  });

  test('words', () {
    expect(count(1, 'item'), '1 item');
    expect(count(0, 'item'), '0 items');
    expect(packs(3), '3 packs');
    expect(packWords(4, 'Strip of 15 tablets'), '4 x strip of 15 tablets');
    expect(packWords(1, ''), '1 pack');
    expect(count(2, 'strip of tablets', 'strips of tablets'), '2 strips of tablets');
    expect(count(12845, 'point'), '12,845 points');
    expect(joinWords(['A']), 'A');
    expect(joinWords(['A', 'B', 'C']), 'A, B and C');
    expect(phoneLabel('9876543210'), '98765 43210');
    expect(phoneLabel('+919876543210'), '+91 98765 43210');
    expect(phoneLabel('108'), '108');
    // A page that fills its field with this must not lose a digit of numbers from elsewhere.
    expect(phoneLabel('0151 23456789'), '0151 23456789');
    expect(phoneLabel('+6591234567'), '+6591234567');
    expect(phoneLabel('+14155550132'), '+14155550132');
    expect(greeting(now), 'Good afternoon');
    expect(greeting(DateTime(2026, 1, 1, 2)), 'Good evening');
  });
}
