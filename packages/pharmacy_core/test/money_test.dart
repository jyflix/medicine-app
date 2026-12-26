import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => Money.symbol = '₹');

  group('amounts', () {
    test('are read from major units without losing a paisa', () {
      expect(Money.of(45.5).minor, 4550);
      expect(Money.of(0.29).minor, 29); // 0.29 * 100 is 28.999999999999996
      expect(Money.of(19.99).minor, 1999);
      expect(Money.of(-2.35).minor, -235);
      expect(Money.of(100000).minor, 10000000);
    });

    test('add, subtract, compare and sum exactly', () {
      final tenth = Money.of(0.1);
      expect(Money.sum(List.filled(1000, tenth)), Money.of(100));
      expect(Money.sum(const []), Money.zero);
      expect(Money.of(5) - Money.of(7.25), Money.of(-2.25));
      expect(-Money.of(3), Money.of(-3));
      expect(Money.of(3) < Money.of(4), isTrue);
      expect(Money.of(4) <= Money.of(4), isTrue);
      expect(Money.of(4) >= Money.of(5), isFalse);
      expect(Money.min(Money.of(1), Money.of(2)), Money.of(1));
      expect(Money.max(Money.of(1), Money.of(2)), Money.of(2));
      expect(Money.of(9).clamp(Money.zero, Money.of(5)), Money.of(5));
      expect([Money.of(3), Money.of(1), Money.of(2)]..sort(), [
        Money.of(1),
        Money.of(2),
        Money.of(3),
      ]);
      expect({Money.of(1), Money.of(1.00)}, hasLength(1));
    });

    test('multiply by a count exactly and round a fraction to the nearest paisa', () {
      expect(Money.of(33.33) * 3, Money.of(99.99));
      expect(Money.of(8) * 1.23456, const Money(988));
      expect(const Money(1) * 0.5, const Money(1));
    });

    test('compare as a share of a total, even an empty one', () {
      expect(Money.of(25).ratioOf(Money.of(100)), 0.25);
      expect(Money.of(25).ratioOf(Money.zero), 0);
    });
  });

  group('printing', () {
    test('groups rupees in lakhs and other currencies in thousands', () {
      expect('${Money.of(999)}', '₹999');
      expect('${Money.of(1000)}', '₹1,000');
      expect('${Money.of(128450.5)}', '₹1,28,450.50');
      expect('${Money.of(123456789)}', '₹12,34,56,789');
      expect(Money.group(12845), '12,845');
      expect(Money.group(-128450), '-1,28,450');
      Money.symbol = r'$';
      expect('${Money.of(123456789)}', r'$123,456,789');
    });

    test('shows paise only when there are some, unless told otherwise', () {
      expect('${Money.of(45)}', '₹45');
      expect('${Money.of(45.5)}', '₹45.50');
      expect('${const Money(5)}', '₹0.05');
      expect(Money.of(45).format(decimals: true), '₹45.00');
      expect(Money.of(45.5).format(decimals: false), '₹46');
      expect(Money.of(999.5).format(decimals: false), '₹1,000');
    });

    test('puts one sign in front, and none on nothing', () {
      expect('${Money.of(-45.5)}', '-₹45.50');
      expect(Money.of(45).format(plus: true), '+₹45');
      expect(Money.of(-45).format(plus: true), '-₹45');
      expect(Money.zero.format(plus: true), '₹0');
      expect(const Money(-40).format(decimals: false), '₹0');
      expect(const Money(-50).format(decimals: false), '-₹1');
    });

    test('shortens large amounts for tiles', () {
      final shown = {
        0: '₹0',
        950: '₹950',
        999.49: '₹999',
        999.5: '₹1K',
        1000: '₹1K',
        12400: '₹12.4K',
        99949: '₹99.9K',
        99950: '₹1L',
        320000: '₹3.2L',
        9994999: '₹99.9L',
        9995000: '₹1Cr',
        25000000: '₹2.5Cr',
        -12400: '-₹12.4K',
      };
      shown.forEach((amount, text) => expect(Money.of(amount).compact, text, reason: '$amount'));
      Money.symbol = r'$';
      expect(Money.of(999499).compact, r'$999K');
      expect(Money.of(999500).compact, r'$1M');
      expect(Money.of(2500000).compact, r'$2.5M');
    });

    test('a short form is never longer than its unit allows', () {
      final random = Random(1);
      for (var i = 0; i < 20000; i++) {
        final money = Money(random.nextInt(1 << 32) ~/ pow(10, random.nextInt(8)));
        final digits = RegExp(r'[\d.]+').firstMatch(money.compact)![0]!;
        expect(double.parse(digits), lessThan(1000), reason: '${money.minor} ${money.compact}');
        if (money.compact.endsWith('K')) expect(double.parse(digits), lessThan(100));
      }
    });
  });
}
