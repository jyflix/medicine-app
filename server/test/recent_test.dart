import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/src/recent.dart';
import 'package:test/test.dart';

void main() {
  Place order(int id) => (Col.orders, '$id');

  test('knows what changed after a change, each record once', () {
    final recent = Recent(7)
      ..add(order(1), 8)
      ..add(order(2), 8)
      ..add((Col.products, '1'), 9)
      ..add(order(1), 10);
    expect(recent.after(7), [order(2), (Col.products, '1'), order(1)]);
    expect(recent.after(8), [(Col.products, '1'), order(1)]);
    expect(recent.after(9), [order(1)]);
    expect(recent.after(10), isEmpty);
  });

  test('does not claim to know what was before it began', () {
    final recent = Recent(7)..add(order(1), 8);
    expect(recent.after(6), isNull);
    expect(recent.after(7), hasLength(1));
  });

  test('forgets the oldest when there are too many, and says so', () {
    final recent = Recent(0, most: 8);
    for (var i = 1; i <= 8; i++) {
      recent.add(order(i), i);
    }
    expect(recent.after(0), hasLength(8));

    // One more is one too many, so a quarter goes.
    recent.add(order(9), 9);
    expect(recent.after(2), isNull);
    expect(recent.after(3), [for (var i = 4; i <= 9; i++) order(i)]);

    // One change to very many records at once.
    for (var i = 0; i < 100; i++) {
      recent.add(order(i), 10);
    }
    expect(recent.after(9), isNull);
    expect(recent.after(10), isEmpty);
  });

  test('never leaves anything out without saying so', () {
    final random = Random(3);
    for (var round = 0; round < 50; round++) {
      final recent = Recent(0, most: 1 + random.nextInt(20));
      final all = <Place, int>{};
      for (var seq = 1; seq <= 60; seq++) {
        for (var n = random.nextInt(6); n > 0; n--) {
          final place = order(random.nextInt(25));
          recent.add(place, seq);
          all[place] = seq;
        }
        for (var from = 0; from <= seq; from++) {
          final right = {
            for (final e in all.entries)
              if (e.value > from) e.key,
          };
          expect(recent.after(from), anyOf(isNull, right));
        }
        expect(recent.after(seq), isEmpty);
      }
    }
  });
}
