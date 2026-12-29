import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

const everyone = {...Role.values};
const staff = {Role.shopkeeper, Role.admin};
const helpers = {Role.admin, Role.support};

/// Who may do what, written out so that a slip in the engine's own table shows up here.
/// Orders have their own tests.
const Map<String, Set<Role>> allowed = {
  'updateProfile': everyone,
  'changePassword': everyone,
  'deleteAccount': everyone,
  'readNotices': everyone,
  'clearNotices': everyone,
  'saveAddress': {Role.customer},
  'deleteAddress': {Role.customer},
  'savePatient': {Role.customer},
  'deletePatient': {Role.customer},
  'toggleFavourite': {Role.customer},
  'confirmNumber': staff,
  'setShopOpen': staff,
  'saveProduct': staff,
  'setProductActive': staff,
  'addStock': staff,
  'adjustStock': staff,
  'setCost': staff,
  'recallBatch': staff,
  'undoRecall': staff,
  'whoGotBatch': staff,
  'setTold': staff,
  'saveCategory': staff,
  'deleteCategory': staff,
  'settleCash': staff,
  'payRider': staff,
  'settleRider': staff,
  'savePurchase': staff,
  'deletePurchase': staff,
  'receiveStock': staff,
  'closeDay': staff,
  'addPrescription': {Role.customer},
  'deletePrescription': {Role.customer},
  'reviewPrescription': {Role.shopkeeper},
  'saveReminder': {Role.customer},
  'deleteReminder': {Role.customer},
  'startReminders': {Role.customer},
  'removeReminders': {Role.customer},
  'logDose': {Role.customer},
  'saveRefill': {Role.customer},
  'deleteRefill': {Role.customer},
  'saveSettings': {Role.admin},
  'saveCoupon': {Role.admin},
  'deleteCoupon': {Role.admin},
  'savePromo': {Role.admin},
  'deletePromo': {Role.admin},
  'setUserStatus': {Role.admin},
  'createStaff': {Role.admin},
  'resetPassword': {Role.admin},
  'setReviewHidden': {Role.admin},
  'broadcast': {Role.admin},
  'creditWallet': helpers,
  'refundOrder': {...staff, Role.support},
  'updateTicket': {...helpers, Role.shopkeeper},
  'orderChat': everyone,
  'openTicket': {Role.customer, Role.rider, Role.shopkeeper},
  'sendMessage': everyone,
  'readThread': everyone,
  'report': everyone,
};

/// What someone may do about their own account before an admin has approved it.
const whilePending = {
  'updateProfile',
  'changePassword',
  'deleteAccount',
  'readNotices',
  'clearNotices',
  'updateVehicle',
};

String stateOf(World w) => jsonEncode([w.db.toJson(), w.engine.vault]);

/// How many characters fit into each field, or into one entry where it is a list. Forms can
/// stop people from typing more.
const longest = <String, Map<String, int>>{
  'updateProfile': {'name': 60, 'email': 254},
  'changePassword': {'next': 128},
  'saveAddress': {
    'label': 30,
    'recipient': 60,
    'line1': 120,
    'line2': 120,
    'landmark': 120,
    'city': 60,
    'pincode': 12,
  },
  'savePatient': {'name': 60, 'relation': 30, 'bloodGroup': 10, 'allergies': 60, 'conditions': 60},
  'saveProduct': {
    'name': 80,
    'alsoKnownAs': 60,
    'salt': 300,
    'strength': 60,
    'maker': 80,
    'pack': 80,
    'about': 2000,
    'uses': 200,
    'howToUse': 1000,
    'sideEffects': 200,
    'warnings': 300,
    'storage': 300,
    'barcode': 60,
    'photo': 100,
  },
  'addStock': {'batch.batchNo': 40},
  'adjustStock': {'reason': 200},
  'recallBatch': {'reason': 200},
  'saveCategory': {'name': 40, 'art': 40},
  'savePurchase': {'supplier': 60},
  'closeDay': {'note': 200},
  'addPrescription': {'patientName': 60, 'doctorName': 60, 'photos': 100, 'note': 500},
  'reviewPrescription': {
    'note': 500,
    'doctorName': 60,
    'doctorAddress': 200,
    'directions.amox.note': 200,
  },
  'saveReminder': {'medicine': 80, 'dose': 40, 'note': 300},
  'saveRefill': {'title': 60},
  'saveSettings': {
    'name': 60,
    'tagline': 120,
    'email': 254,
    'addressLine': 200,
    'licenceNo': 60,
    'gstin': 20,
    'currency': 5,
    'upiId': 100,
  },
  'saveCoupon': {'code': 16, 'title': 60, 'details': 300},
  'savePromo': {'title': 60, 'body': 160, 'cta': 24, 'art': 40},
  'createStaff': {'name': 60, 'password': 128},
  'resetPassword': {'next': 128},
  'broadcast': {'title': 80, 'body': 300, 'route': 200},
  'creditWallet': {'reason': 120},
  'refundOrder': {'reason': 200},
  'updateTicket': {'topic': 40},
  'openTicket': {'subject': 80, 'topic': 40, 'text': 10000, 'photo': 100},
  'sendMessage': {'text': 1000, 'photo': 100},
  'report': {'text': 500},
};

/// The smallest and largest number each field takes. Money is in paise, times in minutes.
const ranges = <String, Map<String, (int, int?)>>{
  'savePatient': {'birthYear': (1896, 2026)},
  'saveProduct': {
    'price': (1, 5000),
    'mrp': (4000, 1000000000),
    'gstPercent': (0, 40),
    'maxPerOrder': (1, null),
    'fromYears': (1, 21),
    'lowAt': (0, null),
  },
  'addStock': {'batch.qty': (1, 100000), 'batch.cost': (0, 1000000000)},
  'adjustStock': {'qty': (0, 100000)},
  'setCost': {'cost': (0, 1000000000)},
  'closeDay': {'counted': (0, 1000000000), 'opening': (0, 1000000000)},
  'reviewPrescription': {'validDays': (1, 365), 'directions.amox.days': (1, 365)},
  'saveReminder': {'stockLeft': (0, 10000), 'refillAt': (0, 1000)},
  'saveRefill': {'everyDays': (7, 180)},
  'saveSettings': {
    'radiusKm': (1, 100),
    'opensAt': (0, 1440),
    'closesAt': (0, 1440),
    'minOrder': (0, 1000000000),
    'deliveryFee': (0, 1000000000),
    'freeDeliveryAbove': (0, 1000000000),
    'expressFee': (0, 1000000000),
    'handlingFee': (0, 1000000000),
    'riderBase': (0, 1000000000),
    'riderPerKm': (0, 1000000000),
    'referralReward': (0, 1000000000),
    'pointsPer100': (0, 100),
    // Two points for every hundred rupees spent.
    'pointValue': (0, 5000),
  },
  'saveCoupon': {
    'value': (1, 100),
    'maxOff': (1, null),
    'minOrder': (0, null),
    'perUser': (0, null),
  },
  'creditWallet': {'amount': (1, 500000)},
};

/// The code [action] was refused with, or null when it was allowed.
String? refusal(Object? Function() action) {
  try {
    action();
    return null;
  } on AppFault catch (f) {
    return f.code;
  }
}

/// A customer with one of everything, some of it shared with the people who serve them.
final class Lived {
  Lived._(this.w);

  static Future<Lived> of(World w) async {
    final it = Lived._(w);
    final cust = w.as('cust');
    await cust.updateProfile(name: 'Asha Rao', email: 'asha@example.com');
    await cust.saveAddress(
      w.db
          .get(Col.addresses, 'home')
          .copyWith(
            recipient: 'Asha Rao',
            landmark: 'Blue gate',
            at: const GeoPoint(12.9876, 77.6543),
          ),
    );
    await cust.savePatient(
      const Patient(id: '', name: 'Kavya', relation: 'Daughter', allergies: ['Penicillin']),
    );
    await cust.toggleFavourite('amox');
    it.patient = w.user('cust').patients.single.id;
    it.reminder = (await cust.saveReminder(
      Reminder(
        id: '',
        userId: '',
        patientId: it.patient,
        medicine: 'Thyroxine',
        times: const [480],
        startsOn: DateTime(2026, 6, 15),
        createdAt: w.time,
      ),
    )).id;
    await cust.logDose(it.reminder, DateTime(2026, 6, 15, 8), DoseState.taken);
    it.dose = w.db.all(Col.doses).single.id;
    it.refill = (await cust.saveRefill(
      RefillPlan(
        id: '',
        userId: '',
        title: 'Thyroid',
        items: const [CartItem(productId: 'para', qty: 1)],
        nextOn: DateTime(2026, 7),
        createdAt: w.time,
      ),
    )).id;
    it.rx = (await cust.addPrescription(patientName: 'Kavya', photos: ['pic_rx'])).id;
    await w
        .as('shop1')
        .reviewPrescription(
          it.rx,
          approve: true,
          found: {'amox': true},
          directions: const {'amox': Directions(morning: 1)},
        );
    it.order = (await cust.placeOrder(
      OrderDraft(
        items: const [
          CartItem(productId: 'amox', qty: 1),
          CartItem(productId: 'para', qty: 1),
        ],
        addressId: 'home',
        slot: w.express,
        payMethod: PayMethod.cash,
        prescriptionId: it.rx,
        note: 'Dog in the yard',
      ),
    )).id;
    await w.as('shop1').acceptOrder(it.order);
    it.chat = (await cust.orderChat(it.order)).id;
    await cust.sendMessage(it.chat, text: 'It is for my thyroid');
    it.ticket = (await cust.openTicket(subject: 'Billing', text: 'Charged for thyroid twice')).id;
    await w.as('help').creditWallet('cust', Money.of(75), 'Billing mistake');
    it.notice = w.db.all(Col.notices).lastWhere((n) => n.userId == 'cust').id;
    return it;
  }

  final World w;
  late final String patient, reminder, dose, refill, rx, order, chat, ticket, notice;

  /// What [user] has on their phone.
  Db phone(String user) => Db()..apply(w.engine.snapshot((id: user, role: w.user(user).role)));
}

/// Fills [w] and gives a request that works for every command in [allowed], with who sends it.
Future<Map<String, (String, Json)>> everyRequest(World w) async {
  final it = await Lived.of(w);
  final delivered = (await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 5}))).id;
  final spareRx = (await w.as('other').addPrescription(patientName: 'Dev', photos: ['pic_2'])).id;
  w.addProduct('balm', price: 70, mrp: 80, stock: 5);
  final recalled = (await w.orderAt(OrderStatus.delivered, of: w.draft({'balm': 1}))).id;
  await w.as('shop1').recallBatch('balm', 'B1', 'Wrong label');
  final awaited = (await w.as('shop1').savePurchase({'para': 10}, supplier: 'Peepul Tree')).id;
  final newcomer = w.user('other').copyWith(confirmedAt: () => null);
  w.db
    ..put(Col.users, newcomer)
    ..put(Col.categories, const Category(id: 'empty', name: 'Empty'))
    ..put(Col.promos, const Promo(id: 'promo', title: 'Hello', body: '', target: 'product:para'))
    ..put(
      Col.coupons,
      Coupon(
        id: 'coupon',
        code: 'SAVE20',
        title: 'Save',
        kind: CouponKind.percent,
        value: 20,
        maxOff: Money.of(50),
        startsAt: DateTime(2026, 6),
        endsAt: DateTime(2026, 7),
      ),
    )
    ..put(
      Col.reviews,
      Review(
        id: 'review',
        productId: 'para',
        userId: 'cust',
        userName: 'Asha Rao',
        stars: 5,
        createdAt: w.time,
      ),
    );
  Json row(Col<Entity> col, String id) => w.db.get<Entity>(col, id).toJson();
  final due = DateTime(2026, 6, 15, 8).millisecondsSinceEpoch;
  return {
    'confirmNumber': ('shop1', {'customerId': 'other', 'phone': newcomer.phone}),
    'updateProfile': (
      'cust',
      {'name': 'Asha Kulkarni', 'phone': '5550112345', 'email': 'asha@example.in'},
    ),
    'changePassword': ('cust', {'current': 'secret1', 'next': 'mango tree'}),
    'deleteAccount': ('other', {'password': 'secret1'}),
    'readNotices': (
      'cust',
      {
        'ids': [it.notice],
      },
    ),
    'clearNotices': ('cust', {}),
    'saveAddress': ('cust', row(Col.addresses, 'home')),
    'deleteAddress': ('cust', {'id': 'home'}),
    'savePatient': ('cust', w.user('cust').patients.single.toJson()),
    'deletePatient': ('cust', {'id': it.patient}),
    'toggleFavourite': ('cust', {'id': 'para'}),
    'setShopOpen': ('shop1', {'open': false}),
    'saveProduct': (
      'shop1',
      w
          .product('para')
          .copyWith(
            id: '',
            alsoKnownAs: ['Crocin'],
            uses: ['Fever'],
            sideEffects: ['Nausea'],
            warnings: ['Not with alcohol'],
            photo: () => 'pic_1',
            barcode: () => '8901234567890',
          )
          .toJson(),
    ),
    'setProductActive': ('shop1', {'id': 'para', 'active': false}),
    'recallBatch': ('shop1', {'id': 'para', 'batchNo': 'B1', 'reason': 'Wrong label'}),
    'undoRecall': ('shop1', {'id': 'balm', 'batchNo': 'B1'}),
    'whoGotBatch': ('shop1', {'id': 'balm', 'batchNo': 'B1'}),
    'setTold': ('shop1', {'id': 'balm', 'batchNo': 'B1', 'orderId': recalled, 'told': true}),
    'addStock': (
      'shop1',
      {
        'id': 'para',
        'batch': {
          'batchNo': 'B2',
          'expiry': DateTime(2027, 12, 31).millisecondsSinceEpoch,
          'qty': 5,
        },
      },
    ),
    'adjustStock': ('shop1', {'id': 'para', 'batchNo': 'B1', 'qty': 3, 'reason': 'Counted'}),
    'setCost': ('shop1', {'id': 'para', 'batchNo': 'B1', 'cost': 2200}),
    'saveCategory': ('shop1', row(Col.categories, 'cat')),
    'deleteCategory': ('shop1', {'id': 'empty'}),
    'settleCash': ('shop1', {'riderId': 'ride1', 'amount': 100}),
    'payRider': ('shop1', {'riderId': 'ride1', 'amount': 100, 'by': 'upi'}),
    'settleRider': (
      'shop1',
      {
        'riderId': 'ride1',
        'cash': balanceOf(w.db, 'ride1', LedgerKind.cash),
        'pay': balanceOf(w.db, 'ride1', LedgerKind.earning),
        'by': 'cash',
      },
    ),
    'savePurchase': (
      'shop1',
      {
        'id': awaited,
        'supplier': 'City Pharma',
        'lines': [
          {'productId': 'para', 'qty': 5},
        ],
      },
    ),
    'deletePurchase': ('shop1', {'id': awaited}),
    'closeDay': ('shop1', {'counted': 50000, 'opening': 48000, 'note': 'Counted twice'}),
    'receiveStock': (
      'shop1',
      {
        'purchaseId': awaited,
        'items': [
          {
            'productId': 'para',
            'batch': {
              'batchNo': 'B2',
              'expiry': DateTime(2027, 12, 31).millisecondsSinceEpoch,
              'qty': 5,
            },
          },
        ],
      },
    ),
    'addPrescription': (
      'cust',
      {
        'patientName': 'Kavya',
        'doctorName': 'Dr. Mehta',
        'photos': ['pic_1'],
        'note': 'For the winter',
      },
    ),
    'deletePrescription': ('other', {'id': spareRx}),
    'reviewPrescription': (
      'shop1',
      {
        'id': spareRx,
        'approve': true,
        'note': 'After food',
        'doctorName': 'Dr. Mehta',
        'doctorAddress': '4 Lake Road',
        'validDays': 30,
        'onceOnly': true,
        'found': {'amox': true},
        'directions': {
          'amox': {'morning': 1, 'night': 0.5, 'meal': 'after', 'days': 5, 'note': 'With water'},
        },
        'suggested': [
          {'productId': 'para', 'qty': 1},
        ],
      },
    ),
    'saveReminder': (
      'cust',
      w.db
          .get(Col.reminders, it.reminder)
          .copyWith(
            endsOn: () => DateTime(2026, 7),
            stockLeft: () => 6,
            productId: () => 'para',
            weekdays: [1, 2],
          )
          .toJson(),
    ),
    'deleteReminder': ('cust', {'id': it.reminder}),
    'startReminders': (
      'cust',
      {
        'prescriptionId': it.rx,
        'patientId': it.patient,
        'times': [480, 780, 1260],
        'productIds': ['amox'],
      },
    ),
    'removeReminders': (
      'cust',
      {
        'ids': [it.reminder],
      },
    ),
    'logDose': ('cust', {'id': it.reminder, 'dueAt': due, 'state': 'skipped'}),
    'saveRefill': ('cust', row(Col.refills, it.refill)),
    'deleteRefill': ('cust', {'id': it.refill}),
    'saveSettings': (
      'boss',
      w.db.shop
          .copyWith(email: 'shop@example.com', whatsapp: '9000000000', upiId: 'shop@bank')
          .toJson(),
    ),
    'saveCoupon': ('boss', row(Col.coupons, 'coupon')),
    'deleteCoupon': ('boss', {'id': 'coupon'}),
    'savePromo': ('boss', row(Col.promos, 'promo')),
    'deletePromo': ('boss', {'id': 'promo'}),
    'setUserStatus': ('boss', {'id': 'ride1', 'status': 'blocked'}),
    'createStaff': (
      'boss',
      {'name': 'Neha Shah', 'phone': '5550112345', 'role': 'rider', 'password': 'mango tree'},
    ),
    'resetPassword': ('boss', {'id': 'cust', 'next': 'mango tree'}),
    'setReviewHidden': ('boss', {'id': 'review', 'hidden': true}),
    'broadcast': (
      'boss',
      {
        'title': 'Hello',
        'body': 'We are open',
        'roles': ['customer', 'rider'],
        'route': Paths.offers,
      },
    ),
    'creditWallet': ('help', {'userId': 'cust', 'amount': 100, 'reason': 'Sorry'}),
    'refundOrder': (
      'help',
      {
        'id': delivered,
        'amount': 100,
        'reason': 'Sorry',
        'how': 'cash',
        'items': [
          {'productId': 'para', 'qty': 1},
        ],
        'restock': false,
      },
    ),
    'updateTicket': (
      'help',
      {
        'id': it.ticket,
        'status': 'resolved',
        'priority': 'high',
        'topic': 'Payment',
        'assignToMe': true,
        'release': false,
      },
    ),
    'orderChat': ('cust', {'id': delivered}),
    'openTicket': (
      'cust',
      {
        'subject': 'Late',
        'text': 'Where is it?',
        'topic': 'Order',
        'orderId': it.order,
        'productId': 'para',
        'photo': 'pic_1',
      },
    ),
    'sendMessage': (
      'cust',
      {'id': it.chat, 'text': 'Hello', 'photo': 'pic_1', 'productId': 'para'},
    ),
    'readThread': ('shop1', {'id': it.chat}),
    'report': (
      'shop1',
      {
        'id': w.db.get(Col.threads, it.chat).messages.first.id,
        'threadId': it.chat,
        'reason': 'other',
        'text': 'This is not for us',
      },
    ),
  };
}

/// Runs a request, checks what it left behind, and takes it back again. Gives the code it was
/// refused with, or "allowed".
String attempt(World w, String user, String method, Json args) {
  try {
    w.engine.transact(() {
      w.engine.run(user, method, args);
      // It has to survive being saved, and nobody may be sent to a screen they cannot open.
      final stored = Db.fromJson(asJson(jsonDecode(jsonEncode(w.db.toJson()))));
      for (final n in stored.all(Col.notices).where((n) => n.route.isNotEmpty)) {
        final role = stored.get(Col.users, n.userId).role;
        expect(Paths.allowed(role, n.route), isTrue, reason: '${role.name} to ${n.route}');
      }
      throw const AppFault('allowed', '');
    });
  } on AppFault catch (f) {
    expect(f.message, isNot(contains('null')), reason: '$method $args');
    return f.code;
  } catch (e) {
    return '$e';
  }
}

/// Things that turn up in broken or hostile requests. The big numbers fit in a request, and
/// are the first and last moments Dart can hold.
final junk = <Object?>[
  null,
  true,
  -1,
  0,
  7,
  8640000000000000,
  -8640000000000000,
  0.5,
  '',
  ' ',
  '\u0000',
  'x' * 5000,
  '😀',
  'made-up',
  <Object?>[],
  <Object?>[null],
  <Object?>[-1],
  <Object?>['', ''],
  <String, Object?>{},
];

/// Copies of [value] with one part of it left out or replaced by [junk].
Iterable<Object?> spoiled(Object? value) sync* {
  if (value is Map<String, Object?>) {
    for (final key in value.keys) {
      yield {...value}..remove(key);
      for (final v in junk.followedBy(spoiled(value[key]))) {
        yield {...value, key: v};
      }
    }
  } else if (value is List<Object?>) {
    for (var i = 0; i < value.length; i++) {
      for (final v in junk.followedBy(spoiled(value[i]))) {
        yield [...value]..[i] = v;
      }
    }
  }
}

void main() {
  late World w;
  setUp(() => w = World());

  group('every command', () {
    test('is open to exactly the roles written above', () {
      final own = {
        for (final e in w.engine.permissions.entries)
          if (allowed.containsKey(e.key)) e.key: e.value,
      };
      expect(own, allowed);
    });

    test('is refused for every other role', () {
      const byRole = {
        Role.customer: 'cust',
        Role.shopkeeper: 'shop1',
        Role.rider: 'ride1',
        Role.admin: 'boss',
        Role.support: 'help',
      };
      final before = stateOf(w);
      var checked = 0;
      w.engine.permissions.forEach((method, roles) {
        for (final role in Role.values.where((r) => !roles.contains(r))) {
          final code = refusal(() => w.engine.run(byRole[role]!, method));
          expect(code, 'denied', reason: '$method as ${role.name}');
          checked++;
        }
      });
      expect(checked, greaterThan(100));
      expect(stateOf(w), before);
    });

    test('waits for approval, except for someone’s own account', () {
      for (final role in Role.values) {
        w.addUser('new-${role.name}', role, '55501000${role.index}0', status: UserStatus.pending);
      }
      final before = stateOf(w);
      w.engine.permissions.forEach((method, roles) {
        for (final role in roles) {
          final code = refusal(
            () => w.engine.transact(() {
              w.engine.run('new-${role.name}', method);
              // Allowed: nothing about it should last beyond this check.
              throw const AppFault('allowed', '');
            }),
          );
          expect(
            code,
            whilePending.contains(method) ? isNot('pending') : 'pending',
            reason: '$method as ${role.name}',
          );
        }
      });
      expect(stateOf(w), before);
    });

    test('is refused for blocked people, whatever their role, unless it takes them away', () {
      for (final role in Role.values) {
        w.addUser('out-${role.name}', role, '55501000${role.index}0', status: UserStatus.blocked);
      }
      final before = stateOf(w);
      for (final method in w.engine.permissions.keys) {
        for (final role in Role.values) {
          final code = refusal(() => w.engine.run('out-${role.name}', method, {'password': ''}));
          final leaves = method == 'deleteAccount';
          expect(code, leaves ? 'bad-login' : 'blocked', reason: '$method as ${role.name}');
        }
      }
      expect(stateOf(w), before);
    });

    test('needs somebody who exists, and has to exist itself', () {
      final before = stateOf(w);
      for (final method in w.engine.permissions.keys) {
        expect(refusal(() => w.engine.run('nobody', method)), 'signed-out');
        expect(refusal(() => w.engine.run('', method)), 'signed-out');
      }
      expect(refusal(() => w.engine.run('boss', 'dropTables')), 'unknown');
      expect(refusal(() => w.engine.run('boss', '')), 'unknown');
      expect(stateOf(w), before);
    });
  });

  test('the privacy policy and the terms of use are for everybody to read', () {
    for (final role in Role.values) {
      expect(Paths.allowed(role, Paths.privacy), isTrue, reason: role.name);
      expect(Paths.allowed(role, Paths.terms), isTrue, reason: role.name);
      expect(Paths.allowed(role, '/nowhere'), isFalse, reason: role.name);
    }
  });

  group('someone’s private records', () {
    late Lived it;
    setUp(() async => it = await Lived.of(w));

    /// Asks as [user], who has the right role but no business with these records.
    void untouched(String user, String method, Json args, {String? code = 'not-found'}) {
      final before = stateOf(w);
      expect(refusal(() => w.engine.run(user, method, args)), code, reason: '$method as $user');
      expect(stateOf(w), before, reason: '$method as $user');
    }

    test('cannot be changed by another customer', () {
      Json mine(Entity row) => row.toJson()..['userId'] = 'other';
      final address = w.db.get(Col.addresses, 'home');
      untouched('other', 'saveAddress', mine(address));
      untouched('other', 'deleteAddress', {'id': 'home'});
      untouched('other', 'savePatient', w.user('cust').patients.single.toJson());
      untouched('other', 'deletePatient', {'id': it.patient});
      untouched('other', 'saveReminder', mine(w.db.get(Col.reminders, it.reminder)));
      untouched('other', 'deleteReminder', {'id': it.reminder});
      untouched('other', 'startReminders', {'prescriptionId': it.rx});
      untouched('other', 'logDose', {
        'id': it.reminder,
        'dueAt': DateTime(2026, 6, 15, 8).millisecondsSinceEpoch,
      });
      untouched('other', 'saveRefill', mine(w.db.get(Col.refills, it.refill)));
      untouched('other', 'deleteRefill', {'id': it.refill});
      untouched('other', 'deletePrescription', {'id': it.rx});
      untouched('other', 'cancelOrder', {'id': it.order, 'reason': 'Fun'});
      untouched('other', 'rateOrder', {'id': it.order, 'shopStars': 1, 'riderStars': 1});
      untouched('other', 'orderChat', {'id': it.order});
      untouched('other', 'openTicket', {'orderId': it.order, 'subject': 'Hi', 'text': 'Hi'});
      for (final thread in [it.chat, it.ticket]) {
        untouched('other', 'sendMessage', {'id': thread, 'text': 'Hi'});
        untouched('other', 'readThread', {'id': thread});
        final said = w.db.get(Col.threads, thread).messages.first.id;
        untouched('other', 'report', {'id': said, 'threadId': thread, 'reason': 'rude'});
      }
      // Not refused, because the list may be out of date, but nothing happens either.
      untouched('other', 'readNotices', {
        'ids': [it.notice],
      }, code: null);
      untouched('other', 'clearNotices', {}, code: null);
    });

    test('cannot be used by another customer', () {
      Json draft({String address = 'home', String? rx}) =>
          w.draft({rx == null ? 'para' : 'amox': 1}, address: address, rx: rx).toJson();
      untouched('other', 'placeOrder', draft(), code: 'no-address');
      w.db.put(
        Col.addresses,
        w.db.get(Col.addresses, 'home').copyWith(id: 'theirs', userId: 'other'),
      );
      untouched(
        'other',
        'placeOrder',
        draft(address: 'theirs', rx: it.rx),
        code: 'needs-rx',
      );
      final reminder = w.db.get(Col.reminders, it.reminder);
      untouched('other', 'saveReminder', reminder.copyWith(id: '').toJson(), code: 'bad-input');
    });

    test('cannot be reached by staff who have nothing to do with them', () {
      for (final user in ['ride1', 'ride2']) {
        untouched(user, 'orderChat', {'id': it.order});
        untouched(user, 'pickUp', {'id': it.order, 'code': '0000'});
        untouched(user, 'openTicket', {'orderId': 'made-up', 'subject': 'Hi', 'text': 'Hi'});
        untouched(user, 'sendMessage', {'id': it.chat, 'text': 'Hi'});
        untouched(user, 'readThread', {'id': it.chat});
      }
      for (final user in ['ride1', 'shop1']) {
        untouched(user, 'sendMessage', {'id': it.ticket, 'text': 'Hi'});
        untouched(user, 'readThread', {'id': it.ticket});
      }
    });

    test('are not on another customer’s phone', () {
      final seen = it.phone('other');
      for (final col in [
        Col.addresses,
        Col.orders,
        Col.prescriptions,
        Col.reminders,
        Col.doses,
        Col.refills,
        Col.notices,
        Col.threads,
        Col.ledger,
        Col.audit,
      ]) {
        expect(seen.all<Entity>(col), isEmpty, reason: col.name);
      }
      expect([for (final u in seen.all(Col.users)) u.id], ['other']);
      final text = jsonEncode(seen.toJson());
      for (final trace in ['Asha', '"cust"', 'Kavya', 'Thyro', '9000000001', 'Lake View']) {
        expect(text, isNot(contains(trace)));
      }
    });

    test('are only on the phones of staff who need them', () {
      const never = {
        // Reminders, addresses and notifications are nobody's business but theirs.
        'shop1': [Col.addresses, Col.reminders, Col.doses, Col.refills],
        'help': [Col.addresses, Col.reminders, Col.doses, Col.refills, Col.prescriptions],
        'boss': [Col.addresses, Col.reminders, Col.doses, Col.refills, Col.prescriptions],
        'ride1': [
          Col.addresses,
          Col.reminders,
          Col.doses,
          Col.refills,
          Col.prescriptions,
          Col.threads,
          Col.ledger,
          Col.audit,
        ],
      };
      never.forEach((user, cols) {
        final seen = it.phone(user);
        for (final col in cols) {
          expect(seen.all<Entity>(col), isEmpty, reason: '$user, ${col.name}');
        }
        expect(seen.all(Col.notices).every((n) => n.userId == user), isTrue, reason: user);
        final about = seen.find(Col.users, 'cust');
        expect(about?.favourites ?? const [], isEmpty, reason: user);
        // The owner sells at the till too, and has to be warned of an allergy there.
        final dispenses = user == 'shop1' || user == 'boss';
        if (!dispenses) expect(about?.patients ?? const [], isEmpty, reason: user);
      });
      final shop = it.phone('shop1');
      expect(shop.find(Col.threads, it.ticket), isNull);
      expect(shop.all(Col.ledger).where((e) => e.userId == 'cust'), isEmpty);
    });

    test('are only shown to a rider for as long as the trip lasts', () async {
      List<String> found(String user) {
        final seen = jsonEncode([for (final o in it.phone(user).all(Col.orders)) o.toJson()]);
        const private = ['9000000001', '12 Lake View', 'Blue gate', 'Asha Rao', 'Dog'];
        return [
          for (final p in private)
            if (seen.contains(p)) p,
        ];
      }

      expect(found('ride1'), isEmpty, reason: 'an offer shows the area');
      await w.as('ride1').takeJob(it.order);
      expect(found('ride1'), hasLength(5));
      expect(found('ride2'), isEmpty);
      for (final p in ['amox', 'para']) {
        await w.as('shop1').setLinePacked(it.order, p, true);
      }
      await w.as('shop1').packOrder(it.order);
      await w.as('ride1').pickUp(it.order, w.order(it.order).pickupCode!);
      await w.as('ride1').arrive(it.order);
      await w.as('ride1').deliver(it.order, w.order(it.order).deliveryCode!);
      expect(found('ride1'), isEmpty);
    });

    test('include the two codes, each shown to one side only', () {
      final o = w.order(it.order);
      for (final (user, pickup, delivery) in [
        ('cust', null, o.deliveryCode),
        ('shop1', o.pickupCode, null),
        ('ride1', null, null),
        ('help', null, null),
        // Admins can stand at the counter too.
        ('boss', o.pickupCode, null),
      ]) {
        final seen = it.phone(user).get(Col.orders, it.order);
        expect((seen.pickupCode, seen.deliveryCode), (pickup, delivery), reason: user);
      }
    });

    test('stay private in live updates too', () async {
      // Each phone keeps up from changes alone, and must end up with what a fresh one shows.
      final people = [for (final u in w.db.all(Col.users)) u.id];
      final phones = {for (final id in people) id: it.phone(id)};
      w.engine.changes.listen((touched) {
        phones.forEach((id, phone) {
          if (w.db.find(Col.users, id) case final u?) {
            phone.apply(w.engine.delta((id: id, role: u.role), touched));
          }
        });
      });
      final cust = w.as('cust'), shop = w.as('shop1'), rider = w.as('ride1');
      await rider.takeJob(it.order);
      await rider.sendMessage(it.chat, text: 'On my way');
      await shop.assignRider(it.order, 'ride2');
      await w.as('ride2').passJob(it.order);
      await cust.deleteReminder(it.reminder);
      await cust.saveAddress(w.db.get(Col.addresses, 'home').copyWith(id: '', line1: 'New place'));
      await cust.deleteAddress('home');
      await w.as('help').sendMessage(it.ticket, text: 'Refunded');
      await shop.setProductActive('para', false);
      await w.as('boss').resetPassword('cust', 'mango tree');
      await shop.cancelOrder(it.order, 'Out of stock');
      await cust.deleteAccount('mango tree');
      Json sorted(Db db) => {
        for (final col in Col.values)
          col.name: [...db.all<Entity>(col).map((e) => jsonEncode(e.toJson()))]..sort(),
      };
      for (final id in people.where((id) => id != 'cust')) {
        expect(sorted(phones[id]!), sorted(it.phone(id)), reason: id);
      }
    });

    test('never include a password, on any phone', () {
      for (final user in w.db.all(Col.users)) {
        final text = jsonEncode(w.engine.snapshot((id: user.id, role: user.role)).toJson());
        for (final hash in w.engine.vault.values) {
          expect(text, isNot(contains(hash.split(':').last)));
        }
      }
      expect(jsonEncode(w.db.toJson()), isNot(contains(w.engine.vault['cust'])));
    });
  });

  test('broken requests are refused politely and change nothing', () async {
    final all = await everyRequest(w);
    String sorted() => jsonEncode([
      for (final col in Col.values)
        [for (final e in w.db.all<Entity>(col)) jsonEncode(e.toJson())]..sort(),
      w.db.counters,
      w.engine.vault,
    ]);
    final before = sorted();
    expect(all.keys.toSet(), allowed.keys.toSet());
    final codes = <String, int>{};
    all.forEach((method, request) {
      final (user, args) = request;
      expect(attempt(w, user, method, args), 'allowed', reason: method);
      for (final bad in spoiled(args)) {
        final code = attempt(w, user, method, bad! as Json);
        expect(code, matches(r'^[a-z-]+$'), reason: '$method $bad');
        codes.update(code, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(sorted(), before, reason: method);
    });
    expect(codes['bad-input'], greaterThan(1000));
  });

  test('every field takes as much as written above, and no more', () async {
    final all = await everyRequest(w);
    Object? changed(Object? now, Iterable<String> path, Object value) => switch (now) {
      final Json inner when path.isNotEmpty => {
        ...inner,
        path.first: changed(inner[path.first], path.skip(1), value),
      },
      List<Object?>() => [value],
      _ => value,
    };
    void check(String method, String field, Object value, String code) {
      final (user, args) = all[method]!;
      final got = attempt(w, user, method, changed(args, field.split('.'), value)! as Json);
      expect(got, code, reason: '$method with $field ${value is String ? value.length : value}');
    }

    /// Text of [length] characters that also passes as an address where one is needed.
    String text(String field, int length) {
      final end = const {'email': '@example.com', 'upiId': '@bank'}[field] ?? '';
      return ('xq' * length).substring(0, length - end.length) + end;
    }

    longest.forEach((method, fields) {
      fields.forEach((field, most) {
        check(method, field, text(field, most), 'allowed');
        check(method, field, text(field, most + 1), 'bad-input');
      });
    });
    ranges.forEach((method, fields) {
      fields.forEach((field, range) {
        final (least, most) = range;
        check(method, field, least, 'allowed');
        check(method, field, least - 1, 'bad-input');
        if (most == null) return;
        check(method, field, most, 'allowed');
        check(method, field, most + 1, 'bad-input');
      });
    });
  });

  test('what people rely on still holds after a crowd has been at it', () async {
    var left = 0;
    for (var story = 1; story <= 4; story++) {
      final w = World(testMoney: true);
      final crowd = Crowd(w, story);
      final everyone = <String, String>{};
      for (var step = 0; step < 1500; step++) {
        await crowd.step();
        if (step % 5 == 0) _checkEveryone(w, 'step $step of story $story');
        if (step % 100 > 0) continue;
        for (final u in w.db.all(Col.users)) {
          everyone[u.id] = u.phone;
        }
        final text = jsonEncode(w.db.toJson());
        everyone.forEach((id, phone) {
          if (w.db.find(Col.users, id) != null) return;
          expect(text, isNot(contains(phone)), reason: '$id left, step $step of story $story');
        });
      }
      left += crowd.done['deleteAccount'] ?? 0;
    }
    expect(left, greaterThan(0), reason: 'somebody has to leave');
  });
}

/// Things that no command checks for itself, because all of them have to keep them true.
void _checkEveryone(World w, String when) {
  final db = w.db;
  final people = {for (final u in db.all(Col.users)) u.id: u};
  expect(w.engine.vault.keys.toSet(), people.keys.toSet(), reason: 'one password each, $when');
  for (final u in people.values) {
    final why = '${u.id}, $when';
    final homes = db.all(Col.addresses).where((a) => a.userId == u.id);
    final defaults = homes.where((a) => a.isDefault);
    expect(defaults, hasLength(homes.isEmpty ? 0 : 1), reason: 'default address of $why');
    for (final kind in LedgerKind.values) {
      expect(balanceOf(db, u.id, kind), isNonNegative, reason: '${kind.name} of $why');
    }
    if (u.role == Role.rider && !u.isActive) {
      final jobs = db.all(Col.orders).where((o) => o.rider?.id == u.id && o.status.isOpen);
      expect(jobs, isEmpty, reason: 'nobody else can finish the jobs of $why');
    }
  }
  for (final o in db.all(Col.orders)) {
    expect(o.refunded <= o.bill.total, isTrue, reason: '${o.number} refunded, $when');
    final sum = Money.sum(o.refunds.map((r) => r.amount));
    expect(sum, o.refunded, reason: '${o.number} does not say how money went back, $when');
  }
  for (final rx in db.all(Col.prescriptions)) {
    final on = [
      for (final o in db.all(Col.orders))
        if (o.prescriptionId == rx.id && o.needsRx && !o.status.isFailed) o.number,
    ];
    final isUsed = rx.onceOnly && on.isNotEmpty;
    expect(rx.usedOn, isUsed ? isIn(on) : isNull, reason: 'the order ${rx.id} went to, $when');
    if (rx.status != RxStatus.approved) expect(rx.covers, isEmpty, reason: '${rx.id}, $when');
  }
  for (final t in db.all(Col.threads)) {
    final o = t.kind == ThreadKind.order ? db.get(Col.orders, t.orderId!) : null;
    final mayRead = {t.customerId, if (o != null && o.status.isOpen) ?o.rider?.id};
    expect(mayRead, containsAll(t.members), reason: 'members of ${t.subject}, $when');
    if (o == null) expect(people, contains(t.customerId), reason: 'owner of ${t.subject}, $when');
    if (t.agentId case final id?) expect(people, contains(id), reason: 'agent, $when');
  }
  final reports = {
    for (final t in db.all(Col.threads))
      if (t.isReport) (t.reportedId, t.customerId),
  };
  for (final r in db.all(Col.reviews)) {
    expect(people, contains(r.userId), reason: 'a review has a writer, $when');
    for (final id in r.reportedBy) {
      expect(reports, contains((r.id, id)), reason: 'the report of a hidden review, $when');
    }
  }
  for (final p in db.all(Col.products)) {
    final shown = db.all(Col.reviews).where((r) => r.productId == p.id && !r.hidden);
    final stars = shown.fold(0, (n, r) => n + r.stars);
    expect(p.ratingCount, shown.length, reason: 'who rated ${p.name}, $when');
    expect(p.rating * p.ratingCount, closeTo(stars, 1e-6), reason: 'stars of ${p.name}, $when');
  }
  for (final r in db.all(Col.reminders)) {
    final isFor = {'', for (final p in people[r.userId]!.patients) p.id};
    expect(isFor, contains(r.patientId), reason: 'a reminder is for someone, $when');
  }
  for (final d in db.all(Col.doses)) {
    expect(db.find(Col.reminders, d.reminderId), isNotNull, reason: 'a dose has a reminder, $when');
  }
  for (final n in db.all(Col.notices)) {
    final opens = n.route.isEmpty || Paths.allowed(people[n.userId]!.role, n.route);
    expect(opens, isTrue, reason: '"${n.title}" leads to ${n.route}, $when');
  }
}
