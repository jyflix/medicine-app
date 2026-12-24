import 'dart:convert';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Expects [action] to be refused with [code], leaving the records and passwords untouched.
Future<void> refused(World w, String code, Future<Object?> Function() action) async {
  String state() => jsonEncode([w.db.toJson(), w.engine.vault]);
  final before = state();
  await expectLater(action, throwsA(isA<AppFault>().having((f) => f.code, 'code', code)));
  expect(state(), before, reason: 'a refused command must change nothing');
}

StockBatch batch(String no, int qty, [DateTime? expiry]) =>
    StockBatch(batchNo: no, expiry: expiry ?? DateTime(2027, 6, 30), qty: qty);

void main() {
  late World w;
  late Rpc shop;
  setUp(() {
    w = World();
    shop = w.as('shop1');
  });

  List<String> audit() => [for (final a in w.db.all(Col.audit)) '${a.action}: ${a.details}'];
  List<(String, String, String)> notices() => [
    for (final n in w.db.all(Col.notices)) (n.userId, n.title, n.route),
  ];

  /// Takes an order all the way to the door.
  Future<Order> deliver(Order o, {PayMethod? paidBy}) async {
    await shop.acceptOrder(o.id);
    for (final l in o.lines) {
      await shop.setLinePacked(o.id, l.productId, true);
    }
    await shop.packOrder(o.id);
    await w.as('ride1').takeJob(o.id);
    await w.as('ride1').pickUp(o.id, w.order(o.id).pickupCode!);
    await w.as('ride1').arrive(o.id);
    await w.as('ride1').deliver(o.id, w.order(o.id).deliveryCode!, paidBy: paidBy);
    return w.order(o.id);
  }

  test('the shutter opens and closes, and each change is logged once', () async {
    await shop.setShopOpen(true);
    expect(audit(), isEmpty, reason: 'it was open already');
    await shop.setShopOpen(false);
    await w.as('boss').setShopOpen(false);
    await w.as('boss').setShopOpen(true);
    expect(w.db.shop.open, isTrue);
    expect(audit(), ['Closed the shop: ', 'Opened the shop: ']);
  });

  group('a new product', () {
    Product form({
      String name = 'Dolo 650',
      num price = 28.5,
      num mrp = 30,
      String category = 'cat',
      List<StockBatch> batches = const [],
    }) => Product(
      id: '',
      name: name,
      salt: 'Paracetamol',
      maker: 'Micro Labs',
      categoryId: category,
      form: DosageForm.tablet,
      pack: 'Strip of 15 tablets',
      mrp: Money.of(mrp),
      price: Money.of(price),
      batches: batches,
      createdAt: DateTime(2020),
    );

    test('is saved tidily and starts without a history', () async {
      final saved = await shop.saveProduct(
        form(
          name: '  Dolo 650 ',
          batches: [batch(' b7 ', 10), batch('B7', 5), batch('C1', 2)],
        ).copyWith(
          barcode: () => ' 8901234567890 ',
          photo: () => ' ',
          salt: ' ',
          uses: ['Fever', ' ', 'fever ', 'Pain'],
          rating: 5,
          ratingCount: 900,
          sold: 9000,
        ),
      );
      expect(saved.id, isNotEmpty);
      expect((saved.name, saved.salt, saved.barcode), ('Dolo 650', 'Dolo 650', '8901234567890'));
      expect(saved.photo, isNull);
      expect(saved.uses, ['Fever', 'Pain']);
      expect((saved.rating, saved.ratingCount, saved.sold), (0, 0, 0));
      expect(saved.createdAt, w.time);
      expect(saved.storage, startsWith('Store below 30°C'));
      expect([for (final b in saved.batches) (b.batchNo, b.qty)], [('B7', 15), ('C1', 2)]);
      expect(w.product(saved.id).toJson(), saved.toJson());
      expect(audit(), ['Added a product: Dolo 650, ₹28.50']);
    });

    test('is refused when something about it cannot be right', () async {
      final long = 'x' * 3000;
      for (final bad in [
        form(name: ' '),
        form(name: long),
        form(price: 0),
        form(price: -5),
        form(price: 30.01),
        form(category: 'gone'),
        form(category: ''),
        form().copyWith(pack: ' '),
        form().copyWith(maxPerOrder: 0),
        form().copyWith(lowAt: -1),
        form().copyWith(gstPercent: -1),
        form().copyWith(gstPercent: 41),
        form().copyWith(salt: long),
        form().copyWith(strength: long),
        form().copyWith(maker: long),
        form().copyWith(about: long),
        form().copyWith(howToUse: long),
        form().copyWith(storage: long),
        form().copyWith(uses: [long]),
        form().copyWith(sideEffects: [long]),
        form().copyWith(warnings: [long]),
        form().copyWith(photo: () => 'data:image/png;base64,$long'),
        form(batches: [batch('B1', 0)]),
        form(batches: [batch(' ', 5)]),
      ]) {
        await refused(w, 'bad-input', () => shop.saveProduct(bad));
      }
      await refused(
        w,
        'too-many',
        () => shop.saveProduct(form().copyWith(uses: [for (var i = 0; i < 21; i++) 'Use $i'])),
      );
      await refused(
        w,
        'expired',
        () => shop.saveProduct(form(batches: [batch('B1', 5, DateTime(2026, 6, 14))])),
      );
      await shop.saveProduct(form(price: 30));
    });

    test('is refused when parts are missing', () async {
      for (final key in ['name', 'salt', 'maker', 'categoryId', 'form', 'pack', 'mrp', 'price']) {
        await refused(w, 'bad-input', () => shop.call('saveProduct', form().toJson()..remove(key)));
      }
      final json = form().toJson()..['price'] = 28.5;
      await refused(w, 'bad-input', () => shop.call('saveProduct', json));
    });
  });

  group('editing a product', () {
    test('never touches stock, sales or ratings', () async {
      await deliver(await w.as('cust').placeOrder(w.draft({'para': 2})));
      await w.as('cust').reviewProduct('para', stars: 4);
      final before = w.product('para');
      expect((before.stockOn(w.time), before.sold, before.ratingCount), (18, 2, 1));

      // A form that was opened long ago, or a careless client.
      w.time = w.time.add(const Duration(days: 3));
      final saved = await shop.saveProduct(
        before.copyWith(
          name: 'Para forte',
          batches: [batch('FAKE', 999)],
          rating: 1,
          ratingCount: 50,
          sold: 0,
          createdAt: DateTime(2000),
        ),
      );
      expect(saved.name, 'Para forte');
      expect(saved.toJson(), before.copyWith(name: 'Para forte').toJson());
      expect(w.product('para').toJson(), saved.toJson());
    });

    test('needs a product that exists', () async {
      await refused(
        w,
        'not-found',
        () => shop.saveProduct(w.product('para').copyWith(id: 'made-up')),
      );
      await refused(w, 'not-found', () => shop.setProductActive('made-up', true));
    });

    test('logs the changes that matter, and only those', () async {
      Future<void> save(Product Function(Product) change) =>
          shop.saveProduct(change(w.product('para')));
      await save((p) => p.copyWith(about: 'For fever', lowAt: 5));
      expect(audit(), isEmpty);
      await save((p) => p.copyWith(price: Money.of(45)));
      await save((p) => p.copyWith(mrp: Money.of(55)));
      await save((p) => p.copyWith(needsRx: true));
      await save((p) => p.copyWith(needsRx: false));
      await save((p) => p.copyWith(active: false));
      await shop.setProductActive('para', false);
      await shop.setProductActive('para', true);
      expect(audit(), [
        'Changed a price: para: ₹40 to ₹45',
        'Changed a printed price: para: ₹50 to ₹55',
        'Changed a prescription rule: para now needs a prescription',
        'Changed a prescription rule: para no longer needs a prescription',
        'Took a product off sale: para',
        'Put a product on sale: para',
      ]);
    });

    test('taking it off sale hides it from customers and from new orders', () async {
      await shop.setProductActive('para', false);
      final seen = Db()..apply(w.engine.snapshot((id: 'cust', role: Role.customer)));
      expect(seen.find(Col.products, 'para'), isNull);
      await refused(w, 'out-of-stock', () => w.as('cust').placeOrder(w.draft({'para': 1})));
    });

    test('keeps every barcode on one product', () async {
      Future<Product> scan(String id, String? code) =>
          shop.saveProduct(w.product(id).copyWith(barcode: () => code));
      await scan('para', '8901234567890');
      await scan('para', '8901234567890');
      await refused(w, 'taken', () => scan('amox', '8901234567890'));
      await refused(w, 'taken', () => scan('amox', ' 8901234567890 '));
      // An empty field is not a barcode, so many products may have it.
      expect((await scan('para', ' ')).barcode, isNull);
      expect((await scan('amox', '')).barcode, isNull);
      expect((await scan('amox', '8901234567890')).barcode, '8901234567890');
    });
  });

  group('stock', () {
    List<(String, int)> shelf([String id = 'para']) => [
      for (final b in w.product(id).batches) (b.batchNo, b.qty),
    ];

    test('that arrives joins its own batch', () async {
      await shop.addStock('para', batch(' b1', 5));
      await shop.addStock('para', batch('b2 ', 7, DateTime(2026, 12, 31)));
      expect(shelf(), [('B1', 25), ('B2', 7)]);
      expect(audit(), ['Added stock: 5 × para, batch B1', 'Added stock: 7 × para, batch B2']);
      expect(w.product('para').stockOn(w.time), 32);
      // Sooner expiry is sold first.
      final o = await w.as('cust').placeOrder(w.draft({'para': 8}));
      expect([for (final b in o.lines.single.batches) (b.batchNo, b.qty)], [('B2', 7), ('B1', 1)]);
    });

    test('is refused when the label cannot be right', () async {
      Future<void> add(StockBatch b) => shop.addStock('para', b);
      await refused(w, 'bad-input', () => add(batch('', 5)));
      await refused(w, 'bad-input', () => add(batch('x' * 41, 5)));
      await refused(w, 'bad-input', () => add(batch('B2', 0)));
      await refused(w, 'bad-input', () => add(batch('B2', -5)));
      await refused(w, 'bad-input', () => add(batch('B2', 100001)));
      await refused(w, 'expired', () => add(batch('B2', 5, DateTime(2026, 6, 14, 23, 59))));
      await refused(w, 'bad-input', () => add(batch('B2', 5, DateTime(2062, 6, 30))));
      // One batch has one expiry date. Mixing them would hide the sooner one.
      await refused(w, 'bad-input', () => add(batch('b1', 5, DateTime(2027, 5, 31))));
      await refused(w, 'not-found', () => shop.addStock('made-up', batch('B1', 5)));
      // Today is the last day it can be sold.
      await add(batch('B2', 5, DateTime(2026, 6, 15)));
      expect(w.product('para').stockOn(w.time), 25);
      expect(w.product('para').stockOn(DateTime(2026, 6, 16)), 20);
    });

    test('can be corrected after a count, with a reason', () async {
      await shop.adjustStock('para', 'b1 ', 12, ' Counted the shelf ');
      expect(shelf(), [('B1', 12)]);
      await shop.adjustStock('para', 'B1', 0, 'Water damage');
      expect(shelf(), isEmpty);
      expect(audit(), [
        'Corrected stock: para, batch B1: 20 to 12. Counted the shelf',
        'Corrected stock: para, batch B1: 12 to 0. Water damage',
      ]);
    });

    test('corrections are refused without a reason or a real batch', () async {
      Future<void> fix(String no, int qty, [String why = 'Count']) =>
          shop.adjustStock('para', no, qty, why);
      await refused(w, 'bad-input', () => fix('B1', 5, ' '));
      await refused(w, 'bad-input', () => fix('B1', 5, 'x' * 201));
      await refused(w, 'bad-input', () => fix('B1', -1));
      await refused(w, 'bad-input', () => fix('B1', 100001));
      await refused(w, 'not-found', () => fix('B9', 5));
      await refused(w, 'not-found', () => shop.adjustStock('made-up', 'B1', 5, 'Count'));
    });

    test('that has expired is off sale and can be thrown away', () async {
      w.time = DateTime(2027, 7, 1, 11);
      expect(w.product('para').stockOn(w.time), 0);
      await refused(w, 'out-of-stock', () => w.as('cust').placeOrder(w.draft({'para': 1})));
      await shop.adjustStock('para', 'B1', 0, 'Expired');
      expect(shelf(), isEmpty);
    });
  });

  group('categories', () {
    test('can be added, renamed and removed once empty', () async {
      await shop.saveCategory(const Category(id: '', name: ' Skin care ', art: 'cream', sort: 2));
      final added = w.db.all(Col.categories).last;
      expect((added.name, added.art, added.sort), ('Skin care', 'cream', 2));
      await shop.saveCategory(added.copyWith(name: 'Skin'));
      expect(w.db.get(Col.categories, added.id).name, 'Skin');

      await shop.saveProduct(w.product('para').copyWith(categoryId: added.id));
      await refused(w, 'in-use', () => shop.deleteCategory(added.id));
      await shop.saveProduct(w.product('para').copyWith(categoryId: 'cat'));
      await shop.deleteCategory(added.id);
      expect(w.db.all(Col.categories).single.id, 'cat');
    });

    test('need a name of their own', () async {
      Future<void> save(String name, {String id = ''}) =>
          shop.saveCategory(Category(id: id, name: name));
      await refused(w, 'bad-input', () => save(' '));
      await refused(w, 'bad-input', () => save('x' * 41));
      await refused(w, 'taken', () => save(' EVERYDAY'));
      await refused(w, 'not-found', () => save('Skin', id: 'made-up'));
      await refused(w, 'not-found', () => shop.deleteCategory('made-up'));
      await save('Every day', id: 'cat');
    });

    test('count products that are off sale too', () async {
      await shop.setProductActive('para', false);
      await shop.setProductActive('amox', false);
      await refused(w, 'in-use', () => shop.deleteCategory('cat'));
    });
  });

  group('prescriptions', () {
    Future<Prescription> add({String user = 'cust', String patient = 'Cust'}) =>
        w.as(user).addPrescription(patientName: patient, photos: ['pic_1']);
    Prescription rx(String id) => w.db.get(Col.prescriptions, id);

    test('arrive with a photo and are announced to the shopkeepers', () async {
      w.addUser('shop2', Role.shopkeeper, '9000000008');
      w.addUser('shop3', Role.shopkeeper, '9000000009', status: UserStatus.pending);
      final saved = await w
          .as('cust')
          .addPrescription(
            patientName: ' Baby ',
            doctorName: ' Dr. Rao ',
            photos: ['pic_1', ' ', ' pic_2 '],
            note: ' Only the syrup ',
          );
      expect(
        (saved.patientName, saved.doctorName, saved.note),
        ('Baby', 'Dr. Rao', 'Only the syrup'),
      );
      expect(saved.photos, ['pic_1', 'pic_2']);
      expect(
        (saved.userId, saved.customerPhone, saved.status),
        ('cust', '9000000001', RxStatus.pending),
      );
      expect(rx(saved.id).toJson(), saved.toJson());
      final route = Paths.shopPrescription(saved.id);
      expect(notices(), [
        ('shop1', 'New prescription to check', route),
        ('shop2', 'New prescription to check', route),
      ]);
    });

    test('are refused without a readable photo or a name', () async {
      Future<void> send(List<String> photos, {String name = 'Baby', String note = ''}) =>
          w.as('cust').addPrescription(patientName: name, photos: photos, note: note);
      await refused(w, 'bad-input', () => send([]));
      await refused(w, 'bad-input', () => send(['', ' ']));
      await refused(w, 'bad-input', () => send([for (var i = 0; i < 6; i++) 'pic_$i']));
      await refused(w, 'bad-input', () => send(['data:image/png;base64,${'A' * 5000}']));
      await refused(w, 'bad-input', () => send(['pic_1'], name: ' '));
      await refused(w, 'bad-input', () => send(['pic_1'], note: 'x' * 501));
    });

    test('cannot flood the shop', () async {
      final sent = [for (var i = 0; i < 10; i++) await add()];
      await refused(w, 'too-many', add);
      await add(user: 'other');
      await shop.reviewPrescription(sent.first.id, approve: true);
      await add();
    });

    test('are approved with a last day and a ready basket', () async {
      final sent = await add();
      await shop.reviewPrescription(
        sent.id,
        approve: true,
        note: ' Take after food ',
        validDays: 30,
        suggested: const [
          CartItem(productId: 'amox', qty: 1),
          CartItem(productId: 'para', qty: 2),
          CartItem(productId: 'amox', qty: 2),
        ],
      );
      final done = rx(sent.id);
      expect(
        (done.status, done.reviewNote, done.reviewedBy, done.reviewedAt),
        (RxStatus.approved, 'Take after food', 'Person shop1', w.time),
      );
      expect([for (final i in done.suggested) (i.productId, i.qty)], [('amox', 3), ('para', 2)]);
      expect(done.validUntil, DateTime(2026, 7, 15));
      expect(done.usableOn(DateTime(2026, 7, 15, 23, 59)), isTrue);
      expect(done.usableOn(DateTime(2026, 7, 16)), isFalse);
      final last = w.db.all(Col.notices).last;
      expect(
        (last.userId, last.title, last.body, last.route),
        (
          'cust',
          'Prescription approved',
          'Your basket is ready. Review it and order in one tap.',
          Paths.customerPrescription(sent.id),
        ),
      );
    });

    test('last whole days, whatever the clocks do', () async {
      for (final (now, days, until) in [
        (DateTime(2026, 9, 1, 11), 90, DateTime(2026, 11, 30)),
        (DateTime(2026, 2, 28, 23, 59), 1, DateTime(2026, 3)),
        (DateTime(2026, 12, 31), 365, DateTime(2027, 12, 31)),
      ]) {
        w.time = now;
        final sent = await add();
        await shop.reviewPrescription(sent.id, approve: true, validDays: days);
        expect(rx(sent.id).validUntil, until);
      }
    });

    test('are only turned down with a reason', () async {
      final sent = await add();
      await refused(w, 'bad-input', () => shop.reviewPrescription(sent.id, approve: false));
      await refused(
        w,
        'bad-input',
        () => shop.reviewPrescription(sent.id, approve: false, note: '  '),
      );
      await shop.reviewPrescription(
        sent.id,
        approve: false,
        note: 'The photo is blurred',
        suggested: const [CartItem(productId: 'para', qty: 1)],
      );
      final done = rx(sent.id);
      expect((done.status, done.validUntil), (RxStatus.rejected, null));
      expect(done.suggested, isEmpty);
      final last = w.db.all(Col.notices).last;
      expect((last.title, last.body), ('Please check your prescription', 'The photo is blurred'));
      // A second look can change the answer.
      await shop.reviewPrescription(sent.id, approve: true);
      expect(rx(sent.id).status, RxStatus.approved);
    });

    test('are refused with a basket or a date that makes no sense', () async {
      final sent = await add();
      Future<void> approve({List<CartItem> basket = const [], int days = 90}) =>
          shop.reviewPrescription(sent.id, approve: true, suggested: basket, validDays: days);
      await refused(w, 'bad-input', () => approve(days: 0));
      await refused(w, 'bad-input', () => approve(days: 366));
      await refused(
        w,
        'not-found',
        () => approve(basket: const [CartItem(productId: 'made-up', qty: 1)]),
      );
      await refused(
        w,
        'bad-input',
        () => approve(basket: const [CartItem(productId: 'para', qty: 0)]),
      );
      await refused(
        w,
        'too-many',
        () => approve(basket: const [CartItem(productId: 'para', qty: 11)]),
      );
      await shop.setProductActive('para', false);
      await refused(
        w,
        'not-found',
        () => approve(basket: const [CartItem(productId: 'para', qty: 1)]),
      );
      await refused(w, 'not-found', () => shop.reviewPrescription('made-up', approve: true));
    });

    test('are checked by a shopkeeper, not by an admin', () async {
      final sent = await add();
      await refused(w, 'denied', () => w.as('boss').reviewPrescription(sent.id, approve: true));
    });

    test('cannot be turned down while their medicines are being packed', () async {
      final sent = await add();
      final o = await w.as('cust').placeOrder(w.draft({'amox': 1}, rx: sent.id));
      await shop.reviewPrescription(sent.id, approve: false, note: 'Is this yours?');
      await refused(w, 'needs-rx', () => shop.acceptOrder(o.id));
      await shop.reviewPrescription(sent.id, approve: true);
      await shop.acceptOrder(o.id);
      Future<void> reject() => shop.reviewPrescription(sent.id, approve: false, note: 'Forged');
      await refused(w, 'in-use', reject);
      await shop.setLinePacked(o.id, 'amox', true);
      await shop.packOrder(o.id);
      await refused(w, 'in-use', reject);
      await shop.cancelOrder(o.id, 'The prescription is not real');
      await reject();
      expect(rx(sent.id).status, RxStatus.rejected);
    });

    test('can be deleted by their owner while nobody needs them', () async {
      final sent = await add();
      await refused(w, 'not-found', () => w.as('other').deletePrescription(sent.id));
      await refused(w, 'not-found', () => w.as('cust').deletePrescription('made-up'));
      await w.as('cust').deletePrescription(sent.id);
      expect(w.db.all(Col.prescriptions), isEmpty);
    });

    test('are kept while an order depends on them, and once it is dispensed', () async {
      final sent = await add();
      await shop.reviewPrescription(sent.id, approve: true);
      Future<Order> order() => w.as('cust').placeOrder(w.draft({'amox': 1}, rx: sent.id));

      final cancelled = await order();
      await refused(w, 'in-use', () => w.as('cust').deletePrescription(sent.id));
      await w.as('cust').cancelOrder(cancelled.id, 'Changed my mind');

      final done = await deliver(await order());
      await expectLater(
        w.as('cust').deletePrescription(sent.id),
        throwsA(isA<AppFault>().having((f) => f.message, 'message', contains(done.number))),
      );
      expect(rx(sent.id).id, sent.id);

      final unused = await add();
      final dropped = await w.as('cust').placeOrder(w.draft({'amox': 1}, rx: unused.id));
      await w.as('cust').cancelOrder(dropped.id, 'Changed my mind');
      await w.as('cust').deletePrescription(unused.id);
      expect(w.db.find(Col.prescriptions, unused.id), isNull);
    });
  });

  group('money with riders', () {
    int cash() => balanceOf(w.db, 'ride1', LedgerKind.cash);
    int owed() => balanceOf(w.db, 'ride1', LedgerKind.earning);

    test('cash can be handed over in parts, but never more than was collected', () async {
      await refused(w, 'bad-input', () => shop.settleCash('ride1', Money.of(1)));
      final o = await deliver(await w.as('cust').placeOrder(w.draft({'para': 2})));
      expect(cash(), o.bill.total.minor);
      await shop.settleCash('ride1', Money.of(10));
      expect(cash(), o.bill.total.minor - 1000);
      final rest = o.bill.total - Money.of(10);
      await refused(w, 'bad-input', () => shop.settleCash('ride1', rest + const Money(1)));
      await refused(w, 'bad-input', () => shop.settleCash('ride1', Money.zero));
      await refused(w, 'bad-input', () => shop.settleCash('ride1', Money.of(-5)));
      await w.as('boss').settleCash('ride1', rest);
      expect(cash(), 0);
      await refused(w, 'bad-input', () => shop.settleCash('ride1', const Money(1)));
      expect(audit(), [
        'Received cash: ₹10 from Person ride1',
        'Received cash: $rest from Person ride1',
      ]);
      expect(notices().last, ('ride1', '$rest cash received by the shop', Paths.riderEarnings));
    });

    test('pay is limited to what the shop owes', () async {
      await refused(w, 'bad-input', () => shop.payRider('ride1', Money.of(1)));
      final o = await deliver(
        await w.as('cust').placeOrder(w.draft({'para': 1}, pay: PayMethod.upi, tip: Money.of(20))),
      );
      final earned = o.riderPay + Money.of(20);
      expect(owed(), earned.minor);
      expect(cash(), 0, reason: 'paid by UPI');
      await refused(w, 'bad-input', () => shop.payRider('ride1', earned + const Money(1)));
      await refused(w, 'bad-input', () => shop.payRider('ride1', Money.zero));
      await refused(w, 'bad-input', () => shop.payRider('ride1', Money.of(-1)));
      await shop.payRider('ride1', Money.of(20));
      await shop.payRider('ride1', o.riderPay);
      expect(owed(), 0);
      expect(audit().last, 'Paid a rider: ${o.riderPay} to Person ride1');
      expect(notices().last, ('ride1', 'You were paid ${o.riderPay}', Paths.riderEarnings));
    });

    test('is only for riders, and still works after one was blocked', () async {
      for (final id in ['cust', 'shop1', 'boss', 'made-up', '']) {
        await refused(w, 'not-found', () => shop.settleCash(id, Money.of(1)));
        await refused(w, 'not-found', () => shop.payRider(id, Money.of(1)));
      }
      final o = await deliver(await w.as('cust').placeOrder(w.draft({'para': 1})));
      await w.as('boss').setUserStatus('ride1', UserStatus.blocked);
      await shop.settleCash('ride1', o.bill.total);
      await shop.payRider('ride1', o.riderPay);
      expect((cash(), owed()), (0, 0));
    });
  });
}
