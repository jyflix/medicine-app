import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Batches that a maker calls back: nobody gets packs of them any more, and whoever has some at
/// home is told.
void main() {
  late World w;
  late Rpc shop;
  setUp(() {
    w = World();
    shop = w.as('shop1');
  });

  const why = 'Some strips have the wrong label';
  Future<void> recall({String batchNo = 'B1', String id = 'para'}) =>
      shop.recallBatch(id, batchNo, why);
  Future<void> restock({String batchNo = 'B2', String id = 'para', int qty = 10}) =>
      shop.addStock(id, StockBatch(batchNo: batchNo, expiry: DateTime(2027, 9), qty: qty));

  StockBatch batch(String no, {String of = 'para'}) =>
      w.product(of).batches.firstWhere((b) => b.batchNo == no);
  Map<String, int> packs(String orderId, {String of = 'para'}) => {
    for (final l in w.order(orderId).lines)
      if (l.productId == of)
        for (final b in l.batches) b.batchNo: b.qty,
  };
  Future<Order> sale(int qty, {String name = '', String phone = ''}) => shop.counterSale(
    items: [CartItem(productId: 'para', qty: qty)],
    method: PayMethod.cash,
    customerName: name,
    customerPhone: phone,
  );

  group('a recalled batch', () {
    test('counts for nothing, and the rest of the shelf goes on', () async {
      await restock();
      await recall();
      final row = batch('B1');
      expect((row.qty, row.recalled!.reason, row.recalled!.at), (20, why, w.time));
      expect(w.product('para').stockOn(w.time), 10);
      final o = await w.orderAt(OrderStatus.placed, of: w.draft({'para': 3}));
      final s = await sale(2);
      expect(
        [packs(o.id), packs(s.id)],
        [
          {'B2': 3},
          {'B2': 2},
        ],
      );
      await w.refuses('out-of-stock', () => w.as('cust').placeOrder(w.draft({'para': 6})));
      await w.refuses('out-of-stock', () => sale(6));
      expect(batch('B1').qty, 20);
    });

    test('is not about to run out either, and does not have to be sold first', () async {
      w.addProduct('balm', price: 70, mrp: 80, stock: 5, expiry: DateTime(2026, 7));
      expect(batch('B1', of: 'balm').expiresWithin(w.time, 60), isTrue);
      await recall(id: 'balm');
      expect(batch('B1', of: 'balm').expiresWithin(w.time, 60), isFalse);
      expect(w.product('balm').isLowOn(w.time), isTrue);
    });

    test('keeps what comes back, so that it is never sold again', () async {
      final o = await w.orderAt(OrderStatus.accepted);
      final s = await sale(18);
      expect(w.product('para').batches, isEmpty);
      await recall();
      expect(batch('B1').qty, 0);
      await shop.cancelOrder(o.id, 'We ran out');
      await shop.cancelOrder(s.id, 'Rung up wrongly');
      expect(batch('B1').qty, 20);
      expect(w.product('para').stockOn(w.time), 0);
    });

    test('is the same one when older records have its number in small letters', () async {
      final p = w.product('para'), old = p.batches.single.copyWith(batchNo: 'b1', qty: 2);
      w.db.put(Col.products, p.copyWith(batches: [old]));
      final o = await w.orderAt(OrderStatus.accepted);
      await recall();
      await shop.cancelOrder(o.id, 'We ran out');
      expect(w.product('para').batches.single.qty, 2);
      expect(w.product('para').stockOn(w.time), 0);
    });

    test('stays when it is counted to nothing, until it is out of date', () async {
      await recall();
      await shop.adjustStock('para', 'B1', 0, 'Sent back to the maker');
      expect(batch('B1').recalled, isNotNull);
      w.time = DateTime(2027, 7);
      await shop.adjustStock('para', 'B1', 0, 'Out of date');
      expect(w.product('para').batches, isEmpty);
    });

    test('takes no new stock', () async {
      await recall();
      final fault = await w.refuses('recalled', () => restock(batchNo: 'b1'));
      expect(fault.message, 'Batch B1 is recalled. Do not sell these packs.');
    });

    test('only comes from a recall, whatever a phone sends along with new stock', () async {
      final forged = {
        'batchNo': 'B9',
        'expiry': DateTime(2027, 9).millisecondsSinceEpoch,
        'qty': 5,
        'recalled': {
          'reason': 'x',
          'at': 0,
          'told': ['x'],
        },
      };
      await shop.call('addStock', {'id': 'para', 'batch': forged});
      expect(batch('B9').recalled, isNull);
      final added = await shop.saveProduct(
        w.product('para').copyWith(id: '', batches: [StockBatch.fromJson(forged)]),
      );
      expect(added.batches.single.recalled, isNull);
    });

    test('survives being saved', () async {
      await sale(2);
      await recall();
      await shop.setTold('para', 'B1', w.db.all(Col.orders).single.id, true);
      final saved = jsonEncode(w.db.toJson());
      expect(jsonEncode(Db.fromJson(asJson(jsonDecode(saved))).toJson()), saved);
    });
  });

  group('recalling', () {
    test('works for a batch that is sold out, but not for one that was never here', () async {
      await w.orderAt(OrderStatus.delivered);
      await shop.adjustStock('para', 'B1', 0, 'Broken');
      await recall(batchNo: ' b1 ');
      expect((batch('B1').qty, batch('B1').expiry), (0, DateTime(2027, 6, 30)));
      final fault = await w.refuses('not-found', () => recall(batchNo: 'B7'));
      expect(fault.message, 'Batch B7 was never in stock. Check the number.');
    });

    test('needs a reason, and happens once', () async {
      final fault = await w.refuses('bad-input', () => shop.recallBatch('para', 'B1', ' '));
      expect(fault.message, 'Enter a reason.');
      await w.refuses('bad-input', () => recall(batchNo: ' '));
      await w.refuses('wrong-step', () => shop.undoRecall('para', 'B1'));
      await recall();
      await w.refuses('wrong-step', recall);
    });

    test('is written down', () async {
      final o = await w.orderAt(OrderStatus.accepted);
      await recall();
      await restock();
      await shop.swapBatch(o.id, 'para');
      await shop.undoRecall('para', 'B1');
      final trail = w.db.all(Col.audit).map((a) => (a.action, a.details, a.subjectId));
      expect(
        trail,
        containsAllInOrder([
          ('Recalled a batch', 'para, batch B1. $why', null),
          ('Swapped a batch', '2 × para, ${o.number}: B1 for B2', o.id),
          ('Took back a recall', 'para, batch B1', null),
        ]),
      );
    });

    test('reaches the rest of the staff, who may have a pack in their hands', () async {
      w.addUser('shop2', Role.shopkeeper, '9000000013');
      await recall();
      for (final id in ['shop2', 'boss']) {
        final n = w.notices(id).single;
        expect((n.title, n.body), ('Batch B1 recalled', 'para. Take it off the shelf. $why'));
        expect(n.route, Paths.shopProduct('para'));
      }
      expect(w.notices('shop1'), isEmpty);
      await w.as('shop2').undoRecall('para', 'B1');
      final undone = w.notices('boss').single;
      expect(
        (undone.title, undone.body),
        ('Recall of batch B1 undone', 'para can go back on the shelf.'),
      );
    });
  });

  group('an order that has packs of it', () {
    List<Notice> held(String userId, Order o) => [
      for (final n in w.notices(userId))
        if (n.title == '${o.number} has recalled packs') n,
    ];

    test('is not packed until they are swapped', () async {
      final o = await w.orderAt(OrderStatus.accepted);
      await shop.setLinePacked(o.id, 'para', true);
      await recall();
      final news = held('shop1', o).single;
      expect(news.body, 'para, batch B1. Swap the packs or cancel the order.');
      expect(news.route, Paths.shopOrder(o.id));

      final fault = await w.refuses('recalled', () => shop.packOrder(o.id));
      expect(
        fault.message,
        'Batch B1 of para is recalled. Swap it for another batch, or cancel the order.',
      );
      await shop.setLinePacked(o.id, 'para', false);
      await w.refuses('recalled', () => shop.setLinePacked(o.id, 'para', true));

      final none = await w.refuses('out-of-stock', () => shop.swapBatch(o.id, 'para'));
      expect(none.message, 'There is no other batch of para on the shelf. Cancel the order.');
      await restock(qty: 1);
      final few = await w.refuses('out-of-stock', () => shop.swapBatch(o.id, 'para'));
      expect(few.message, startsWith('Only 1 of para left in other batches.'));
      await restock(qty: 4);
      final bill = w.order(o.id).bill;
      await shop.swapBatch(o.id, 'para');
      expect(packs(o.id), {'B2': 2});
      expect((batch('B1').qty, batch('B2').qty), (20, 3));
      expect(w.order(o.id).bill.toJson(), bill.toJson());
      expect(held('shop1', o), isEmpty);

      await w.refuses('not-packed', () => shop.packOrder(o.id));
      await shop.setLinePacked(o.id, 'para', true);
      await shop.packOrder(o.id);
    });

    test('swaps only those packs', () async {
      await shop.adjustStock('para', 'B1', 1, 'Counted');
      await restock();
      final o = await w.orderAt(OrderStatus.accepted, of: w.draft({'para': 3}));
      expect(packs(o.id), {'B1': 1, 'B2': 2});
      await recall();
      await shop.swapBatch(o.id, 'para');
      expect(packs(o.id), {'B2': 3});
      // Twice, from two phones.
      final before = w.everything;
      await shop.swapBatch(o.id, 'para');
      expect(w.everything, before);
    });

    test('can do without the item, and the packs stay in the shop', () async {
      w.addProduct('soap', price: 30, mrp: 30, stock: 5);
      final o = await w.orderAt(OrderStatus.accepted, of: w.draft({'para': 2, 'soap': 1}));
      await recall();
      expect(held('shop1', o).single.body, endsWith('Swap the packs or remove the item.'));
      final fault = await w.refuses('recalled', () => shop.setLinePacked(o.id, 'para', true));
      expect(fault.message, endsWith('Swap it for another batch, or take it off the order.'));
      await shop.dropLine(o.id, 'para');
      expect(batch('B1').qty, 20);
      expect(held('shop1', o), isEmpty);
      await w.advance(o.id, OrderStatus.delivered);
    });

    test('can be cancelled', () async {
      final o = await w.orderAt(OrderStatus.placed);
      await recall();
      await w.as('cust').cancelOrder(o.id, 'Changed my mind');
      expect(held('shop1', o), isEmpty);
    });

    test('is not collected, and the bag is opened to swap them', () async {
      final o = await w.orderAt(OrderStatus.packed);
      await recall();
      final fault = await w.refuses('recalled', () => w.as('ride1').pickUp(o.id, o.pickupCode!));
      expect(
        fault.message,
        'Batch B1 of para is recalled. Leave it here and ask the shop to look at it.',
      );
      await restock();
      await shop.swapBatch(o.id, 'para');
      await w.advance(o.id, OrderStatus.delivered);
      expect(packs(o.id), {'B2': 2});
    });

    test('is brought back when it is on the road', () async {
      w.addUser('shop2', Role.shopkeeper, '9000000013');
      final road = await w.orderAt(OrderStatus.pickedUp);
      final door = await w.orderAt(OrderStatus.arrived);
      await recall();
      for (final o in [road, door]) {
        final told = w.notices('ride1').lastWhere((n) => n.route == Paths.riderJob(o.id));
        expect(told.title, 'Bring ${o.number} back to the shop');
        // It stays on their phone when the job is over, and what was in the bag does not.
        expect(told.body, isNot(contains('para')));
        for (final id in ['shop1', 'shop2']) {
          expect(held(id, o).single.body, endsWith('Person ride1 was told to bring it back.'));
        }
      }
      final left = await w.refuses('wrong-step', () => shop.swapBatch(road.id, 'para'));
      expect(left.message, '${road.number} is already on the way.');
      final fault = await w.refuses(
        'recalled',
        () => w.as('ride1').deliver(door.id, door.deliveryCode!),
      );
      expect(
        fault.message,
        endsWith(
          'Do not hand it over. Bring the bag back to the shop. If the customer has it already, '
          'call the shop.',
        ),
      );
      for (final o in [road, door]) {
        await w.as('ride1').failDelivery(o.id, 'The shop called it back');
        expect([...held('shop1', o), ...held('shop2', o)], isEmpty);
        expect(w.notices('ride1').where((n) => n.title.startsWith('Bring ${o.number}')), isEmpty);
        await shop.bagIsBack(o.id);
      }
      expect(batch('B1').qty, 20);
      expect(w.product('para').stockOn(w.time), 0);
    });

    test('and that the customer has by then is closed by the shop', () async {
      w.setShop((s) => s.copyWith(pointsPer100: 2));
      final o = await w.orderAt(
        OrderStatus.pickedUp,
        of: w.draft({'para': 3}, pay: PayMethod.cash, tip: Money.of(20)),
      );
      final fine = await w.refuses('wrong-step', () => shop.deliver(o.id, ''));
      expect(fine.message, 'Person ride1 closes ${o.number} with the code from the customer.');
      await recall();
      await w.refuses('denied', () => w.as('help').deliver(o.id, ''));
      await shop.deliver(o.id, '', paidBy: PayMethod.cash);

      final done = w.order(o.id);
      expect((done.status, done.payStatus), (OrderStatus.delivered, PayStatus.paid));
      expect(
        [for (final e in done.events.skip(done.events.length - 2)) (e.status, e.byUserId)],
        [(OrderStatus.arrived, 'shop1'), (OrderStatus.delivered, 'shop1')],
      );
      final due = o.bill.payable;
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), due.minor);
      expect(balanceOf(w.db, 'ride1', LedgerKind.earning), (o.riderPay + o.bill.tip).minor);
      expect(w.points('cust'), 2);

      // Everybody hears what to do next, and nothing that is over by now.
      expect(held('shop1', o), isEmpty);
      final rider = w.notices('ride1').last;
      expect(
        (rider.title, rider.body),
        ('The shop closed ${o.number}', 'The customer has the bag. You are paid for the trip.'),
      );
      expect(w.notices('ride1').where((n) => n.title.startsWith('Bring ')), isEmpty);
      expect(
        [for (final n in w.notices('cust').reversed.take(2)) n.title],
        ['Stop taking para from batch B1', 'Order ${o.number} delivered'],
      );
      expect((await shop.whoGotBatch('para', 'B1')).single.orderId, o.id);
      final last = w.db.all(Col.audit).last;
      expect(
        (last.action, last.details),
        ('Marked an order as delivered', '${o.number}. $due in cash at the door'),
      );
      await w.refuses('wrong-step', () => shop.deliver(o.id, ''));
    });

    test('says so on every phone that has it', () async {
      final o = await w.orderAt(OrderStatus.pickedUp);
      final waits = await w.orderAt(OrderStatus.packed, rider: null);
      await recall();
      bool seen(String userId, Order o) {
        final user = w.user(userId);
        return (viewOf((id: user.id, role: user.role), Col.orders, w.order(o.id))! as Order)
            .hasRecalled;
      }

      for (final id in ['cust', 'shop1', 'boss', 'help', 'ride1']) {
        expect(seen(id, o), isTrue, reason: id);
      }
      expect(seen('ride2', waits), isFalse, reason: 'What is in the bag is not for everybody');
    });
  });

  group('whoever has packs at home', () {
    List<Notice> news(String userId) => [
      for (final n in w.notices(userId))
        if (n.title.contains('batch')) n,
    ];

    test('is told once, however often they bought it', () async {
      await w.orderAt(OrderStatus.delivered);
      final last = await w.orderAt(OrderStatus.delivered);
      w.addProduct('soap', price: 30, mrp: 30, stock: 5);
      await w.orderAt(OrderStatus.delivered, of: w.draft({'soap': 1}));
      await recall();
      final n = news('cust').single;
      expect(n.title, 'Stop taking para from batch B1');
      expect(
        n.body,
        'Check the batch number on the pack. Ask our pharmacist what to do, or bring the pack '
        'back. Reason: $why',
      );
      expect((n.kind, n.route, n.read), (NoticeKind.order, Paths.customerOrder(last.id), false));
      expect(news('other'), isEmpty);
    });

    test('is not told when another batch went into the bag, or none in the end', () async {
      await w.orderAt(OrderStatus.returned);
      await restock();
      await shop.adjustStock('para', 'B1', 0, 'Counted');
      await w.orderAt(OrderStatus.delivered);
      await restock(batchNo: 'B1');
      await recall();
      expect(news('cust'), isEmpty);
    });

    test('is not told to take a cream', () async {
      w.db.put(Col.products, w.product('para').copyWith(form: DosageForm.cream));
      await w.orderAt(OrderStatus.delivered);
      await recall();
      expect(news('cust').single.title, 'Stop using para from batch B1');
    });

    test('is on a list, with those who bought it at the counter', () async {
      final sent = await w.orderAt(OrderStatus.delivered);
      w.time = w.time.add(const Duration(days: 200));
      final called = await sale(3, name: 'Meera Iyer', phone: '55501 23456');
      w.time = w.time.add(const Duration(minutes: 1));
      final nobody = await sale(1);
      await w.orderAt(OrderStatus.accepted);
      final undone = await sale(1, name: 'Dev');
      await shop.cancelOrder(undone.id, 'Rung up wrongly');

      Future<List<Object>> who() async => [
        for (final b in await shop.whoGotBatch('para', 'b1'))
          (b.number, b.name, b.phone, b.qty, b.told),
      ];
      expect(await who(), [
        (nobody.number, 'Walk-in customer', '', 1, Told.no),
        (called.number, 'Meera Iyer', '55501 23456', 3, Told.no),
        (sent.number, 'Cust', '9000000001', 2, Told.no),
      ]);
      await recall();
      final [first, second, third] = await shop.whoGotBatch('para', 'B1');
      expect([first.told, second.told, third.told], [Told.no, Told.no, Told.sent]);
      expect((third.orderId, third.at), (sent.id, sent.timeOf(OrderStatus.delivered)));

      await shop.setTold('para', 'B1', called.id, true);
      await w.as('cust').readNotices();
      expect(
        [for (final b in await shop.whoGotBatch('para', 'B1')) b.told],
        [Told.no, Told.yes, Told.yes],
      );
      await shop.setTold('para', 'B1', called.id, false);
      expect((await shop.whoGotBatch('para', 'B1'))[1].told, Told.no);
      expect(await shop.whoGotBatch('para', 'B7'), isEmpty);
    });

    test('is only ticked off when they got packs of it', () async {
      final o = await w.orderAt(OrderStatus.accepted);
      final s = await sale(1);
      await w.refuses('wrong-step', () => shop.setTold('para', 'B1', s.id, true));
      await recall();
      await w.refuses('not-found', () => shop.setTold('para', 'B1', o.id, true));
      await w.refuses('not-found', () => shop.setTold('para', 'B1', 'x', true));
    });

    test('is nobody else’s business', () async {
      await w.orderAt(OrderStatus.delivered);
      final s = await sale(1, name: 'Meera Iyer', phone: '55501 23456');
      await recall();
      await shop.setTold('para', 'B1', s.id, true);
      for (final id in ['cust', 'other', 'ride1', 'help']) {
        await w.refuses('denied', () => w.as(id).whoGotBatch('para', 'B1'));
        final phone = Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)));
        final text = jsonEncode(phone.toJson());
        expect(text, allOf(isNot(contains('Meera')), isNot(contains(s.id))), reason: id);
        expect(text.contains(why), id == 'cust', reason: 'Only who got packs hears why: $id');
      }
    });

    test('stays unknown once they have left', () async {
      final o = await w.orderAt(OrderStatus.delivered);
      await shop.recallBatch('para', 'B1', 'Ring Asha, 90000 00001, about the label');
      await w.as('cust').deleteAccount('secret1');
      final b = (await shop.whoGotBatch('para', 'B1')).single;
      expect((b.orderId, b.name, b.phone, b.told), (o.id, formerCustomer, '', Told.no));
      expect(batch('B1').recalled!.reason, 'Ring Asha, $formerCustomer, about the label');
    });
  });

  group('the wrong batch', () {
    test('goes back on sale, and everybody who was told hears of it', () async {
      await w.orderAt(OrderStatus.delivered);
      final waits = await w.orderAt(OrderStatus.packed);
      final road = await w.orderAt(OrderStatus.arrived);
      await recall();
      await shop.undoRecall('para', 'B1');
      expect(batch('B1').recalled, isNull);
      expect(w.product('para').stockOn(w.time), 14);

      final news = w.notices('cust').where((n) => n.title.contains('batch')).single;
      expect((news.title, news.read), ('para from batch B1 is not recalled', false));
      expect(news.body, startsWith('Sorry, our earlier message was a mistake.'));
      expect(w.notices('shop1').where((n) => n.title.contains('recalled')), isEmpty);
      final job = w.notices('ride1').lastWhere((n) => n.route == Paths.riderJob(road.id));
      expect(
        (job.title, job.body),
        ('You can deliver ${road.number}', 'The recall was a mistake.'),
      );
      expect(w.notices('ride1').where((n) => n.title.startsWith('Bring')), isEmpty);

      await w.advance(waits.id, OrderStatus.delivered);
      await w.advance(road.id, OrderStatus.delivered);
    });

    test('leaves no empty row behind', () async {
      await sale(20);
      await recall();
      await shop.undoRecall('para', 'B1');
      expect(w.product('para').batches, isEmpty);
    });

    test('does not free an order that has packs of the right one', () async {
      w.addProduct('soap', price: 30, mrp: 30, stock: 5);
      final o = await w.orderAt(OrderStatus.arrived, of: w.draft({'para': 1, 'soap': 1}));
      await recall();
      await recall(id: 'soap');
      await shop.undoRecall('para', 'B1');
      expect(w.notices('ride1').last.title, 'Bring ${o.number} back to the shop');
      await w.refuses('recalled', () => w.as('ride1').deliver(o.id, o.deliveryCode!));
      expect(
        w.notices('shop1').where((n) => n.title == '${o.number} has recalled packs'),
        hasLength(1),
      );
    });

    test('can be recalled again, for good this time', () async {
      await w.orderAt(OrderStatus.delivered);
      await recall();
      await w.as('cust').readNotices();
      await shop.undoRecall('para', 'B1');
      await recall();
      final news = w.notices('cust').where((n) => n.title.contains('batch')).single;
      expect((news.title, news.read), ('Stop taking para from batch B1', false));
    });
  });
}
