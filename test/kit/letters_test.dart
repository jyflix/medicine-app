import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/theme/letters.dart';

void main() {
  Letters of(double phone, double choice) => Letters.of(TextScaler.linear(phone), choice);

  test('Without a choice the letters are as in the design', () {
    final normal = of(1, 1);
    for (final size in [11.5, 14.0, 16.0, 26.0, 42.0]) {
      expect(normal.scale(size), size);
    }
  });

  test('What is read follows the whole choice, and headings follow only a part of it', () {
    final largest = of(1, Letters.choices.last.$1);
    expect(largest.scale(14), closeTo(14 * 1.3, 0.01));
    expect(largest.scale(16), closeTo(16 * 1.3, 0.01));
    expect(largest.scale(26) / 26, lessThan(1.22));
    expect(largest.scale(42) / 42, lessThan(1.12));
  });

  test('Small keeps the smallest letters readable', () {
    final small = of(1, Letters.choices.first.$1);
    expect(small.scale(16), closeTo(16 * 0.92, 0.01));
    expect(small.scale(11.5), greaterThan(11));
  });

  test('A larger letter never ends up below a smaller one', () {
    for (final factor in [0.88, 0.92, 1.0, 1.1, 1.3, 1.4, 1.6]) {
      final letters = Letters(factor);
      for (var size = 8.0; size < 80; size += 0.5) {
        expect(
          letters.scale(size + 0.5),
          greaterThan(letters.scale(size)),
          reason: '$factor, $size',
        );
      }
    }
  });

  test('The choice and the phone together stay within what the pages have room for', () {
    expect(of(1.3, 1.3).factor, 1.4, reason: 'the choice goes no further than this');
    expect(of(1.5, 1.3).factor, 1.5, reason: 'the phone was already set larger');
    expect(of(1.5, 0.92).factor, closeTo(1.38, 0.001));
    expect(of(3, 1).factor, 1.6);
    expect(of(0.8, 0.92).factor, 0.88);
  });

  test('A choice that an older version saved becomes the nearest one there is now', () {
    expect(of(1, 1.5).factor, 1.3);
    expect(of(1, 0.85).factor, 0.92);
  });
}
