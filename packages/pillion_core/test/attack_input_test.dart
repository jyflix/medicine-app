import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:pillion_core/pillion_core.dart';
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
  final rx = await w.prescription(), spareRx = await w.prescription();
  final placed = (await w.orderAt(OrderStatus.placed, of: w.draft({'syrup': 1}, rx: rx))).id;
  final done = await at(OrderStatus.delivered);
  final accepted = await at(OrderStatus.accepted, rider: null);
  final filled = await at(OrderStatus.accepted, rider: null);
  for (final id in ['soap', 'cream']) {
    await w.as('shop1').setLinePacked(filled, id, true);
  }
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
    'packOrder': ('shop1', {'id': filled}),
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
        'customerName': 'Dev Rao',
        'customerPhone': '98450 12345',
        'doctorName': 'Dr. Mehta',
      },
    ),
    'pastOrders': ('shop1', {'from': now - 86400000, 'to': now, 'onlyRx': false}),
    'setOnline': ('ride1', {'online': false}),
    'updateVehicle': ('ride1', {'vehicle': 'scooter', 'plate': 'KA 01', 'licenceNo': 'DL 7'}),
    'takeJob': ('ride1', {'id': accepted}),
    'passJob': ('ride2', {'id': packed}),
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

/// How often [act] works until it is refused as too much, and [most] if it never is.
Future<int> _howOften(int most, Future<void> Function(int i) act) async {
  for (var i = 0; i < most; i++) {
    try {
      await act(i);
    } on AppFault catch (fault) {
      expect(fault.code, 'too-many', reason: fault.message);
      return i;
    }
  }
  return most;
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
        'counterSale': (items) => ('shop1', {'items': items, 'method': 'cash'}),
      };
      String? codeFor(String method, int size) {
        final (user, args) = asks[method]!([
          for (var i = 0; i < size; i++) {'productId': 'p$i', 'qty': 1},
        ]);
        return tried(user, method, args);
      }

      for (final method in asks.keys) {
        expect(codeFor(method, 30), isNull, reason: '$method for a big family');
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
        // computer is busy. What seems slow gets four more chances, each a little later.
        final bytes = utf8.encode(text);
        for (var round = 0; round < 5; round++) {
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

    test('of an allergy warns in the spelling on the pack', () {
      bool warns(String allergy, String salt) => safetyNotes(
        [w.product('para').copyWith(id: 'x', salt: salt)],
        patients: [
          Patient(id: 'p', name: 'Asha', relation: 'Self', allergies: [allergy]),
        ],
      ).isNotEmpty;
      final wrong = [
        for (final (allergy, salt) in const [
          // The form offers "Penicillin" and "Sulfa". Packs in India say it with y and ph.
          ('Penicillin', 'Amoxycillin 500 mg'),
          ('Amoxycillin', 'Amoxicillin 500 mg'),
          ('Penicillins', 'Penicillin V 250 mg'),
          ('Sulfa', 'Sulphamethoxazole 400 mg + Trimethoprim 80 mg'),
          ('Sulpha drugs', 'Sulfadiazine 500 mg'),
          ('Pain killers', 'Diclofenac 50 mg'),
          ('Acetaminophen', 'Paracetamol 650 mg'),
          // Web pages and letters carry a hidden hyphen where a word may be broken.
          ('Peni\u00ADcillin', 'Penicillin V 250 mg'),
        ])
          if (!warns(allergy, salt)) 'silent about $allergy: $salt',
        // A sulphate has nothing to do with it, and a warning too many teaches people to skip them.
        for (final salt in const [
          'Zinc sulphate 20 mg',
          'Salbutamol sulfate 2 mg',
          'Glucosamine sulphate potassium chloride 750 mg',
        ])
          if (warns('Sulfa', salt)) 'false alarm about Sulfa: $salt',
      ];
      expect(wrong, isEmpty);
      final twice = safetyNotes([
        for (final salt in ['Amoxicillin 500 mg', 'Amoxycillin 250 mg'])
          w.product('para').copyWith(id: salt, name: salt, salt: salt),
      ]);
      expect(twice.map((n) => n.kind), [SafetyKind.sameIngredient]);
    });

    test('of a name or a title stays on one line', () async {
      const fields = {
        'saveAddress': ['recipient', 'line1', 'city'],
        'savePatient': ['name'],
        'addPrescription': ['patientName', 'doctorName'],
        'openTicket': ['subject'],
        'saveReminder': ['medicine'],
        'saveProduct': ['name', 'pack'],
        'counterSale': ['customerName'],
      };
      final commands = await _everyCommand(w);
      final broken = <String>{};
      fields.forEach((method, names) {
        final (user, args) = commands[method]!;
        for (final name in names) {
          tried(user, method, {...args, name: 'Asha\n\n\nRao'}, () {
            for (final (at, text) in _textsIn(w.db.toJson())) {
              if (text.contains('Asha\n')) broken.add('$method $name, in $at');
            }
          });
        }
      });
      expect(broken, isEmpty, reason: 'Sixty lines of it would fill the screen of the pharmacist');
    });

    test('of an email address signs its owner in however it was pasted', () async {
      // Copied from a contact, it comes in marks that say which way it runs.
      await w.as('cust').updateProfile(email: '\u202Aasha@example.com\u202C');
      expect(w.engine.signIn('asha@example.com', 'secret1').id, 'cust');
      expect(w.engine.signIn('\u202Aasha@example.com\u202C', 'secret1').id, 'cust');
      await w.refuses('taken', () => w.as('other').updateProfile(email: 'asha@example.com'));
    });

    test('of a coupon code works however it was pasted', () async {
      w.addCoupon('SAVE20', CouponKind.flat, value: 2000);
      await w.as('cust').placeOrder(w.draft({'para': 1}, coupon: 'SAVE20\u200B'));
      expect(w.db.all(Col.orders).single.bill.couponCode, 'SAVE20');
    });

    test('of an invite code works however it was pasted', () {
      final friend = w.engine.signUp(
        const SignUp(name: 'Dev Rao', phone: '9845012345', password: 'mango tree'),
      );
      final invited = w.engine.signUp(
        SignUp(
          name: 'Neha Shah',
          phone: '9845012346',
          password: 'mango tree',
          referralCode: '\u200B${friend.referralCode}',
        ),
      );
      expect(invited.referredBy, friend.id);
    });

    test('of two phone numbers does not become one that nobody can call', () {
      final home = w.db.get(Col.addresses, 'home').toJson();
      for (final typed in ['98765 43210 / 12', '98765 43210, 98123', '98765 43210; 4321']) {
        expect(tried('cust', 'saveAddress', {...home, 'phone': typed}), 'bad-input', reason: typed);
      }
    });

    test('of a name has something in it that can be seen', () {
      // A filler for Korean syllables. It counts as a letter and shows nothing.
      expect(tried('cust', 'updateProfile', {'name': '\u3164\u3164'}), 'bad-input');
    });

    test('of a whole page does not stall the search', () {
      final shelf = [
        for (var i = 0; i < 500; i++) w.product('para').copyWith(id: 'p$i', name: 'Medicine $i'),
      ];
      final words = _quickest(() => searchProducts(shelf, 'medicine medicine medicine'));
      final page = _quickest(() => searchProducts(shelf, 'medicine ' * 4000), runs: 2);
      expect(page, lessThan(words * 20 + 5000), reason: 'In µs');
    });

    test('in any script finds a product by its name', () {
      final shelf = [
        for (final name in ['ಅರಿಶಿನ ಪುಡಿ', 'हल्दी पाउडर', 'Dolo 650'])
          w.product('para').copyWith(id: name, name: name, salt: name),
      ];
      final found = {
        for (final p in shelf) p.name: [for (final hit in searchProducts(shelf, p.name)) hit.name],
      };
      expect(found, {
        for (final p in shelf) p.name: [p.name],
      });
    });
  });

  group('one account', () {
    test('orders and cancels only so often', () async {
      final cust = w.as('cust');
      final often = await _howOften(300, (_) async {
        final o = await cust.placeOrder(w.draft({'para': 1}));
        await cust.cancelOrder(o.id, 'Changed my mind');
      });
      expect(often, lessThan(300), reason: 'Each order stays, on the phones of the whole team');
    });

    test('logs no more doses in a day than anybody takes', () async {
      final cust = w.as('cust');
      final r = await cust.saveReminder(reminder(startsOn: DateTime(2026, 6, 15)));
      final often = await _howOften(
        300,
        (i) => cust.logDose(r.id, DateTime(2026, 6, 15, 0, i), DoseState.taken),
      );
      expect(often, lessThan(300), reason: 'One for every minute');
    });

    test('logs no doses from before anybody used the app', () async {
      final cust = w.as('cust');
      Future<void> log() async {
        final r = await cust.saveReminder(reminder(startsOn: DateTime(1900)));
        await cust.logDose(r.id, DateTime(1900, 1, 1, 8), DoseState.taken);
      }

      await expectLater(log, throwsA(isA<AppFault>()));
    });

    test('has chats that stay small enough to send again with every message', () async {
      final cust = w.as('cust');
      final chat = await cust.openTicket(subject: 'Hello', text: 'Hello');
      for (var i = 0; i < 310; i++) {
        await cust.sendMessage(chat.id, text: '$i ${'ಅ' * 990}');
      }
      final kept = w.db.get(Col.threads, chat.id);
      expect(kept.messages.last.text, startsWith('309 '));
      final size = utf8.encode(jsonEncode(kept.toJson())).length;
      // The server hangs up on a phone when a million characters wait for it.
      expect(size, lessThan(256 << 10), reason: 'All of it goes to everybody in it each time');
    });

    test('does not fill the audit trail with its names', () async {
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

    test('of the staff cannot put thousands of batches on one product', () {
      final batch = w.product('para').batches.single;
      final many = [for (var i = 0; i < 2000; i++) batch.copyWith(batchNo: 'B$i')];
      final product = w.product('para').copyWith(id: '', batches: many).toJson();
      expect(tried('shop1', 'saveProduct', product), 'too-many', reason: 'Every phone gets them');
    });

    test('of the staff cannot give a banner a link without end', () {
      final banner = const Promo(id: '', title: 'Hello', body: '', target: '').toJson();
      final link = 'route:/c/${'x' * 5000}';
      expect(tried('boss', 'savePromo', {...banner, 'target': link}), 'bad-input');
    });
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
            title: 'P-$i was delivered',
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

    test('leaving out what belongs to others takes no more than a look at the owner', () {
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
      final took = <Col<Entity>, int>{};
      makers.forEach((col, make) {
        final rows = [for (var i = 0; i < count; i++) make('x$i')];
        took[col] = _quickest(() {
          for (final row in rows) {
            if (seenBy(me, col, row) != null) fail('That is private');
          }
        });
      });
      // Everybody's phone and every change goes through this, for each record of the shop.
      final money = took[Col.ledger]!;
      expect(took.values.every((time) => time < money * 5 + 500), isTrue, reason: 'In µs: $took');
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

  group('storage that was damaged', () {
    Json saved() => asJson(jsonDecode(jsonEncode(w.db.toJson())));

    test('says which record cannot be read', () async {
      final o = await w.orderAt(OrderStatus.placed);
      for (final Json Function(Json) damage in [
        (row) => {...row, 'status': 'teleported'},
        (row) => {...row}..remove('number'),
        (row) => {...row, 'createdAt': 'yesterday'},
      ]) {
        final broken = saved();
        broken['orders'] = [for (final row in broken.list('orders', (row) => row)) damage(row)];
        expect(
          () => Db.fromJson(broken),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(contains('orders'), contains(o.id)),
            ),
          ),
        );
      }
    });

    test('does not lose one of two records with the same id', () {
      final broken = saved();
      final rows = broken.list('users', (row) => row);
      broken['users'] = [
        ...rows,
        {...rows.first, 'name': 'Somebody else'},
      ];
      expect(() => Db.fromJson(broken), throwsFormatException);
    });

    test('never gives out an order number twice', () async {
      await w.orderAt(OrderStatus.delivered);
      final Db db;
      try {
        db = Db.fromJson(saved()..remove('counters'));
      } on FormatException {
        return; // Saying that something is missing is as good.
      }
      final engine = Engine(db: db, clock: () => w.time);
      engine.run('cust', 'placeOrder', w.draft({'para': 1}).toJson());
      final numbers = [for (final o in db.all(Col.orders)) o.number];
      expect(numbers.toSet(), hasLength(numbers.length), reason: '$numbers');
    });
  });
}
