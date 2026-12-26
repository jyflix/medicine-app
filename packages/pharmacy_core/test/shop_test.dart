import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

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

  test('the shutter opens and closes, and each change is logged once', () async {
    await shop.setShopOpen(true);
    expect(audit(), isEmpty, reason: 'it was open already');
    await shop.setShopOpen(false);
    await w.as('boss').setShopOpen(false);
    await w.as('boss').setShopOpen(true);
    expect(w.db.shop.open, isTrue);
    expect(audit(), ['Closed the shop: ', 'Opened the shop: ']);
  });

  test('on a day off the shutter opens the shop for that day', () async {
    // It is a Monday.
    w.db.put(Col.settings, w.db.shop.copyWith(closedWeekdays: const [DateTime.monday]));
    void later(int days) => w.time = w.time.add(Duration(days: days));
    bool isUp() => w.db.shop.shutterUpOn(w.time);
    expect(isUp(), isFalse);
    await shop.setShopOpen(false);
    expect(audit(), isEmpty, reason: 'it is closed already');
    await shop.setShopOpen(true);
    await shop.setShopOpen(true);
    expect([isUp(), w.db.shop.openOn(w.time)], [true, true]);
    await shop.setShopOpen(false);
    expect(isUp(), isFalse);
    expect(audit(), ['Opened the shop: For one day', 'Closed the shop: ']);

    later(1);
    expect(isUp(), isTrue, reason: 'nobody has to think of it on Tuesday');
    await shop.setShopOpen(false);
    later(6);
    await shop.setShopOpen(true);
    later(1);
    expect(isUp(), isTrue, reason: 'it was pulled up again');
    later(6);
    expect(isUp(), isFalse, reason: 'that was for one Monday');
    await shop.setShopOpen(true);
    expect(w.db.shop.openDates, [DateTime(2026, 6, 29)]);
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
      for (final bad in [
        form(name: ' '),
        form(price: 30.01),
        // A barcode scanned into the wrong field.
        form(mrp: 8901234567890),
        form(category: 'gone'),
        form(category: ''),
        form().copyWith(pack: ' '),
        form().copyWith(photo: () => 'data:image/png;base64,${'A' * 5000}'),
        form(batches: [batch('B1', 0)]),
        form(batches: [batch(' ', 5)]),
      ]) {
        await w.refuses('bad-input', () => shop.saveProduct(bad));
      }
      final uses = [for (var i = 0; i < 21; i++) 'Use $i'];
      await w.refuses('too-many', () => shop.saveProduct(form().copyWith(uses: uses)));
      await w.refuses(
        'expired',
        () => shop.saveProduct(form(batches: [batch('B1', 5, DateTime(2026, 6, 14))])),
      );
      await shop.saveProduct(form(price: 30).copyWith(uses: uses.sublist(1)));
    });

    test('is refused when parts are missing', () async {
      for (final key in ['name', 'salt', 'maker', 'categoryId', 'form', 'pack', 'mrp', 'price']) {
        await w.refuses('bad-input', () => shop.call('saveProduct', form().toJson()..remove(key)));
      }
      final json = form().toJson()..['price'] = 28.5;
      await w.refuses('bad-input', () => shop.call('saveProduct', json));
    });
  });

  group('a medicine that a doctor chooses', () {
    Future<Review> praised() async {
      await w.orderAt(OrderStatus.delivered);
      await w.as('cust').reviewProduct('para', stars: 4, text: 'Works');
      await w
          .as('boss')
          .savePromo(const Promo(id: '', title: 'Fever', body: '', target: 'product:para'));
      return w.db.all(Col.reviews).single;
    }

    test('has no stars, no banner and no place on the front page', () async {
      final boss = w.as('boss'), review = await praised();
      final saved = await shop.saveProduct(
        w.product('para').copyWith(schedule: Schedule.h, featured: true),
      );
      expect((saved.rating, saved.ratingCount, saved.featured), (0, 0, false));
      expect(w.db.get(Col.reviews, review.id).hidden, isTrue);
      expect(w.db.all(Col.promos).single.active, isFalse);
      expect(audit(), [
        'Changed a prescription rule: para now needs a prescription',
        'Took down a banner: Fever. What it leads to needs a prescription',
      ]);
      await w.refuses('not-rated', () => boss.setReviewHidden(review.id, false));

      // Somebody had only tapped the wrong list.
      await shop.saveProduct(saved.copyWith(schedule: Schedule.none));
      await boss.setReviewHidden(review.id, false);
      expect((w.product('para').rating, w.product('para').ratingCount), (4, 1));
    });

    test('loses the praise that older books have for it', () async {
      final review = await praised();
      w.db.put(Col.products, w.product('para').copyWith(schedule: Schedule.h));
      w.engine.tick();
      expect((w.product('para').rating, w.product('para').ratingCount), (0, 0));
      expect(w.db.get(Col.reviews, review.id).hidden, isTrue);
      expect(w.db.all(Col.promos).single.active, isFalse);
    });
  });

  group('editing a product', () {
    test('never touches stock, sales or ratings', () async {
      await w.orderAt(OrderStatus.delivered);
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

    test('says from which age it is, and what else people call it', () async {
      Product para() => w.product('para');
      await shop.saveProduct(
        para().copyWith(fromYears: () => 12, alsoKnownAs: ['Crocin', ' ', 'crocin ', 'Dolo']),
      );
      expect('${para().fromYears}, ${para().alsoKnownAs}', '12, [Crocin, Dolo]');
      // An app from before these were there sends neither.
      final old = para().copyWith(about: 'For fever').toJson()
        ..remove('fromYears')
        ..remove('alsoKnownAs');
      await shop.call('saveProduct', old);
      expect(para().about, 'For fever');
      expect('${para().fromYears}, ${para().alsoKnownAs}', '12, [Crocin, Dolo]');

      for (final age in [0, -3, 22]) {
        final wrong = para().copyWith(fromYears: () => age);
        await w.refuses('bad-input', () => shop.saveProduct(wrong));
      }
      // With a prescription the doctor decides, whatever was typed before.
      await shop.saveProduct(para().copyWith(needsRx: true));
      expect(para().fromYears, isNull);
      await shop.saveProduct(para().copyWith(needsRx: false, alsoKnownAs: []));
      expect(para().toJson().keys, isNot(anyElement(anyOf('fromYears', 'alsoKnownAs'))));
    });

    test('needs a product that exists', () async {
      await w.refuses(
        'not-found',
        () => shop.saveProduct(w.product('para').copyWith(id: 'made-up')),
      );
      await w.refuses('not-found', () => shop.setProductActive('made-up', true));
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
      await w.refuses('out-of-stock', () => w.as('cust').placeOrder(w.draft({'para': 1})));
    });

    test('keeps every barcode on one product', () async {
      Future<Product> scan(String id, String? code) =>
          shop.saveProduct(w.product(id).copyWith(barcode: () => code));
      await scan('para', '8901234567890');
      await scan('para', '8901234567890');
      await w.refuses('taken', () => scan('amox', '8901234567890'));
      await w.refuses('taken', () => scan('amox', ' 8901234567890 '));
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
      await w.refuses('bad-input', () => add(batch('', 5)));
      await w.refuses('expired', () => add(batch('B2', 5, DateTime(2026, 6, 14, 23, 59))));
      await w.refuses('bad-input', () => add(batch('B2', 5, DateTime(2062, 6, 30))));
      // One batch has one expiry date. Mixing them would hide the sooner one.
      await w.refuses('bad-input', () => add(batch('b1', 5, DateTime(2027, 5, 31))));
      await w.refuses('not-found', () => shop.addStock('made-up', batch('B1', 5)));
      // Today is the last day it can be sold.
      await add(batch('B2', 5, DateTime(2026, 6, 15)));
      expect(w.product('para').stockOn(w.time), 25);
      await w.refuses('bad-input', () => add(batch('B3', 5, DateTime(2042))));
      await add(batch('B3', 5, DateTime(2041, 12, 31)));
      await shop.adjustStock('para', 'B3', 0, 'Sent back');
      expect(w.product('para').stockOn(DateTime(2026, 6, 16)), 20);
    });

    test('has room for a hundred batches of one product', () async {
      final many = [for (var i = 1; i <= 101; i++) batch('X$i', 5)];
      Future<Product> add(List<StockBatch> batches) =>
          shop.saveProduct(w.product('para').copyWith(id: '', batches: batches));
      await w.refuses('too-many', () => add(many));
      final p = await add(many.sublist(1));
      await w.refuses('too-many', () => shop.addStock(p.id, batch('Y', 5)));
      await shop.addStock(p.id, batch('X2', 5));
      await shop.adjustStock(p.id, 'X3', 0, 'Counted');
      await shop.addStock(p.id, batch('Y', 5));
      expect(w.product(p.id).batches, hasLength(100));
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
      await w.refuses('bad-input', () => fix('B1', 5, ' '));
      await w.refuses('not-found', () => fix('B9', 5));
      await w.refuses('not-found', () => shop.adjustStock('made-up', 'B1', 5, 'Count'));
    });

    test('that has expired is off sale and can be thrown away', () async {
      w.time = DateTime(2027, 7, 1, 11);
      expect(w.product('para').stockOn(w.time), 0);
      await w.refuses('out-of-stock', () => w.as('cust').placeOrder(w.draft({'para': 1})));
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
      final one = await w.refuses('in-use', () => shop.deleteCategory(added.id));
      expect(one.message, 'Move its 1 product first.');
      await shop.saveProduct(w.product('amox').copyWith(categoryId: added.id));
      final two = await w.refuses('in-use', () => shop.deleteCategory(added.id));
      expect(two.message, 'Move its 2 products first.');
      await shop.saveProduct(w.product('amox').copyWith(categoryId: 'cat'));
      await shop.saveProduct(w.product('para').copyWith(categoryId: 'cat'));
      await shop.deleteCategory(added.id);
      expect(w.db.all(Col.categories).single.id, 'cat');
    });

    test('need a name of their own', () async {
      Future<void> save(String name, {String id = ''}) =>
          shop.saveCategory(Category(id: id, name: name));
      await w.refuses('bad-input', () => save(' '));
      await w.refuses('taken', () => save(' EVERYDAY'));
      await w.refuses('not-found', () => save('Skin', id: 'made-up'));
      await w.refuses('not-found', () => shop.deleteCategory('made-up'));
      await save('Every day', id: 'cat');
    });

    test('count products that are off sale too', () async {
      await shop.setProductActive('para', false);
      await shop.setProductActive('amox', false);
      await w.refuses('in-use', () => shop.deleteCategory('cat'));
    });

    test('take the banners that lead to them down when they go', () async {
      await shop.saveCategory(const Category(id: '', name: 'Monsoon'));
      final gone = w.db.all(Col.categories).last.id;
      for (final target in ['category:$gone', 'category:cat', '']) {
        await w.as('boss').savePromo(Promo(id: '', title: 'To $target', body: '', target: target));
      }
      await shop.deleteCategory(gone);
      expect([for (final p in w.db.all(Col.promos)) p.active], [false, true, true]);
      expect(audit(), ['Took down a banner: To category:$gone. What it led to is gone']);
      final old = w.db.all(Col.promos).first;
      await w.refuses('bad-input', () => w.as('boss').savePromo(old.copyWith(active: true)));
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
      await w.refuses('bad-input', () => send([]));
      await w.refuses('bad-input', () => send(['', ' ']));
      await w.refuses('bad-input', () => send([for (var i = 0; i < 6; i++) 'pic_$i']));
      await w.refuses('bad-input', () => send(['data:image/png;base64,${'A' * 5000}']));
      await w.refuses('bad-input', () => send(['pic_1'], name: ' '));
      await send([for (var i = 0; i < 5; i++) 'pic_$i']);
    });

    test('cannot flood the shop', () async {
      final sent = [for (var i = 0; i < 10; i++) await add()];
      await w.refuses('too-many', add);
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
      await w.refuses('bad-input', () => shop.reviewPrescription(sent.id, approve: false));
      await w.refuses(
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
      await w.refuses('bad-input', () => approve(days: 0));
      await w.refuses('bad-input', () => approve(days: 366));
      await w.refuses(
        'not-found',
        () => approve(basket: const [CartItem(productId: 'made-up', qty: 1)]),
      );
      await w.refuses(
        'bad-input',
        () => approve(basket: const [CartItem(productId: 'para', qty: 0)]),
      );
      await w.refuses(
        'too-many',
        () => approve(basket: const [CartItem(productId: 'para', qty: 11)]),
      );
      w.db.put(Col.products, w.product('para').copyWith(id: 'dolo', name: 'Dolo'));
      await w.refuses(
        'too-many',
        () => approve(
          basket: const [
            CartItem(productId: 'para', qty: 6),
            CartItem(productId: 'dolo', qty: 5),
          ],
        ),
      );
      await shop.setProductActive('para', false);
      await w.refuses(
        'not-found',
        () => approve(basket: const [CartItem(productId: 'para', qty: 1)]),
      );
      await w.refuses('not-found', () => shop.reviewPrescription('made-up', approve: true));
    });

    test('need checking once, not once by every shopkeeper', () async {
      w.addUser('shop2', Role.shopkeeper, '9000000008');
      Iterable<String> toCheck(String user) => [
        for (final n in w.notices(user))
          if (!n.read) n.route,
      ];
      final sent = await add();
      final other = await add(user: 'other');
      await shop.reviewPrescription(sent.id, approve: false, note: 'Too dark');
      expect(toCheck('shop1'), [Paths.shopPrescription(other.id)]);
      expect(toCheck('shop2'), [Paths.shopPrescription(other.id)]);
      await w.as('shop2').reviewPrescription(sent.id, approve: true);
      expect(toCheck('cust'), hasLength(2), reason: 'the answers are still news to the customer');
    });

    test('are checked by a shopkeeper, not by an admin', () async {
      final sent = await add();
      await w.refuses('denied', () => w.as('boss').reviewPrescription(sent.id, approve: true));
    });

    test('cannot be turned down while their medicines are being packed', () async {
      final sent = await add();
      final o = await w.as('cust').placeOrder(w.draft({'amox': 1}, rx: sent.id));
      await shop.reviewPrescription(sent.id, approve: false, note: 'Is this yours?');
      await w.refuses('needs-rx', () => shop.acceptOrder(o.id));
      await shop.reviewPrescription(sent.id, approve: true);
      await shop.acceptOrder(o.id);
      Future<void> reject() => shop.reviewPrescription(sent.id, approve: false, note: 'Forged');
      await w.refuses('in-use', reject);
      await shop.setLinePacked(o.id, 'amox', true);
      await shop.packOrder(o.id);
      await w.refuses('in-use', reject);
      await shop.cancelOrder(o.id, 'The prescription is not real');
      await reject();
      expect(rx(sent.id).status, RxStatus.rejected);
    });

    test('can be deleted by their owner while nobody needs them', () async {
      final sent = await add();
      await w.refuses('not-found', () => w.as('other').deletePrescription(sent.id));
      await w.refuses('not-found', () => w.as('cust').deletePrescription('made-up'));
      await w.as('cust').deletePrescription(sent.id);
      expect(w.db.all(Col.prescriptions), isEmpty);
    });

    test('are kept while an order depends on them, and once it is dispensed', () async {
      final sent = await add();
      await shop.reviewPrescription(sent.id, approve: true);
      Future<Order> order() => w.as('cust').placeOrder(w.draft({'amox': 1}, rx: sent.id));

      final cancelled = await order();
      await w.refuses('in-use', () => w.as('cust').deletePrescription(sent.id));
      await w.as('cust').cancelOrder(cancelled.id, 'Changed my mind');

      final done = await order();
      await w.advance(done.id, OrderStatus.delivered);
      final fault = await w.refuses('in-use', () => w.as('cust').deletePrescription(sent.id));
      expect(fault.message, contains(done.number));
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
      await w.refuses('bad-input', () => shop.settleCash('ride1', Money.of(1)));
      final o = await w.orderAt(OrderStatus.delivered);
      expect(cash(), o.bill.total.minor);
      await shop.settleCash('ride1', Money.of(10));
      expect(cash(), o.bill.total.minor - 1000);
      final rest = o.bill.total - Money.of(10);
      await w.refuses('bad-input', () => shop.settleCash('ride1', rest + const Money(1)));
      await w.refuses('bad-input', () => shop.settleCash('ride1', Money.zero));
      await w.refuses('bad-input', () => shop.settleCash('ride1', Money.of(-5)));
      await w.as('boss').settleCash('ride1', rest);
      expect(cash(), 0);
      await w.refuses('bad-input', () => shop.settleCash('ride1', const Money(1)));
      expect(audit(), [
        'Received cash: ₹10 from Person ride1',
        'Received cash: $rest from Person ride1',
      ]);
      expect(notices().last, ('ride1', '$rest cash received by the shop', Paths.riderEarnings));
    });

    test('pay is limited to what the shop owes', () async {
      await w.refuses('bad-input', () => shop.payRider('ride1', Money.of(1)));
      final o = await w.orderAt(
        OrderStatus.delivered,
        of: w.draft({'para': 1}, pay: PayMethod.upi, tip: Money.of(20)),
      );
      final earned = o.riderPay + Money.of(20);
      expect(owed(), earned.minor);
      expect(cash(), 0, reason: 'paid by UPI');
      await w.refuses('bad-input', () => shop.payRider('ride1', earned + const Money(1)));
      await w.refuses('bad-input', () => shop.payRider('ride1', Money.zero));
      await w.refuses('bad-input', () => shop.payRider('ride1', Money.of(-1)));
      await shop.payRider('ride1', Money.of(20));
      await shop.payRider('ride1', o.riderPay);
      expect(owed(), 0);
      expect(audit().last, 'Paid a rider: ${o.riderPay} to Person ride1');
      expect(notices().last, ('ride1', 'You were paid ${o.riderPay}', Paths.riderEarnings));
    });

    test('pay says whether it left the drawer', () async {
      final o = await w.orderAt(OrderStatus.delivered);
      await shop.payRider('ride1', Money.of(5));
      await shop.payRider('ride1', Money.of(6), by: PayMethod.upi);
      expect(audit().last, 'Paid a rider: ₹6 by UPI to Person ride1');
      expect(notices().last.$2, 'You were paid ₹6 by UPI');
      await w.refuses('bad-input', () => shop.payRider('ride1', Money.of(1), by: PayMethod.card));
      // Phones from before this say nothing, and the drawer was the only way then.
      await shop.call('payRider', {'riderId': 'ride1', 'amount': 700});
      final paid = [for (final e in w.entries('ride1', LedgerKind.earning)) e.paidBy];
      expect(paid, [null, PayMethod.cash, PayMethod.upi, PayMethod.cash]);
      expect(owed(), o.riderPay.minor - 1800);
      final old = w.entries('ride1', LedgerKind.earning).last.toJson()..remove('paidBy');
      expect(LedgerEntry.fromJson(old).paidBy, null);
    });

    Future<void> settle({int more = 0, PayMethod by = PayMethod.cash}) =>
        shop.settleRider('ride1', cash: Money(cash() + more), pay: Money(owed()), by: by);

    test('both sums are settled in one step', () async {
      final o = await w.orderAt(OrderStatus.delivered);
      final total = o.bill.total, pay = o.riderPay;
      await settle();
      expect((cash(), owed()), (0, 0));
      expect(w.entries('ride1', LedgerKind.cash).last.title, 'Handed to Person');
      final out = w.entries('ride1', LedgerKind.earning).last;
      expect((out.title, out.paidBy), ('Paid out', PayMethod.cash));
      expect(audit(), [
        'Settled up with a rider: Person ride1: received $total, paid $pay in cash',
      ]);
      final told = w.notices('ride1').last;
      expect(
        (told.title, told.body, told.route),
        (
          'You settled up with the shop',
          'You handed in $total and were paid $pay in cash.',
          Paths.riderEarnings,
        ),
      );
    });

    test('settling twice, or for sums that are no longer right, changes nothing', () async {
      await w.orderAt(OrderStatus.delivered);
      final seen = (cash: Money(cash()), pay: Money(owed()));
      // The rider brings another bag to its door while the money is being counted.
      final next = await w.orderAt(OrderStatus.delivered);
      Future<void> late() => shop.settleRider('ride1', cash: seen.cash, pay: seen.pay);
      final fault = await w.refuses('changed', late);
      expect(
        fault.message,
        'Person has ${seen.cash + next.bill.total} and is owed ${seen.pay + next.riderPay} now. '
        'Check the sums and settle again.',
      );
      await w.refuses('changed', () => settle(more: 1));
      await w.refuses('changed', () => settle(more: -cash()));
      await settle(by: PayMethod.upi);
      expect(w.entries('ride1', LedgerKind.earning).last.paidBy, PayMethod.upi);
      expect(notices().last.$2, 'You settled up with the shop');
      final again = await w.refuses('changed', settle);
      expect(again.message, 'You and Person are even.');
      await w.refuses('changed', late);
    });

    test('one of the two sums can be nothing', () async {
      final o = await w.orderAt(OrderStatus.delivered);
      await shop.payRider('ride1', o.riderPay);
      await settle();
      expect(w.notices('ride1').last.body, 'You handed in ${o.bill.total}.');
      await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 1}, pay: PayMethod.upi));
      await settle(by: PayMethod.upi);
      expect(w.notices('ride1').last.body, startsWith('You were paid ₹'));
      expect(w.notices('ride1').last.body, endsWith(' by UPI.'));
      expect(audit().last, matches(r'^Settled up with a rider: Person ride1: paid ₹\S+ by UPI$'));
      expect((cash(), owed()), (0, 0));
    });

    test('says who gives what to whom', () {
      String words(int cash, int pay, [PayMethod by = PayMethod.cash]) =>
          settleWords('Faizan', cash: Money(cash), pay: Money(pay), by: by);
      expect(words(76900, 54234), 'Faizan gives you ₹226.66.');
      expect(words(20000, 54200), 'You give Faizan ₹342.');
      expect(words(0, 54200), 'You give Faizan ₹542.');
      expect(words(30000, 30000), 'Faizan keeps the ₹300. Then you are even.');
      expect(words(0, 0), 'You and Faizan are even.');
      const upi = PayMethod.upi;
      expect(words(76900, 54200, upi), 'Faizan gives you ₹769, and you send Faizan ₹542 by UPI.');
      expect(words(0, 54200, upi), 'You send Faizan ₹542 by UPI.');
      expect(words(76900, 0, upi), 'Faizan gives you ₹769.');
    });

    test('is only for riders, and still works after one was blocked', () async {
      for (final id in ['cust', 'shop1', 'boss', 'made-up', '']) {
        await w.refuses('not-found', () => shop.settleCash(id, Money.of(1)));
        await w.refuses('not-found', () => shop.payRider(id, Money.of(1)));
        await w.refuses(
          'not-found',
          () => shop.settleRider(id, cash: Money.of(1), pay: Money.zero),
        );
      }
      final o = await w.orderAt(OrderStatus.delivered);
      await w.as('boss').setUserStatus('ride1', UserStatus.blocked);
      await shop.settleCash('ride1', o.bill.total - Money.of(3));
      await shop.payRider('ride1', o.riderPay - Money.of(2));
      await shop.settleRider('ride1', cash: Money.of(3), pay: Money.of(2));
      expect((cash(), owed()), (0, 0));
    });
  });
}
