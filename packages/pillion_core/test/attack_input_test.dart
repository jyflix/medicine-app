import 'dart:convert';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'permissions_test.dart' show everyRequest;
import 'support.dart';

/// Marks that show nothing by themselves: a bell, a line that runs backwards, a space without
/// a width. They come along with pasted text, or somebody hides something behind them.
final _unseen = RegExp(r'[\x00-\x09\x0B-\x1F\x7F-\x9F\u200B\u202A-\u202E\u2060-\u2069\uFEFF]');

/// A valid request for every command that takes text, with who sends it.
Future<Map<String, (String, Json)>> _everyText(World w) async {
  final all = await everyRequest(w);
  w
    ..addProduct('soap', price: 60, mrp: 70, stock: 50)
    ..addProduct('syrup', price: 90, mrp: 99, stock: 50, needsRx: true);
  Future<String> at(OrderStatus status) async =>
      (await w.orderAt(status, of: w.draft({'soap': 1}), rider: 'ride2')).id;
  final done = await at(OrderStatus.delivered);
  return {
    ...all,
    'placeOrder': ('cust', {...w.draft({'soap': 1}).toJson(), 'note': 'Ring twice'}),
    'cancelOrder': ('shop1', {'id': await at(OrderStatus.placed), 'reason': 'We ran out'}),
    'failDelivery': ('ride2', {'id': await at(OrderStatus.pickedUp), 'reason': 'Nobody home'}),
    'setShopNote': ('shop1', {'id': done, 'note': 'Keep it cool'}),
    'rateOrder': ('cust', {'id': done, 'shopStars': 5, 'riderStars': 5, 'comment': 'Quick'}),
    'reviewProduct': ('cust', {'id': 'soap', 'stars': 5, 'text': 'Smells nice'}),
    'updateVehicle': ('ride1', {'vehicle': 'scooter', 'plate': 'KA 01', 'licenceNo': 'DL 7'}),
    'counterSale': (
      'shop1',
      {
        'items': [
          {'productId': 'syrup', 'qty': 1},
        ],
        'method': 'cash',
        'rxChecked': true,
        'customerName': 'Dev Rao',
        'customerPhone': '98450 12345',
        'doctorName': 'Dr. Mehta',
      },
    ),
  };
}

/// Every text in [value] with the name of its field, such as `address.line1`.
Iterable<(String, String)> _textsIn(Object? value, [String at = '']) sync* {
  switch (value) {
    case final String text:
      yield (at, text);
    case final Json map:
      for (final MapEntry(:key, :value) in map.entries) {
        yield* _textsIn(value, at.isEmpty ? key : '$at.$key');
      }
    case final List<Object?> list:
      for (final item in list) {
        yield* _textsIn(item, at);
      }
  }
}

/// Copies of [args] with one of its texts replaced by what [change] makes of it.
Iterable<(String, Json)> _retyped(Json args, String Function(String text) change) sync* {
  for (final MapEntry(:key, :value) in args.entries) {
    switch (value) {
      case final String text:
        yield (key, {...args, key: change(text)});
      case [final String first, ...]:
        yield (
          key,
          {
            ...args,
            key: [change(first)],
          },
        );
      case final Json inner:
        for (final (name, next) in _retyped(inner, change)) {
          yield ('$key.$name', {...args, key: next});
        }
    }
  }
}

void main() {
  late World w;
  setUp(() => w = World());

  /// Runs a request, hands over what it left behind and takes it back again. Gives the code it
  /// was refused with, or null.
  String? tried(String user, String method, Json args, [void Function()? look]) {
    try {
      w.engine.transact(() {
        w.engine.run(user, method, args);
        look?.call();
        throw const AppFault('taken back', '');
      });
    } on AppFault catch (f) {
      return f.code == 'taken back' ? null : f.code;
    }
  }

  group('a request', () {
    test('cannot add up to fewer than nothing', () async {
      const most = 0x7fffffffffffffff;
      final twice = [
        for (var i = 0; i < 2; i++) {'productId': 'para', 'qty': most},
      ];
      final plan = RefillPlan(
        id: '',
        userId: '',
        title: 'Monthly',
        items: const [],
        nextOn: w.time,
        createdAt: w.time,
      ).toJson();
      expect(tried('cust', 'saveRefill', {...plan, 'items': twice}), 'too-many');
      final rx = await w.prescription(approve: null);
      expect(
        tried('shop1', 'reviewPrescription', {'id': rx, 'approve': true, 'suggested': twice}),
        'too-many',
      );
    });

    test('that is refused is not sent back in full', () {
      final draft = w.draft({'para': 1}).toJson();
      for (final bad in ['X' * 100000, '\u202E\u0000']) {
        for (final field in ['couponCode', 'payMethod']) {
          try {
            w.engine.run('cust', 'placeOrder', {...draft, field: bad});
            fail('Expected a refusal');
          } on AppFault catch (f) {
            expect(f.message.length, lessThan(300), reason: field);
            expect(_unseen.hasMatch(f.message), isFalse, reason: '$field: ${jsonEncode(f.message)}');
          }
        }
      }
    });
  });

  group('text', () {
    test('is kept without the marks that nobody can see', () async {
      final kept = <String>{};
      for (final MapEntry(key: method, value: (user, args)) in (await _everyText(w)).entries) {
        for (final (field, typed) in _retyped(args, (text) => '\u202E$text\u200B\u0007')) {
          tried(user, method, typed, () {
            for (final (at, text) in _textsIn(w.db.toJson())) {
              if (_unseen.hasMatch(text)) kept.add('$method $field, in $at');
            }
          });
        }
      }
      expect(kept, isEmpty);
    });
  });
}
