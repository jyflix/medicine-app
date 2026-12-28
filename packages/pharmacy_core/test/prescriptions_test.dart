import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What a prescription is good for: the medicines a pharmacist found on it, and sometimes only
/// one order.
void main() {
  late World w;
  late Rpc cust, shop;
  setUp(() {
    w = World()
      ..addProduct('cefix', price: 90, mrp: 100, stock: 50, needsRx: true)
      ..addProduct('metfo', price: 40, mrp: 50, stock: 50, needsRx: true);
    cust = w.as('cust');
    shop = w.as('shop1');
  });

  Product? find(String id) => w.db.find(Col.products, id);

  Future<Order> order(String rx, List<String> of) =>
      cust.placeOrder(w.draft({for (final id in of) id: 1}, rx: rx));

  Future<String> refusal(Future<void> Function() call) async =>
      (await w.refuses('needs-rx', call)).message;

  /// The latest news of the customer.
  (String title, String body) news() {
    final last = w.notices('cust').last;
    return (last.title, last.body);
  }

  bool isAsked(Order o) =>
      w.notices('cust').any((n) => n.title == '${o.number} needs another prescription');

  group('a prescription is good for', () {
    test('what the pharmacist found on it, and nothing else', () async {
      final rx = await w.prescription();
      final o = await order(rx, ['amox', 'cefix']);
      expect(w.rxNeed(o), RxNeed.check);
      expect([for (final l in uncovered(o, w.rx(rx), find)) l.productId], ['cefix']);
      expect(
        await refusal(() => shop.acceptOrder(o.id)),
        'Look for cefix on the prescription first.',
      );
      expect(
        await refusal(() => w.as('boss').acceptOrder(o.id)),
        'A shopkeeper has to check the prescription first.',
      );

      final before = w.notices('cust').length;
      await shop.reviewPrescription(rx, approve: true);
      expect(w.rx(rx).covers, unorderedEquals(['amox', 'cefix']));
      expect(w.notices('cust'), hasLength(before), reason: 'for them it just goes on');
      await w.advance(o.id, OrderStatus.delivered);

      // Buying it again needs no second look.
      await shop.acceptOrder((await order(rx, ['cefix'])).id);
    });

    test('the medicines in the basket that the pharmacist prepared', () async {
      final rx = await w.prescription(approve: null);
      const basket = [CartItem(productId: 'amox', qty: 2), CartItem(productId: 'para', qty: 1)];
      await shop.reviewPrescription(rx, approve: true, suggested: basket);
      expect(w.rx(rx).covers, ['amox'], reason: 'the other one needs none');
      await shop.acceptOrder((await order(rx, ['amox', 'para'])).id);

      // Whatever comes out of the basket again may have been a slip.
      final next = await order(rx, ['amox']);
      await shop.reviewPrescription(rx, approve: true, suggested: const [], found: const {});
      await w.refuses('needs-rx', () => shop.acceptOrder(next.id));
    });

    test('the same medicine by another maker, but not in another strength', () async {
      void make(String id, String strength) => w.db.put(
        Col.products,
        w
            .product('amox')
            .copyWith(id: id, name: id, salt: 'Amoxicillin', maker: id, strength: strength),
      );
      make('amox', '500 mg');
      make('other', '500 mg');
      make('double', '1 g');
      final rx = await w.prescription();
      await shop.acceptOrder((await order(rx, ['other'])).id);
      final strong = await order(rx, ['double']);
      await w.refuses('needs-rx', () => shop.acceptOrder(strong.id));

      // When nobody wrote the strength down, a pharmacist has to look.
      make('amox', '');
      make('other', '');
      expect(w.rx(rx).lists('amox', find), isTrue);
      expect(w.rx(rx).lists('other', find), isFalse);
    });

    test('what the pharmacist saw, when another order came in meanwhile', () async {
      final rx = await w.prescription(approve: null);
      final first = await order(rx, ['amox']), late = await order(rx, ['cefix']);
      Order? waiting() => orderWaitingOn(w.rx(rx), w.db.all(Col.orders), find);
      expect(waiting()?.id, first.id);
      await shop.reviewPrescription(rx, approve: true, found: const {'amox': true});
      expect(waiting()?.id, late.id, reason: 'the first one can go on');
      await shop.acceptOrder(first.id);
      await w.refuses('needs-rx', () => shop.acceptOrder(late.id));
    });

    test('an order of its last day, however long that waits', () async {
      final rx = await w.prescription(approve: null);
      await shop.reviewPrescription(rx, approve: true, validDays: 1, found: const {'amox': true});
      w.time = DateTime(2026, 6, 16, 21, 59);
      final o = await order(rx, ['amox']);
      w.time = DateTime(2026, 6, 17, 8);
      expect(
        await refusal(() => order(rx, ['amox'])),
        'That prescription has expired. Please add a new one.',
      );
      await shop.acceptOrder(o.id);
    });

    test('nothing that a shopkeeper saw on paper at the counter', () async {
      final sale = await shop.counterSale(
        items: const [CartItem(productId: 'cefix', qty: 1)],
        method: PayMethod.cash,
        rxChecked: true,
      );
      expect(w.rxNeed(sale), RxNeed.nothing);
    });
  });

  group('a medicine that is not on it', () {
    test('needs another one, while the first stays good for the rest', () async {
      final rx = await w.prescription();
      final o = await order(rx, ['cefix']);
      await shop.reviewPrescription(rx, approve: false);
      final paper = w.rx(rx);
      expect((paper.status, paper.reviewNote), (RxStatus.approved, 'Checked'));
      expect(
        [paper.covers, paper.lacks],
        [
          ['amox'],
          ['cefix'],
        ],
      );
      const words = 'cefix is not on that prescription. Please add another one.';
      expect(news(), ('${o.number} needs another prescription', words));
      expect(w.notices('cust').last.route, Paths.customerOrder(o.id));
      expect(
        await refusal(() => shop.acceptOrder(o.id)),
        'The customer has to add another prescription first.',
      );
      expect(await refusal(() => cust.swapPrescription(o.id, rx)), words);
      expect(await refusal(() => order(rx, ['cefix'])), words);
      expect(
        await refusal(() => order(rx, ['cefix', 'amox'])),
        'cefix is not on that prescription. Order it separately, with another one.',
      );
      await shop.acceptOrder((await order(rx, ['amox'])).id);

      await cust.swapPrescription(o.id, await w.prescription(of: 'cefix'));
      expect(isAsked(o), isFalse, reason: 'they have done it');
      await shop.acceptOrder(o.id);
    });

    test('can be taken off the order, which goes on without it', () async {
      final rx = await w.prescription(approve: null);
      final o = await order(rx, ['amox', 'cefix', 'metfo']);
      const found = {'amox': true, 'cefix': false, 'metfo': false};
      await shop.reviewPrescription(rx, approve: true, found: found);
      expect(
        news().$2,
        'cefix and metfo are not on that prescription. '
        'Add one with everything on it, or ask us to take them off the order.',
      );
      await shop.dropLine(o.id, 'cefix');
      expect(news().$1, 'cefix is not on your prescription');
      expect(isAsked(o), isTrue);
      await shop.dropLine(o.id, 'metfo');
      expect(isAsked(o), isFalse);
      await shop.acceptOrder(o.id);
      await shop.dropLine((await order(rx, ['amox', 'para'])).id, 'amox');
      expect(news().$1, 'amox is out of stock');
    });

    test('goes back into stock when it is taken off, because nobody has taken it', () async {
      int stock(String id) => w.product(id).stock;
      final cefix = stock('cefix'), amox = stock('amox');
      final rx = await w.prescription(approve: null);
      final o = await order(rx, ['amox', 'cefix', 'para']);
      expect(stock('cefix'), cefix - 1);
      await shop.reviewPrescription(rx, approve: true, found: {'amox': true, 'cefix': false});
      await shop.dropLine(o.id, 'cefix');
      expect(stock('cefix'), cefix);
      // This one is on the paper, so it can only be missing on the shelf.
      await shop.dropLine(o.id, 'amox');
      expect(stock('amox'), amox - 1);
    });

    test('goes back into stock when the whole prescription is no good, too', () async {
      final before = w.product('amox').stock;
      final rx = await w.prescription(approve: null);
      final o = await order(rx, ['amox', 'para']);
      expect(w.product('amox').stock, before - 1);
      await shop.reviewPrescription(rx, approve: false, note: 'Too blurred');
      await shop.dropLine(o.id, 'amox');
      expect(w.product('amox').stock, before);
      expect(news().$1, 'amox is not covered by a prescription');
      await shop.acceptOrder(o.id);
    });

    test('may turn up at a second look', () async {
      final rx = await w.prescription();
      final o = await order(rx, ['cefix']);
      await shop.reviewPrescription(rx, approve: false);
      await shop.reviewPrescription(rx, approve: true);
      expect(w.rx(rx).covers, ['amox', 'cefix']);
      expect(w.rx(rx).lacks, isEmpty);
      expect(isAsked(o), isFalse);
      await shop.acceptOrder(o.id);
    });

    test('does not save a paper that is no good at all', () async {
      final rx = await w.prescription();
      final o = await order(rx, ['cefix']);
      Future<void> refuse([String? note]) =>
          shop.reviewPrescription(rx, approve: false, note: note, found: const {});
      await w.refuses('bad-input', refuse);
      await refuse('It was changed by hand');
      expect([w.rx(rx).status, w.rx(rx).covers], [RxStatus.rejected, isEmpty]);
      expect(news(), ('${o.number} needs another prescription', 'It was changed by hand'));
    });
  });

  group('one that is good for one order', () {
    test('goes with the one that waited for it', () async {
      final rx = await w.prescription(approve: null);
      final first = await order(rx, ['amox']), second = await order(rx, ['amox']);
      await shop.reviewPrescription(rx, approve: true, onceOnly: true);
      expect((w.rx(rx).usedOn, w.rx(rx).usableOn(w.time)), (first.number, false));
      final words =
          'That prescription was good for one order, and you used it for ${first.number}. '
          'Please add a new one.';
      expect(news(), ('${second.number} needs another prescription', words));
      await w.refuses('needs-rx', () => shop.acceptOrder(second.id));
      expect(await refusal(() => order(rx, ['amox'])), words);
      expect(await refusal(() => cust.swapPrescription(second.id, rx)), words);
      await w.advance(first.id, OrderStatus.delivered);
      expect(w.rx(rx).usedOn, first.number);
    });

    test('is free again when that comes to nothing', () async {
      final rx = await w.prescription(approve: null);
      await shop.reviewPrescription(rx, approve: true, onceOnly: true, found: const {'amox': true});
      String? usedOn() => w.rx(rx).usedOn;
      expect(usedOn(), isNull, reason: 'nobody has ordered on it');

      final cancelled = await order(rx, ['amox']);
      expect(usedOn(), cancelled.number);
      await cust.cancelOrder(cancelled.id, 'Changed my mind');
      expect(usedOn(), isNull);

      final returned = await order(rx, ['amox']);
      await w.advance(returned.id, OrderStatus.returned);
      expect(usedOn(), isNull);

      final dropped = await order(rx, ['amox', 'para']);
      expect(usedOn(), dropped.number);
      await shop.dropLine(dropped.id, 'amox');
      expect(usedOn(), isNull);

      final swapped = await order(rx, ['amox']);
      await cust.swapPrescription(swapped.id, await w.prescription());
      expect(usedOn(), isNull);
      await cust.swapPrescription(swapped.id, rx);
      expect(usedOn(), swapped.number);
    });

    test('goes to the next that waits when the first is cancelled', () async {
      final rx = await w.prescription(approve: null);
      final first = await order(rx, ['amox']), second = await order(rx, ['amox']);
      await shop.reviewPrescription(rx, approve: true, onceOnly: true);
      expect(isAsked(second), isTrue);
      await cust.cancelOrder(first.id, 'Changed my mind');
      expect((w.rx(rx).usedOn, isAsked(second)), (second.number, false));
      await shop.acceptOrder(second.id);
    });

    test('can be made good for longer', () async {
      final rx = await w.prescription(approve: null);
      await order(rx, ['amox']);
      await shop.reviewPrescription(rx, approve: true, onceOnly: true);
      await shop.reviewPrescription(rx, approve: true, onceOnly: false, validDays: 30);
      expect((w.rx(rx).usedOn, w.rx(rx).validUntil), (null, DateTime(2026, 7, 15)));
      await shop.acceptOrder((await order(rx, ['amox'])).id);
    });
  });

  test('the shop brings a medicine up again only while one is good for it', () async {
    bool again(String id) => mayOfferAgain(
      find(id)!,
      papers: w.db.all(Col.prescriptions),
      orders: w.db.all(Col.orders),
      find: find,
      now: w.time,
    );
    w.addProduct('cefi', price: 90, mrp: 100, stock: 50, schedule: Schedule.h1);
    expect([again('para'), again('amox'), again('cefi')], [true, false, false]);

    final rx = await w.prescription(approve: null);
    expect(again('amox'), isFalse, reason: 'nobody knows what is on it');
    final o = await order(rx, ['amox']);
    expect([again('amox'), again('metfo')], [true, false], reason: 'it waits with an order of it');
    await shop.reviewPrescription(
      rx,
      approve: true,
      onceOnly: true,
      found: const {'amox': true, 'cefi': true},
    );
    expect(again('amox'), isFalse, reason: 'that course was all of it');
    await shop.cancelOrder(o.id, 'No rider today');
    expect(again('amox'), isTrue);
    expect(again('cefi'), isFalse, reason: 'it is only handed over in the shop');

    w.time = w.time.add(const Duration(days: 400));
    expect(again('amox'), isFalse);
  });

  test('a second look changes nothing that it does not mention', () async {
    final rx = await w.prescription(approve: null);
    const basket = [CartItem(productId: 'amox', qty: 2)];
    await shop.reviewPrescription(
      rx,
      approve: true,
      note: 'After food',
      suggested: basket,
      validDays: 30,
    );
    w.time = w.time.add(const Duration(days: 10));
    await order(rx, ['cefix']);
    await shop.reviewPrescription(rx, approve: true);
    final paper = w.rx(rx);
    expect((paper.reviewNote, paper.validUntil), ('After food', DateTime(2026, 7, 15)));
    expect([for (final i in paper.suggested) (i.productId, i.qty)], [('amox', 2)]);
    expect(paper.covers, unorderedEquals(['amox', 'cefix']));

    w.time = w.time.add(const Duration(days: 40));
    await shop.reviewPrescription(rx, approve: true);
    expect(w.rx(rx).usableOn(w.time), isTrue, reason: 'one that had expired starts anew');
  });

  test('a new medicine on a known prescription is not forgotten', () async {
    w.addUser('shop2', Role.shopkeeper, '9000000008');
    final o = await order(await w.prescription(), ['cefix']);
    w.engine.vault.remove('shop1');
    for (final id in ['shop1', 'shop2']) {
      await w.as('boss').setUserStatus(id, UserStatus.blocked);
    }
    w.time = w.time.add(const Duration(minutes: 6));
    w.engine.tick();
    final last = w.notices('boss').last;
    expect(w.rxNeed(o), RxNeed.check);
    expect((last.title, last.route), ('A prescription is waiting', Paths.newStaff));
  });

  group('how to take it', () {
    Map<String, String> written(String rx) => {
      for (final MapEntry(key: id, value: d) in w.rx(rx).directions.entries) id: d.short,
    };

    test('reads like the paper, and the same in full', () {
      for (final (how, short, words) in const [
        (
          Directions(morning: 1, night: 1, meal: MealTiming.after, days: 5),
          '1-0-1, after food, 5 days',
          '1 in the morning and 1 at night, after food, for 5 days',
        ),
        (
          Directions(morning: 1, noon: 0.5, night: 2),
          '1-½-2',
          '1 in the morning, ½ at noon and 2 at night, every day',
        ),
        (Directions(noon: 1, days: 1), '0-1-0, 1 day', '1 at noon, for 1 day'),
        (Directions(note: '2 puffs when needed'), '2 puffs when needed', '2 puffs when needed'),
      ]) {
        expect((how.short, how.words), (short, words));
      }
    });

    test('is written down by the pharmacist, and stays until it is no longer true', () async {
      final rx = await w.prescription();
      expect(written(rx), isEmpty, reason: 'nobody has to');
      Future<void> write(Map<String, Directions>? how, {Map<String, bool>? found}) =>
          shop.reviewPrescription(rx, approve: true, directions: how, found: found);
      await write(const {'amox': Directions(morning: 1, days: 5), 'para': Directions(night: 0.5)});
      await write(const {'para': Directions(night: 1)});
      expect(written(rx), {'amox': '1-0-0, 5 days', 'para': '0-0-1'});
      await write(const {'para': Directions()});
      expect(written(rx), {'amox': '1-0-0, 5 days'}, reason: 'nothing at all takes it away');
      await write(null, found: {'amox': false});
      expect(written(rx), isEmpty, reason: 'it is not on the paper');
    });

    test('also holds for the same medicine by another maker', () async {
      w.db.put(Col.products, w.product('amox').copyWith(strength: '500 mg'));
      final rx = await w.prescription();
      final how = {'amox': const Directions(morning: 1)};
      await shop.reviewPrescription(rx, approve: true, directions: how);
      final twin = w.product('amox').copyWith(id: 'twin', maker: 'Another');
      Directions? on(String id) =>
          w.rx(rx).directionsFor(id, (id) => id == 'twin' ? twin : find(id));
      expect([on('amox')?.short, on('twin')?.short, on('para')], ['1-0-0', '1-0-0', null]);
    });

    test('is refused when it does not fit into a day', () async {
      final rx = await w.prescription(approve: null);
      Future<void> write(Json how, {String of = 'amox'}) =>
          w.as('shop1').call('reviewPrescription', {
            'id': rx,
            'approve': true,
            'directions': {of: how},
          });
      for (final wrong in const [
        {'morning': 3},
        {'noon': 0.25},
        {'night': -1},
        {'morning': 1, 'days': 0},
        {'morning': 1, 'days': 366},
      ]) {
        await w.refuses('bad-input', () => write(wrong));
      }
      await w.refuses('not-found', () => write(const {'morning': 1}, of: 'made-up'));
    });
  });

  group('one from before the shop wrote down what is on each', () {
    test('loads, and is saved as it was', () async {
      final json = w.rx(await w.prescription(approve: null)).toJson();
      expect(json.keys, isNot(anyOf(contains('covers'), contains('lacks'), contains('usedOn'))));
      final old = Prescription.fromJson(json);
      expect([old.covers, old.lacks, old.onceOnly, old.usedOn], [isEmpty, isEmpty, false, isNull]);
      expect(old.toJson(), json);
    });

    test('is good for its basket and for what was handed out on it', () async {
      final rx = await w.prescription();
      await w.advance((await order(rx, ['amox', 'para'])).id, OrderStatus.delivered);
      await cust.cancelOrder((await order(rx, ['cefix'])).id, 'Changed my mind');
      const basket = [CartItem(productId: 'metfo', qty: 1), CartItem(productId: 'para', qty: 1)];
      void forget() => w.db.put(
        Col.prescriptions,
        w.rx(rx).copyWith(covers: const [], lacks: const [], suggested: basket),
      );
      forget();
      w.engine.tick();
      expect(w.rx(rx).covers, unorderedEquals(['metfo', 'amox']));

      // From then on it is written down, and nobody has to guess again.
      forget();
      w.engine.tick();
      expect(w.rx(rx).covers, isEmpty);
    });

    test('does not stop an order that the shop has accepted', () async {
      final rx = await w.prescription();
      final o = await order(rx, ['amox']);
      await shop.acceptOrder(o.id);
      w.db.put(Col.prescriptions, w.rx(rx).copyWith(covers: const []));
      expect(w.rxNeed(w.order(o.id)), RxNeed.nothing);
      await w.as('ride1').takeJob(o.id);
      await w.advance(o.id, OrderStatus.delivered);
    });
  });
}
