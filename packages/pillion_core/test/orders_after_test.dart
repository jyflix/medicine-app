import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Sales over the counter, and what customers say afterwards.
void main() {
  late World w;
  late Rpc cust, shop;
  setUp(() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
  });

  group('a sale over the counter', () {
    const twoPara = [CartItem(productId: 'para', qty: 2)];

    test('is paid, done and off the shelf at once', () async {
      w.setShop(
        (s) => s.copyWith(
          expressFee: Money.of(20),
          handlingFee: Money.of(5),
          minOrder: Money.of(500),
          open: false,
        ),
      );
      final sale = await shop.counterSale(
        items: twoPara,
        method: PayMethod.upi,
        customerName: ' Asha ',
        customerPhone: '9888888888',
      );
      final o = w.order(sale.id);
      expect(o.isCounter, isTrue);
      expect(
        (o.status, o.payStatus, o.payMethod),
        (OrderStatus.delivered, PayStatus.paid, PayMethod.upi),
      );
      expect((o.customer.id, o.customer.name, o.customer.phone), ('', 'Asha', '9888888888'));
      expect(o.bill.total, Money.of(80), reason: 'No delivery, no fees, no smallest order');
      expect(o.lines.single.packed, isTrue);
      expect(o.number, 'P-1001');
      expect(o.events.single.byUserId, 'shop1');
      expect(w.product('para').stockOn(w.time), 18);
      expect(w.product('para').sold, 2);
      expect(w.db.all(Col.ledger), isEmpty);
      expect(w.db.all(Col.notices), isEmpty);
    });

    test('may be larger than an order from the app, but not than the shelf', () async {
      await shop.counterSale(
        items: const [CartItem(productId: 'para', qty: 15)],
        method: PayMethod.cash,
      );
      final fault = await w.refuses(
        'out-of-stock',
        () => shop.counterSale(
          items: const [CartItem(productId: 'para', qty: 6)],
          method: PayMethod.cash,
        ),
      );
      expect(fault.message, 'Only 5 of para left.');
    });

    test('of a prescription medicine needs the paper checked', () async {
      Future<Order> sell({bool checked = false}) => shop.counterSale(
        items: const [
          CartItem(productId: 'amox', qty: 1),
          CartItem(productId: 'para', qty: 1),
        ],
        method: PayMethod.cash,
        rxChecked: checked,
      );
      final fault = await w.refuses('needs-rx', sell);
      expect(fault.message, contains('paper prescription'));
      await sell(checked: true);
      expect(w.product('amox').stockOn(w.time), 9);
    });

    test('without a name is to a walk-in customer', () async {
      final sale = await shop.counterSale(items: twoPara, method: PayMethod.card);
      expect(sale.customer.name, 'Walk-in customer');
    });

    test('is refused when it makes no sense', () async {
      await w.refuses('empty', () => shop.counterSale(items: const [], method: PayMethod.cash));
      await w.refuses(
        'bad-input',
        () => shop.counterSale(
          items: const [CartItem(productId: 'para', qty: 0)],
          method: PayMethod.cash,
        ),
      );
      await w.refuses(
        'bad-input',
        () => shop.counterSale(items: twoPara, method: PayMethod.wallet),
      );
      await w.refuses(
        'bad-input',
        () => shop.counterSale(items: twoPara, method: PayMethod.cash, customerName: 'x' * 61),
      );
      w.db.put(Col.products, w.product('para').copyWith(active: false));
      await w.refuses(
        'out-of-stock',
        () => shop.counterSale(items: twoPara, method: PayMethod.cash),
      );
    });

    test('cannot be delivered, cancelled or changed afterwards', () async {
      final sale = await w.as('boss').counterSale(items: twoPara, method: PayMethod.cash);
      await w.refuses('wrong-step', () => shop.cancelOrder(sale.id, 'Oops'));
      await w.refuses('wrong-step', () => shop.acceptOrder(sale.id));
      await w.refuses('wrong-step', () => shop.assignRider(sale.id, 'ride1'));
      await w.refuses('wrong-step', () => shop.failDelivery(sale.id, 'Oops'));
      await w.refuses('wrong-step', () => shop.markPaid(sale.id, PayMethod.upi));
      await w.refuses('wrong-step', () => shop.dropLine(sale.id, 'para'));
      await w.refuses('gone', () => w.as('ride1').takeJob(sale.id));
      await w.refuses('not-found', () => cust.rateOrder(sale.id, shopStars: 5, riderStars: 5));
    });
  });

  group('rating an order', () {
    test('counts towards the rider’s average', () async {
      for (final (stars, average) in [(5, 5.0), (2, 3.5), (3, 10 / 3)]) {
        final o = await w.orderAt(OrderStatus.delivered);
        await cust.rateOrder(o.id, shopStars: 4, riderStars: stars, comment: ' Fine ');
        final rating = w.order(o.id).rating!;
        expect((rating.shopStars, rating.riderStars, rating.comment), (4, stars, 'Fine'));
        expect(rating.at, w.time);
        expect(w.user('ride1').rider!.rating, closeTo(average, 1e-9));
      }
      expect(w.user('ride1').rider!.ratingCount, 3);
      expect(w.user('ride2').rider!.ratingCount, 0);
      final next = await w.orderAt(OrderStatus.accepted);
      expect(next.rider!.rating, closeTo(10 / 3, 1e-9));
    });

    test('happens once, after delivery, with one to five stars', () async {
      final open = await w.orderAt(OrderStatus.arrived);
      await w.refuses('wrong-step', () => cust.rateOrder(open.id, shopStars: 5, riderStars: 5));
      final failed = await w.orderAt(OrderStatus.returned);
      await w.refuses('wrong-step', () => cust.rateOrder(failed.id, shopStars: 5, riderStars: 5));
      final o = await w.orderAt(OrderStatus.delivered);
      for (final (shopStars, riderStars) in [(0, 5), (6, 5), (5, 0), (5, 6), (-1, -1)]) {
        await w.refuses(
          'bad-input',
          () => cust.rateOrder(o.id, shopStars: shopStars, riderStars: riderStars),
        );
      }
      await cust.rateOrder(o.id, shopStars: 1, riderStars: 1);
      final fault = await w.refuses(
        'done',
        () => cust.rateOrder(o.id, shopStars: 5, riderStars: 5),
      );
      expect(fault.message, contains('already rated'));
    });

    test('still works when the rider has left', () async {
      final o = await w.orderAt(OrderStatus.delivered);
      w.db.remove(Col.users, 'ride1');
      await cust.rateOrder(o.id, shopStars: 5, riderStars: 5);
      expect(w.order(o.id).rating!.shopStars, 5);
    });
  });

  group('reviewing a product', () {
    test('needs a delivered order with that product in it', () async {
      Future<void> review([String id = 'para']) => cust.reviewProduct(id, stars: 5);
      await w.refuses('not-bought', review);
      await w.orderAt(OrderStatus.arrived);
      await w.refuses('not-bought', review);
      await w.orderAt(OrderStatus.returned);
      await w.refuses('not-bought', review);
      final o = await w.orderAt(OrderStatus.delivered);
      await w.refuses('not-bought', () => review('amox'));
      await w.refuses('not-bought', () => w.as('other').reviewProduct('para', stars: 5));
      await w.refuses('not-found', () => review('gone'));
      await review();
      expect(w.order(o.id).status, OrderStatus.delivered);
    });

    test('is not possible for an item that was taken off the order', () async {
      final o = await cust.placeOrder(w.draft({'para': 1, 'amox': 1}, rx: await w.prescription()));
      await shop.dropLine(o.id, 'amox');
      await w.advance(o.id, OrderStatus.delivered);
      await w.refuses('not-bought', () => cust.reviewProduct('amox', stars: 1));
    });

    test('shows the average of what everyone says', () async {
      await w.orderAt(OrderStatus.delivered);
      await cust.reviewProduct('para', stars: 4, text: ' Works ');
      w.db.put(
        Col.addresses,
        w.db.get(Col.addresses, 'home').copyWith(id: 'theirs', userId: 'other'),
      );
      await w.orderAt(
        OrderStatus.delivered,
        of: w.draft({'para': 1}, address: 'theirs'),
        by: 'other',
      );
      await w.as('other').reviewProduct('para', stars: 1);
      expect(w.product('para').rating, 2.5);
      expect(w.product('para').ratingCount, 2);
      final mine = w.db.all(Col.reviews).first;
      expect((mine.text, mine.userName), ('Works', 'Person cust'));
      for (final stars in [0, 6]) {
        await w.refuses('bad-input', () => cust.reviewProduct('para', stars: stars));
      }
      await w.refuses('bad-input', () => cust.reviewProduct('para', stars: 5, text: 'x' * 501));
    });

    test('again replaces the first one, and stays hidden if it was hidden', () async {
      await w.orderAt(OrderStatus.delivered);
      await cust.reviewProduct('para', stars: 1, text: 'Something rude');
      final first = w.db.all(Col.reviews).single;
      await cust.reviewProduct('para', stars: 2, text: 'Something rude');
      final second = w.db.all(Col.reviews).single;
      expect((second.id, second.stars), (first.id, 2));
      expect(w.product('para').ratingCount, 1);

      await w.as('boss').setReviewHidden(first.id, true);
      expect((w.product('para').rating, w.product('para').ratingCount), (0, 0));
      await cust.reviewProduct('para', stars: 1, text: 'Something rude again');
      expect(w.db.all(Col.reviews).single.hidden, isTrue);
      expect((w.product('para').rating, w.product('para').ratingCount), (0, 0));
      await w.as('boss').setReviewHidden(first.id, false);
      expect((w.product('para').rating, w.product('para').ratingCount), (1, 1));
    });
  });
}
