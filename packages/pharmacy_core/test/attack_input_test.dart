import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'permissions_test.dart' show everyRequest;
import 'support.dart';

/// Broken requests, text that is not what it looks like, and people who do more of something
/// than anybody ever would. One engine serves the whole shop, one command at a time, so a slow
/// command or a list without an end is everybody's problem.

/// Marks that show nothing by themselves: a bell, a line that runs backwards, a space without
/// a width. They come along with pasted text, or somebody hides something behind them.
final _unseen = RegExp(r'[\x00-\x09\x0B-\x1F\x7F-\x9F\u200B\u202A-\u202E\u2060-\u2069\uFEFF]');

/// A request that works for every command there is, with who sends it.
Future<Map<String, (String, Json)>> _everyCommand(World w) async {
  final others = await everyRequest(w);
  w
    ..addProduct('soap', price: 60, mrp: 70, stock: 50)
    ..addProduct('cream', price: 80, mrp: 90, stock: 50)
    ..addProduct('syrup', price: 90, mrp: 99, stock: 50, needsRx: true);
  Future<String> at(OrderStatus status, {String? rider = 'ride2'}) async =>
      (await w.orderAt(status, of: w.draft({'soap': 1, 'cream': 1}), rider: rider)).id;
  final rx = await w.prescription(of: 'syrup'), spareRx = await w.prescription();
  final placed = (await w.orderAt(OrderStatus.placed, of: w.draft({'syrup': 1}, rx: rx))).id;
  final done = await at(OrderStatus.delivered);
  final accepted = await at(OrderStatus.accepted, rider: null);
  final filled = await at(OrderStatus.accepted, rider: null);
  for (final id in ['soap', 'cream']) {
    await w.as('shop1').setLinePacked(filled, id, true);
  }
  w.addProduct('lotion', price: 50, mrp: 60, stock: 50);
  final asked = await at(OrderStatus.accepted, rider: null);
  await w.as('shop1').offerInstead(asked, 'soap', 'lotion', 1);
  w.addProduct('spray', price: 80, mrp: 90, stock: 1);
  final held = (await w.orderAt(OrderStatus.accepted, of: w.draft({'spray': 1}), rider: null)).id;
  final fresh = StockBatch(batchNo: 'B2', expiry: DateTime(2027, 9), qty: 1);
  await w.as('shop1').addStock('spray', fresh);
  await w.as('shop1').recallBatch('spray', 'B1', 'Wrong label');
  final returned = await at(OrderStatus.returned);
  final packed = await at(OrderStatus.packed);
  final onTheWay = await at(OrderStatus.pickedUp);
  final atTheDoor = await at(OrderStatus.arrived);
  final now = w.time.millisecondsSinceEpoch;
  return {
    ...others,
    'placeOrder': (
      'cust',
      {
        ...w.draft({'soap': 1}).toJson(),
        'note': 'Ring twice',
      },
    ),
    'cancelOrder': ('shop1', {'id': placed, 'reason': 'We ran out'}),
    'swapPrescription': ('cust', {'id': placed, 'prescriptionId': spareRx}),
    'rateOrder': ('cust', {'id': done, 'shopStars': 5, 'riderStars': 5, 'comment': 'Quick'}),
    'reviewProduct': ('cust', {'id': 'soap', 'stars': 5, 'text': 'Smells nice'}),
    'addTestMoney': ('cust', {'amount': 10000}),
    'acceptOrder': ('shop1', {'id': placed}),
    'setLinePacked': ('shop1', {'id': accepted, 'productId': 'soap', 'packed': true}),
    'dropLine': ('shop1', {'id': accepted, 'productId': 'soap'}),
    'offerInstead': (
      'shop1',
      {'id': accepted, 'productId': 'soap', 'insteadId': 'lotion', 'qty': 1},
    ),
    'answerOffer': ('cust', {'id': asked, 'yes': true}),
    'swapBatch': ('shop1', {'id': held, 'productId': 'spray'}),
    'packOrder': ('shop1', {'id': filled}),
    'reopenBag': ('shop1', {'id': packed}),
    'bagIsBack': (
      'shop1',
      {
        'id': returned,
        'waste': const ['soap'],
      },
    ),
    'assignRider': ('shop1', {'id': accepted, 'riderId': 'ride1'}),
    'markPaid': ('shop1', {'id': atTheDoor, 'method': 'upi'}),
    'setShopNote': ('shop1', {'id': done, 'note': 'Keep it cool'}),
    'counterSale': (
      'shop1',
      {
        'items': [
          {'productId': 'syrup', 'qty': 1},
        ],
        'method': 'cash',
        'rxChecked': true,
        'customerId': '',
        'patientId': '',
        'customerName': 'Dev Rao',
        'customerPhone': '55501 12345',
        'doctorName': 'Dr. Mehta',
      },
    ),
    'phoneOrder': (
      'shop1',
      {
        'items': [
          {'productId': 'syrup', 'qty': 1},
        ],
        'payMethod': 'cash',
        'slot': w.express.toJson(),
        'customerId': 'cust',
        'addressId': '',
        'address': w.db.get(Col.addresses, 'home').toJson(),
        'rxChecked': true,
        'patientName': 'Dev Rao',
        'doctorName': 'Dr. Mehta',
        'note': 'Ring twice',
        'packed': false,
      },
    ),
    'addressesOf': ('shop1', {'customerId': 'cust'}),
    'pastOrders': ('shop1', {'from': now - 86400000, 'to': now, 'onlyRx': false}),
    'setOnline': ('ride1', {'online': false}),
    'updateVehicle': ('ride1', {'vehicle': 'scooter', 'plate': 'KA 01', 'licenceNo': 'DL 7'}),
    'takeJob': ('ride1', {'id': accepted}),
    'passJob': ('ride2', {'id': packed}),
    'atCounter': ('ride2', const {}),
    'pickUp': ('ride2', {'id': packed, 'code': w.order(packed).pickupCode}),
    'moveRider': (
      'ride2',
      {
        'at': {'lat': 12.975, 'lng': 77.642},
        'heading': 90.0,
      },
    ),
    'arrive': ('ride2', {'id': onTheWay}),
    'deliver': (
      'ride2',
      {'id': atTheDoor, 'code': w.order(atTheDoor).deliveryCode, 'paidBy': 'cash'},
    ),
    'failDelivery': ('ride2', {'id': onTheWay, 'reason': 'Nobody home'}),
  };
}

/// Every text in [value] with the name of its field, such as `addresses.line1`.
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

/// What a broken app sends, or somebody who tries things out.
final _nonsense = <Object?>[
  null,
  false,
  -1,
  0,
  1440,
  0x7fffffffffffffff,
  -0x8000000000000000,
  253402300800000,
  0.5,
  double.infinity,
  '',
  '\n',
  '\u0000',
  '\u202Eabc',
  '\uD800',
  '😀',
  '1e999',
  '../x',
  '__proto__',
  '<script>alert(1)</script>',
  'x' * 100000,
  <Object?>[],
  <Object?>[null],
  List<Object?>.filled(3000, 'a'),
  <String, Object?>{},
];

/// [value] with something in it changed, left out or replaced by [_nonsense].
Object? _spoil(Random r, Object? value) {
  if (value is Json && value.isNotEmpty && r.nextInt(10) > 0) {
    final key = value.keys.elementAt(r.nextInt(value.length));
    if (r.nextInt(8) == 0) return {...value}..remove(key);
    return {...value, key: _spoil(r, value[key])};
  }
  if (value is List<Object?> && value.isNotEmpty && r.nextInt(3) > 0) {
    final at = r.nextInt(value.length);
    return [...value]..[at] = _spoil(r, value[at]);
  }
  final bent = switch (value) {
    final int n => [n + 1, n - 1, -n, n * 1000, n.toDouble(), '$n'],
    final String s => [
      '$s\u0000',
      '\u202E$s',
      s.toUpperCase(),
      s + s,
      '$s\uD83D',
      ' $s ',
      [s],
    ],
    final List<Object?> all => [
      [...all, ...all],
      [...all, null],
      [for (var i = 0; i < 200; i++) ...all],
    ],
    _ => _nonsense,
  };
  final choices = r.nextInt(3) == 0 ? bent : _nonsense;
  return choices[r.nextInt(choices.length)];
}

/// The quickest of a few runs in microseconds, so that a busy computer matters less.
int _quickest(void Function() work, {int runs = 7}) {
  var best = 1 << 40;
  for (var i = 0; i < runs; i++) {
    final watch = Stopwatch()..start();
    work();
    best = min(best, watch.elapsedMicroseconds);
  }
  return best;
}

void main() {
  late World w;
  setUp(() => w = World(testMoney: true));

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

  Reminder reminder({required DateTime startsOn, String patientId = ''}) => Reminder(
    id: '',
    userId: '',
    patientId: patientId,
    medicine: 'Thyroxine',
    times: const [480],
    startsOn: startsOn,
    createdAt: w.time,
  );

  RefillPlan plan() => RefillPlan(
    id: '',
    userId: '',
    title: 'Monthly',
    items: const [CartItem(productId: 'para', qty: 1)],
    nextOn: w.time,
    createdAt: w.time,
  );

  group('a request', () {
    test('of any shape is refused in one piece or leaves sound records behind', () async {
      final commands = await _everyCommand(w);
      expect(commands.keys.toSet(), w.engine.permissions.keys.toSet());
      List<Entity> rows() => [for (final col in Col.values) ...w.db.all<Entity>(col)];
      String rest() => jsonEncode([w.db.counters, w.engine.vault]);

      final before = rows(), restBefore = rest();
      final known = Set<Entity>.identity()..addAll(before);
      final r = Random(20);
      var accepted = 0;
      commands.forEach((method, request) {
        final (user, args) = request;
        expect(tried(user, method, args), isNull, reason: '$method as it should be');
        for (var i = 0; i < 100; i++) {
          final spoiled = switch (_spoil(r, args)) {
            final Json map => map,
            final other => {'id': other},
          };
          // Anything but a clear refusal comes out here and fails the test.
          final code = tried(user, method, spoiled, () {
            for (final col in Col.values) {
              for (final row in w.db.all<Entity>(col).where((row) => !known.contains(row))) {
                final text = jsonEncode(row.toJson());
                final again = col.read(asJson(jsonDecode(text)));
                expect(jsonEncode(again.toJson()), text, reason: '$method left a broken record');
                for (final u in w.db.all(Col.users)) {
                  jsonEncode(seenBy(u, col, row)?.toJson());
                }
              }
            }
          });
          if (code == null) accepted++;
          final after = rows();
          final isSame =
              after.length == before.length &&
              Iterable<int>.generate(after.length).every((i) => identical(after[i], before[i]));
          expect(isSame && rest() == restBefore, isTrue, reason: '$method left a trace');
        }
      });
      expect(accepted, greaterThan(500), reason: 'Otherwise this checks refusals only');
    });

    test('cannot add up to fewer than nothing', () async {
      const most = 0x7fffffffffffffff;
      final twice = [
        for (var i = 0; i < 2; i++) {'productId': 'para', 'qty': most},
      ];
      expect(tried('cust', 'saveRefill', {...plan().toJson(), 'items': twice}), 'too-many');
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
            expect(_unseen.hasMatch(f.message), isFalse, reason: jsonEncode([field, f.message]));
          }
        }
      }
    });

    test('for hundreds of different things is refused', () async {
      for (var i = 0; i < 400; i++) {
        w.addProduct('p$i', price: 10, mrp: 12, stock: 50);
      }
      final rx = await w.prescription(approve: null);
      final asks = <String, (String, Json) Function(List<Json> items)>{
        'placeOrder': (items) => ('cust', {...w.draft({}).toJson(), 'items': items}),
        'saveRefill': (items) => ('cust', {...plan().toJson(), 'items': items}),
        'reviewPrescription': (items) => ('shop1', {'id': rx, 'approve': true, 'suggested': items}),
        'reviewPrescription, found': (items) => (
          'shop1',
          {
            'id': rx,
            'approve': true,
            'found': {for (final i in items) i.str('productId'): true},
          },
        ),
        'reviewPrescription, directions': (items) => (
          'shop1',
          {
            'id': rx,
            'approve': true,
            'directions': {
              for (final i in items) i.str('productId'): {'morning': 1},
            },
          },
        ),
        'counterSale': (items) => ('shop1', {'items': items, 'method': 'cash'}),
        'phoneOrder': (items) => (
          'shop1',
          {
            'items': items,
            'payMethod': 'cash',
            'slot': w.express.toJson(),
            'address': w.db.get(Col.addresses, 'home').toJson(),
          },
        ),
      };
      String? codeFor(String method, int size) {
        final (user, args) = asks[method]!([
          for (var i = 0; i < size; i++) {'productId': 'p$i', 'qty': 1},
        ]);
        return tried(user, method.split(',').first, args);
      }

      for (final method in asks.keys) {
        expect(codeFor(method, maxProducts), isNull, reason: '$method for a big family');
        expect(codeFor(method, maxProducts + 1), 'too-many', reason: method);
        expect(codeFor(method, 400), 'too-many', reason: '$method compares each with all others');
      }
    });

    test('that is far too long takes no more work than reading it', () async {
      final slow = <String>{};
      final commands = await _everyCommand(w);
      for (final text in ['😀' * 60000, 'word ' * 50000]) {
        var suspects = [
          for (final MapEntry(key: method, value: (user, args)) in commands.entries)
            for (final (field, typed) in _retyped(args, (_) => text))
              // Passwords are hard work on purpose, and the server counts how often people try.
              if (!const {'password', 'current'}.contains(field))
                ('$method $field', () => tried(user, method, typed)),
        ];
        // Hashing looks at every letter too, and slows down with everything else when the
        // computer is busy. What seems slow gets more chances, each a little later.
        final bytes = utf8.encode(text);
        for (var round = 0; round < 20 && suspects.isNotEmpty; round++) {
          if (round > 1) await Future<void>.delayed(const Duration(milliseconds: 100));
          final limit = _quickest(() => sha256.convert(bytes)) * 2 + 3000;
          suspects = [
            for (final suspect in suspects)
              if (_quickest(suspect.$2, runs: round == 0 ? 1 : 3) > limit) suspect,
          ];
        }
        slow.addAll(suspects.map((s) => s.$1));
      }
      expect(slow, isEmpty);
    });
  });

  group('text', () {
    test('is kept without the marks that nobody can see', () async {
      final kept = <String>{};
      for (final MapEntry(key: method, value: (user, args)) in (await _everyCommand(w)).entries) {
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

    test('of nothing but such marks counts as empty', () async {
      final passed = <String>[];
      for (final MapEntry(key: method, value: (user, args)) in (await _everyCommand(w)).entries) {
        final needed = {
          for (final (field, blank) in _retyped(args, (_) => ' '))
            if (tried(user, method, blank) != null) field,
        };
        for (final (field, unseen) in _retyped(args, (_) => '\u200B\u2060')) {
          if (needed.contains(field) && tried(user, method, unseen) == null) {
            passed.add('$method $field');
          }
        }
      }
      expect(passed, isEmpty);
    });

    test('keeps what belongs to a script, an emoji or a list', () async {
      // The joiners shape letters in Indian scripts and hold a family of emoji together.
      const words = 'ರಾಜ್\u200Cಕುಮಾರ್ ന്\u200D 👨‍👩‍👧 ❤️ é\n- first\n- second';
      final cust = w.as('cust');
      final chat = await cust.openTicket(subject: 'Hello', text: words);
      expect(w.db.get(Col.threads, chat.id).messages.single.text, words);
      final saved = await cust.saveReminder(reminder(startsOn: w.time).copyWith(note: words));
      expect(saved.note, words);
    });

    test('may be as long in Kannada as the form allows', () async {
      // 89 characters for whoever types this and for the form, which stops at 120. For the
      // computer they are 130.
      const landmark =
          'ಶ್ರೀ ರಾಘವೇಂದ್ರ ಸ್ವಾಮಿ ಮಠದ ಹಿಂಭಾಗದಲ್ಲಿ, ಹಳೆಯ ಅಂಚೆ ಕಚೇರಿಯ ಎದುರು, ಮೂರನೇ ಅಡ್ಡರಸ್ತೆ, '
          'ಎರಡನೇ ಮಹಡಿ, ನೀಲಿ ಬಣ್ಣದ ಗೇಟ್, ಗಂಟೆ ಎರಡು ಬಾರಿ ಬಾರಿಸಿ';
      final home = w.db.get(Col.addresses, 'home').toJson();
      expect(tried('cust', 'saveAddress', {...home, 'landmark': landmark}), isNull);
      // Thousands of accents on one letter are one character too, but not one anybody needs.
      expect(tried('cust', 'saveAddress', {...home, 'landmark': 'e${'\u0301' * 5000}'}), isNotNull);
    });

    test('of a name or a title stays on one line, and a note keeps its lines', () async {
      // Sixty lines in a name would fill the screen of the pharmacist.
      const fields = <String, ({List<String> one, List<String> more})>{
        'saveAddress': (one: ['recipient', 'line1', 'city'], more: []),
        'savePatient': (one: ['name'], more: []),
        'addPrescription': (one: ['patientName', 'doctorName'], more: ['note']),
        'reviewPrescription': (one: ['doctorName', 'doctorAddress'], more: ['note']),
        'saveReminder': (one: ['medicine'], more: ['note']),
        'openTicket': (one: ['subject'], more: ['text']),
        'sendMessage': (one: [], more: ['text']),
        'placeOrder': (one: [], more: ['note']),
        'setShopNote': (one: [], more: ['note']),
        'rateOrder': (one: [], more: ['comment']),
        'reviewProduct': (one: [], more: ['text']),
        'report': (one: [], more: ['text']),
        'counterSale': (one: ['customerName', 'doctorName', 'doctorAddress'], more: []),
        'phoneOrder': (one: ['patientName', 'doctorName'], more: ['note']),
        'saveProduct': (one: ['name', 'pack'], more: ['about', 'howToUse', 'storage']),
        'saveSettings': (one: ['name'], more: ['tagline', 'addressLine']),
        'saveCoupon': (one: ['title'], more: ['details']),
        'savePromo': (one: ['title'], more: ['body']),
        'broadcast': (one: ['title'], more: ['body']),
      };
      final commands = await _everyCommand(w);
      fields.forEach((method, names) {
        final (user, args) = commands[method]!;
        for (final (field, kept) in [
          for (final field in names.one) (field, 'Two lines'),
          for (final field in names.more) (field, 'Two\n\nlines'),
        ]) {
          final code = tried(user, method, {...args, field: ' Two\r\n \n\n\nlines\n'}, () {
            final texts = {for (final (_, text) in _textsIn(w.db.toJson())) text};
            expect(texts, contains(kept), reason: '$method $field');
          });
          expect(code, isNull, reason: '$method $field');
        }
      });
    });

    test('of a coupon code works however it was pasted', () async {
      w.addCoupon('SAVE20', CouponKind.flat, value: 2000);
      await w.as('cust').placeOrder(w.draft({'para': 1}, coupon: 'SAVE20\u200B'));
      expect(w.db.all(Col.orders).single.bill.couponCode, 'SAVE20');
    });
  });

  test('one account does not fill the audit trail with its names', () async {
    final cust = w.as('cust');
    for (var i = 0; i < 200; i++) {
      final name = 'Asha ${String.fromCharCodes([97 + i ~/ 26, 97 + i % 26])}';
      try {
        await cust.updateProfile(name: name);
      } on AppFault catch (fault) {
        expect(fault.code, 'too-many');
        break;
      }
    }
    expect(w.db.all(Col.audit).length, lessThan(100));
  });

  test('a rider’s phone that lost its position does not change when they arrive', () async {
    final o = await w.orderAt(OrderStatus.pickedUp);
    // What many phones say when they do not know where they are.
    await w.as('ride1').moveRider(const GeoPoint(0, 0));
    final late = w.order(o.id).eta!.difference(w.time);
    expect(late.inHours, lessThan(3), reason: 'The customer reads ${w.order(o.id).eta}');
  });

  group('the shop’s list of news', () {
    test('forgets a prescription that its owner deleted', () async {
      final cust = w.as('cust');
      final rx = await cust.addPrescription(patientName: 'Asha', photos: ['photo-1']);
      expect(w.notices('shop1').single.route, Paths.shopPrescription(rx.id));
      await cust.deletePrescription(rx.id);
      expect(w.notices('shop1'), isEmpty, reason: 'It leads to something that is gone');
    });

    test('is not pushed out by one customer who changes their mind', () async {
      w.addProduct('syrup', price: 90, mrp: 99, stock: 5, needsRx: true);
      final a = await w.prescription(), b = await w.prescription();
      final o = await w.orderAt(OrderStatus.placed, of: w.draft({'syrup': 1}, rx: a));
      await w.as('other').addPrescription(patientName: 'Dev', photos: ['photo-2']);
      final theirs = w.notices('shop1').last;
      for (var i = 0; i < 120; i++) {
        w.time = w.time.add(const Duration(seconds: 1));
        await w.as('cust').swapPrescription(o.id, i.isEven ? b : a);
      }
      w.engine.tick();
      expect([for (final n in w.notices('shop1')) n.id], contains(theirs.id));
    });

    test('says once that an order waits, also when very many do', () async {
      final o = await w.orderAt(OrderStatus.placed);
      for (var i = 0; i < 130; i++) {
        w.db.put(Col.orders, o.copyWith(id: 'ord_$i', number: 'P-${2000 + i}'));
      }
      final said = <String, int>{};
      final listening = w.engine.changes.listen((touched) {
        for (final id in touched[Col.notices] ?? const <String>{}) {
          final n = w.db.find(Col.notices, id);
          if (n?.userId == 'shop1') said.update(n!.title, (times) => times + 1, ifAbsent: () => 1);
        }
      });
      for (var i = 0; i < 10; i++) {
        w.time = w.time.add(const Duration(minutes: 1));
        w.engine.tick();
      }
      await listening.cancel();
      expect(said, isNotEmpty);
      expect(said.values.reduce(max), 1, reason: 'Phones ring for each of them');
    });
  });

  group('in a big shop', () {
    test('a message takes no longer because other people have news', () async {
      final chat = await w.as('cust').openTicket(subject: 'Hello', text: 'Hello');
      int send() => _quickest(() => tried('cust', 'sendMessage', {'id': chat.id, 'text': 'Hi'}));
      send();
      final alone = send();
      for (var i = 0; i < 200000; i++) {
        w.db.put(
          Col.notices,
          Notice(
            id: 'n$i',
            userId: 'u${i % 4000}',
            kind: NoticeKind.order,
            title: 'Order P-$i delivered',
            route: Paths.customerOrder('o$i'),
            at: w.time,
          ),
        );
      }
      expect(send(), lessThan(alone * 10 + 3000), reason: 'In µs, and $alone without them');
    });

    test('undoing a dose takes no longer because other people take theirs', () {
      final day = DateTime(w.time.year, w.time.month, w.time.day);
      w.db.put(Col.reminders, reminder(startsOn: day).copyWith(id: 'mine', userId: 'cust'));
      int markAndUndo() => _quickest(() {
        for (final state in ['taken', null]) {
          w.engine.run('cust', 'logDose', {
            'id': 'mine',
            'dueAt': day.millisecondsSinceEpoch,
            'state': state,
          });
        }
      });
      markAndUndo();
      final alone = markAndUndo();
      for (var i = 0; i < 300000; i++) {
        w.db.put(
          Col.doses,
          DoseLog(
            id: 'd$i',
            userId: 'u${i % 1000}',
            reminderId: 'r${i % 1000}',
            dueAt: day,
            state: DoseState.taken,
            at: day,
          ),
        );
      }
      expect(markAndUndo(), lessThan(alone * 10 + 3000), reason: 'In µs, and $alone without them');
    });

    test('leaving out what belongs to others takes no more than a look at the owner', () async {
      const count = 60000;
      final day = w.time;
      final home = w.db.get(Col.addresses, 'home');
      final makers = <Col<Entity>, Entity Function(String id)>{
        Col.addresses: (id) => home.copyWith(id: id, userId: 'somebody'),
        Col.reminders: (id) => reminder(startsOn: day).copyWith(id: id, userId: 'somebody'),
        Col.doses: (id) => DoseLog(
          id: id,
          userId: 'somebody',
          reminderId: 'r',
          dueAt: day,
          state: DoseState.taken,
          at: day,
        ),
        Col.refills: (id) => plan().copyWith(id: id, userId: 'somebody'),
        Col.notices: (id) =>
            Notice(id: id, userId: 'somebody', kind: NoticeKind.order, title: 'Hello', at: day),
        Col.ledger: (id) => LedgerEntry(
          id: id,
          userId: 'somebody',
          kind: LedgerKind.points,
          amount: 1,
          title: 'Hello',
          at: day,
        ),
      };
      final me = w.user('other');
      final rows = makers.map(
        (col, make) => MapEntry(col, [for (var i = 0; i < count; i++) make('x$i')]),
      );
      final took = <Col<Entity>, int>{};
      // Everybody's phone and every change goes through this, for each record of the shop.
      bool isQuick() => took.values.every((time) => time < took[Col.ledger]! * 5 + 500);
      // On a busy computer one of them can be slow by chance.
      for (var round = 0; round < 20 && (round == 0 || !isQuick()); round++) {
        if (round > 0) await Future<void>.delayed(const Duration(milliseconds: 100));
        rows.forEach((col, rows) {
          took[col] = _quickest(() {
            for (final row in rows) {
              if (seenBy(me, col, row) != null) fail('That is private');
            }
          });
        });
      }
      expect(isQuick(), isTrue, reason: 'In µs: $took');
    });

    test('taking somebody off the family looks through the doses once', () async {
      final cust = w.as('cust');
      for (final name in ['Kavya', 'Dev']) {
        await cust.savePatient(Patient(id: '', name: name, relation: 'Child'));
      }
      final [kavya, dev] = w.user('cust').patients;
      for (var i = 0; i < 41; i++) {
        final whose = i == 0 ? kavya.id : dev.id;
        await cust.saveReminder(reminder(startsOn: w.time, patientId: whose));
      }
      for (var i = 0; i < 200000; i++) {
        w.db.put(
          Col.doses,
          DoseLog(
            id: 'd$i',
            userId: 'somebody',
            reminderId: 'r',
            dueAt: w.time,
            state: DoseState.taken,
            at: w.time,
          ),
        );
      }
      int without(String id) =>
          _quickest(() => tried('cust', 'deletePatient', {'id': id}), runs: 4);
      final one = without(kavya.id);
      expect(without(dev.id), lessThan(one * 8 + 2000), reason: 'In µs, and $one for one reminder');
    });
  });
}
