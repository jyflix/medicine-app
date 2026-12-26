import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Cash at the door: what the customer says they will pay with, and what happens to the rest.
void main() {
  late World w;
  late Rpc cust, shop, rider;
  setUp(() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
    rider = w.as('ride1');
  });

  Future<Order> place(
    int packs, {
    num? with_,
    PayMethod pay = PayMethod.cash,
    bool wallet = false,
  }) => cust.placeOrder(
    w.draft(
      {'para': packs},
      pay: pay,
      useWallet: wallet,
      payWith: with_ == null ? null : Money.of(with_),
    ),
  );

  int cash() => balanceOf(w.db, 'ride1', LedgerKind.cash);

  group('what they will pay with', () {
    test('is known to everybody who has to do with the bag', () async {
      final o = await place(2, with_: 500);
      expect((o.bill.payable, o.payWith), (Money.of(110), Money.of(500)));
      expect(o.changeToBring, Money.of(390));
      expect(o.changeWords, 'Take ₹390 change with you. They pay with ₹500.');
      await shop.acceptOrder(o.id);
      await shop.assignRider(o.id, 'ride1');
      await w.advance(o.id, OrderStatus.packed);
      final told = w.notices('ride1').last;
      expect((told.title, told.body), ('${o.number} is ready to collect', o.changeWords));
      for (final id in ['cust', 'shop1', 'boss', 'help', 'ride1']) {
        final seen = Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)));
        expect(seen.get(Col.orders, o.id).payWith, Money.of(500), reason: id);
      }
    });

    test('is nobody’s business before a rider has the job, or after it', () async {
      final o = await place(2, with_: 500);
      await shop.acceptOrder(o.id);
      Order seen() =>
          (Db()..apply(w.engine.snapshot((id: 'ride1', role: Role.rider)))).get(Col.orders, o.id);
      expect((seen().payWith, seen().changeWords), (null, null));
      await rider.takeJob(o.id);
      expect(seen().payWith, Money.of(500));
      await w.advance(o.id, OrderStatus.delivered);
      expect(seen().payWith, null);
    });

    test('has to cover the bill, and not by thousands', () async {
      final low = await w.refuses('bad-input', () => place(2, with_: 100));
      expect(low.message, '₹100 does not cover ₹110. Choose a larger amount.');
      final high = await w.refuses('bad-input', () => place(2, with_: 2111));
      expect(high.message, '₹2,111 is far more than ₹110. Choose an amount up to ₹2,110.');
      expect((await place(2, with_: 110)).changeToBring, Money.zero);
      expect((await place(2, with_: 2110)).changeToBring, Money.of(2000));
      await w.refuses('bad-input', () => place(1, with_: -500));
    });

    test('is about what is left after the wallet', () async {
      w.give('cust', LedgerKind.wallet, 6000);
      final o = await place(2, with_: 100, wallet: true);
      expect((o.bill.payable, o.changeToBring), (Money.of(50), Money.of(50)));
      w.give('cust', LedgerKind.wallet, 50000);
      expect((await place(2, with_: 100, wallet: true)).payWith, null, reason: 'all is paid');
    });

    test('means nothing when they do not pay in cash', () async {
      expect((await place(2, with_: 1, pay: PayMethod.upi)).payWith, null);
      expect((await place(2, with_: 1, pay: PayMethod.card)).payWith, null);
    });

    test('follows a bill that gets smaller, and is over once the money is in', () async {
      w.addProduct('soap', price: 60, mrp: 70, stock: 50);
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 1}, payWith: Money.of(200)));
      expect(o.changeToBring, Money.of(30));
      await shop.dropLine(o.id, 'soap');
      expect(w.order(o.id).changeToBring, Money.of(90));
      await shop.markPaid(o.id, PayMethod.upi);
      expect((w.order(o.id).changeToBring, w.order(o.id).changeWords), (Money.zero, null));
    });

    test('may never have been asked', () async {
      final o = await place(2);
      expect((o.payWith, o.changeToBring, o.changeWords), (null, Money.zero, null));
      expect(o.toJson(), isNot(contains('payWith')));
      expect(Order.fromJson(o.toJson()).payWith, null);
      expect(w.draft({'para': 1}).toJson(), isNot(contains('payWith')));
    });

    test('is chosen from what notes add up to', () {
      List<num> notes(num due) => [for (final m in notesFor(Money.of(due))) m.major];
      expect(notes(85), [100, 200, 500]);
      expect(notes(159), [200, 500]);
      expect(notes(341), [400, 500]);
      expect(notes(640), [700, 1000]);
      expect(notes(400), [500], reason: 'four hundred itself is no news');
      expect(notes(500), isEmpty);
      expect(notes(99.5), [100, 200, 500]);
      expect(notes(12340), [12400, 12500]);
      for (var due = 1; due < 3000; due += 7) {
        for (final n in notesFor(Money.of(due))) {
          expect(cashProblem(n, Money.of(due)), null, reason: '$n for $due');
        }
      }
      Money.symbol = r'$';
      addTearDown(() => Money.symbol = '₹');
      expect(notes(23.4), [30, 40, 50]);
    });
  });

  group('a rider without change', () {
    Future<Order> atDoor({num? with_, bool wallet = false}) async {
      final o = await place(2, with_: with_, wallet: wallet);
      await w.advance(o.id, OrderStatus.arrived);
      return w.order(o.id);
    }

    test('keeps the note, and the rest goes into the wallet', () async {
      final o = await atDoor(with_: 500);
      await rider.deliver(o.id, o.deliveryCode!, given: Money.of(500));
      expect(cash(), 50000, reason: 'They have the whole note');
      expect(w.wallet('cust'), Money.of(390));
      final entry = w.entries('cust', LedgerKind.wallet).single;
      expect((entry.title, entry.orderId), ('Change from ${o.number}', o.id));
      final told = w.notices('cust').last;
      expect(told.title, '${o.number} was delivered');
      expect(told.body, startsWith('Your change of ₹390 is in your wallet.'));
      final done = w.order(o.id);
      expect((done.payStatus, done.bill.payable), (PayStatus.paid, Money.of(110)));

      // The shop gets the note, and the customer can spend what is theirs.
      await shop.settleCash('ride1', Money.of(500));
      expect(cash(), 0);
      final next = await place(2, wallet: true);
      expect((next.bill.walletUsed, next.payStatus), (Money.of(110), PayStatus.paid));
    });

    test('is not the rule: exact money leaves no trace', () async {
      final o = await atDoor(with_: 500);
      await rider.deliver(o.id, o.deliveryCode!);
      expect((cash(), w.wallet('cust')), (11000, Money.zero));
      final exact = await atDoor();
      await rider.deliver(exact.id, exact.deliveryCode!, given: Money.of(110));
      expect((cash(), w.wallet('cust')), (22000, Money.zero));
      expect(w.notices('cust').last.body, 'How did we do? Tap to rate it.');
    });

    test('may get more than was announced, also from somebody who meant to pay by UPI', () async {
      final o = await w.orderAt(OrderStatus.arrived, of: w.draft({'para': 2}, pay: PayMethod.upi));
      await w.refuses(
        'bad-input',
        () => rider.deliver(o.id, o.deliveryCode!, given: Money.of(200)),
      );
      await rider.deliver(o.id, o.deliveryCode!, paidBy: PayMethod.cash, given: Money.of(200));
      expect((cash(), w.wallet('cust')), (20000, Money.of(90)));
    });

    test('reads what is wrong with the amount', () async {
      final o = await atDoor(with_: 500);
      Future<AppFault> give(num given) => w.refuses(
        'bad-input',
        () => rider.deliver(o.id, o.deliveryCode!, given: Money.of(given)),
      );
      expect((await give(100)).message, '₹100 does not cover ₹110. Choose a larger amount.');
      // One zero too many would be money nobody has.
      expect((await give(5000)).message, contains('Choose an amount up to ₹2,110.'));
      await w.refuses('bad-code', () => rider.deliver(o.id, '0', given: Money.of(500)));
      await rider.deliver(o.id, o.deliveryCode!, given: Money.of(500));
      // Sent once more, because the answer got lost on the way.
      await w.refuses(
        'wrong-step',
        () => rider.deliver(o.id, o.deliveryCode!, given: Money.of(500)),
      );
      expect((cash(), w.wallet('cust')), (50000, Money.of(390)));
    });

    test('hears that it is paid already', () async {
      final o = await atDoor(with_: 500);
      await shop.markPaid(o.id, PayMethod.upi);
      final fault = await w.refuses(
        'wrong-step',
        () => rider.deliver(o.id, o.deliveryCode!, given: Money.of(500)),
      );
      expect(fault.message, '${o.number} is already paid. Give the money back.');
      await rider.deliver(o.id, o.deliveryCode!);
      expect((cash(), w.wallet('cust')), (0, Money.zero));
    });

    test('gives it back in cash to somebody without an account', () async {
      final o = await atDoor(with_: 500);
      // An order that was taken over the phone has nobody's account behind it.
      w.db.put(
        Col.orders,
        w
            .order(o.id)
            .copyWith(
              customer: const Contact(id: '', name: 'Dev Anand', phone: '1'),
            ),
      );
      final fault = await w.refuses(
        'no-wallet',
        () => rider.deliver(o.id, o.deliveryCode!, given: Money.of(500)),
      );
      expect(fault.message, 'Dev Anand has no wallet with us. Give ₹390 back in cash.');
      await rider.deliver(o.id, o.deliveryCode!, given: Money.of(110));
      expect(cash(), 11000);
    });
  });
}
