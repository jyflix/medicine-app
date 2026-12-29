import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/mine.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/open_hours.dart';
import 'package:pharmacy/features/common/order_words.dart' show StoryWords, storyOf;
import 'package:pharmacy/features/common/pack_photo.dart';
import 'package:pharmacy/features/common/promo_pager.dart';
import 'package:pharmacy/features/common/shelf.dart';
import 'package:pharmacy/features/shop/glance.dart';
import 'package:pharmacy/features/shop/kept.dart';
import 'package:pharmacy/features/shop/match.dart';
import 'package:pharmacy/features/shop/reading.dart';
import 'package:pharmacy/features/shop/widgets/basket_bar.dart';
import 'package:pharmacy/features/shop/widgets/heart.dart';
import 'package:pharmacy/features/shop/widgets/home_header.dart';
import 'package:pharmacy/features/shop/widgets/live_order.dart';
import 'package:pharmacy/features/shop/widgets/product_card.dart';
import 'package:pharmacy/features/shop/widgets/shelf_grid.dart';
import 'package:pharmacy/features/shop/widgets/shelf_parts.dart';
import 'package:pharmacy/features/shop/widgets/ticket.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../kit/services_test.dart' show notedPng;
import '../support/app_harness.dart';
import '../support/words.dart';

const _parol = 'paracetamol-650';
const _cheapParol = 'paracetamol-650-suryanil';

Finder _stepper(String name) => find.byWidgetPredicate(
  (w) => w is QuantityStepper && w.name == name,
  description: 'stepper of $name',
);

/// The basket stepper of one product, whatever it is called.
Finder _stepperOf(String id) => find.descendant(
  of: find.byWidgetPredicate((w) => w is BasketStepper && w.product.id == id),
  matching: find.byType(QuantityStepper),
);

/// The words a screen reader gets for the basket bar, or null when it is away.
String? _bar(WidgetTester tester) {
  final spoken = find.bySemanticsLabel(RegExp('^View basket, '));
  return spoken.evaluate().isEmpty ? null : tester.getSemantics(spoken.first).label;
}

extension on TestApp {
  CartNotifier get cart => container.read(cartProvider.notifier);
  Map<String, int> get basket => container.read(cartProvider).items;

  Future<void> see(Finder what) async {
    final page = find.byType(CustomScrollView).last;
    for (var i = 0; i < 30 && what.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(page, const Offset(0, -220), warnIfMissed: false);
      await settle(200);
    }
    await settle(300);
  }

  Future<void> tap(Finder what) async {
    await tester.tap(what);
    await settle();
  }

  Future<void> back() => tap(find.bySemanticsLabel('Back').last);

  Future<void> type(String words) async {
    await tester.enterText(find.byType(TextField).last, words);
    await settle(600);
  }
}

void main() {
  Future<TestApp> open(
    WidgetTester tester,
    String path, {
    void Function(Db db)? prepare,
    bool lessMotion = false,
    DateTime? now,
  }) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerHome,
      prepare: prepare,
      lessMotion: lessMotion,
      now: now,
    );
    if (path != Paths.customerHome) await app.push(path);
    return app;
  }

  group('home', () {
    testWidgets('greets, shows the order on its way first and opens it', (tester) async {
      final app = await open(tester, Paths.customerHome);
      expect(find.text('Good morning, Ananya'), findsOneWidget);
      expect(find.text('Kiran has your bag'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Kiran has your bag')).dy,
        lessThan(tester.getTopLeft(find.text('Buy again')).dy),
      );
      await app.tap(find.text('Kiran has your bag'));
      expect(app.path, Paths.customerOrder(app.container.read(openOrdersProvider).first.id));
    });

    testWidgets('greets by the time of day, also after hours in a pocket', (tester) async {
      final app = await open(tester, Paths.customerHome);
      expect(find.text('Good morning, Ananya'), findsOneWidget);
      await app.putAway(const Duration(hours: 7));
      expect(find.text('Good morning, Ananya'), findsNothing);
      expect(find.text('Good evening, Ananya'), findsOneWidget);
    });

    testWidgets('the minutes count down, and the card goes when the order arrives', (tester) async {
      final app = await open(tester, Paths.customerHome);
      final order = app.container.read(openOrdersProvider).first;
      expect(find.bySemanticsLabel(RegExp('On the way, about 7 min')), findsOneWidget);
      await app.settle(61000);
      expect(find.bySemanticsLabel(RegExp('On the way, about 6 min')), findsOneWidget);

      double ridden() => tester.widget<OrderTrack>(find.byType(OrderTrack)).ride;
      final before = ridden();
      app.as(order.rider!.id, 'moveRider', {'at': order.path.last.toJson(), 'heading': 90});
      await app.settle();
      expect(ridden(), greaterThan(before));

      app.as(order.rider!.id, 'arrive', {'id': order.id});
      await app.settle();
      expect(find.textContaining('Your code for Kiran is'), findsOneWidget);
    });

    testWidgets('of many orders, the one that waits for the customer comes first', (tester) async {
      final app = await open(
        tester,
        Paths.customerHome,
        prepare: (db) {
          final order = db.all(Col.orders).firstWhere((o) => o.number == 'P-1440');
          final rx = db.all(Col.prescriptions).firstWhere((r) => r.userId == order.customer.id);
          db
            ..put(Col.prescriptions, rx.copyWith(status: RxStatus.rejected))
            ..put(Col.orders, order.copyWith(id: 'packed', status: OrderStatus.packed))
            ..put(
              Col.orders,
              order.copyWith(
                id: 'waiting',
                status: OrderStatus.placed,
                rider: () => null,
                riderAt: () => null,
                prescriptionId: () => rx.id,
                lines: [for (final line in order.lines) line.copyWith(needsRx: true)],
              ),
            );
        },
      );
      final waiting = find.bySemanticsLabel(RegExp('^We need another prescription'));
      expect(
        tester.getTopLeft(waiting).dy,
        lessThan(tester.getTopLeft(find.bySemanticsLabel(RegExp('^On the way, about 7 min'))).dy),
      );
      await app.tap(waiting);
      expect(app.path, Paths.customerOrder('waiting'));
      await app.back();
      await app.tap(find.text('1 more open order'));
      expect(app.path, Paths.customerOrders);
    });

    testWidgets('someone new sees no history, but what is popular', (tester) async {
      final app = await open(
        tester,
        Paths.customerHome,
        prepare: (db) => db.all(Col.orders).toList().forEach((o) => db.remove(Col.orders, o.id)),
      );
      expect(find.text('Buy again'), findsNothing);
      expect(find.text('Kiran has your bag'), findsNothing);
      await app.see(find.text('Popular'));
      expect(find.byType(ShelfGrid), findsOne);
      final shown = tester.widget<ShelfGrid>(find.byType(ShelfGrid));
      expect(shown.least, 6);
      final sixth = shown.products[5], seventh = shown.products[6];
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -3000));
      await app.settle();
      expect(_stepperOf(sixth.id), findsOne);
      expect(_stepperOf(seventh.id), findsNothing, reason: 'six are enough here');
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 700));
      await app.settle();
      await app.tap(
        find.descendant(
          of: find.ancestor(of: find.text('Popular'), matching: find.byType(SectionTitle)),
          matching: find.text('See all'),
        ),
      );
      expect(app.path, Paths.category('popular'));
      final all = app.container.read(popularProvider).length;
      expect(find.text('$all products'), findsOne);
      expect(find.text('No prescription'), findsNothing, reason: 'none of them needs one');
    });

    testWidgets('what a doctor chose comes up again while the prescription is good', (
      tester,
    ) async {
      final app = await open(tester, Paths.customerHome);
      List<String> again() => [
        for (final bought in app.container.read(buyAgainProvider))
          if (!bought.product.mayPromote) bought.product.id,
      ];
      expect(again(), contains('metformin-500'));
      app.as('usr_ravi', 'reviewPrescription', {
        'id': 'rx_ananya',
        'approve': false,
        'found': <String, bool>{},
        'note': 'The doctor has changed it.',
      });
      await app.settle();
      expect(again(), isEmpty);
      expect(find.text('Buy again'), findsOne, reason: 'they buy other things too');
    });

    testWidgets('the prescription card is there once, before the posters', (tester) async {
      final app = await open(tester, Paths.customerHome);
      expect(find.text('Buy again'), findsOne);
      final card = find.text('Have a prescription?');
      expect(
        tester.getTopLeft(card).dy,
        lessThan(tester.getTopLeft(find.byType(PromoPager, skipOffstage: false)).dy),
      );
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -200));
      await app.settle();
      await app.tap(card);
      expect(app.path, Paths.newPrescription);
      await app.back();
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -3000));
      await app.settle();
      expect(find.text('Popular'), findsNothing, reason: 'they have their own list');
      expect(card, findsNothing);
      expect(find.text('Good prices today').hitTestable(), findsOne, reason: 'the page ends here');
    });

    testWidgets('what has to be taken now stands above the order on its way', (tester) async {
      final app = await open(
        tester,
        Paths.customerHome,
        prepare: (db) => db.put(
          Col.reminders,
          Reminder(
            id: 'now',
            userId: demoIds[Role.customer]!,
            medicine: 'Vitamin C 500',
            times: const [11 * 60 + 20],
            startsOn: DateTime(2026, 6),
            createdAt: DateTime(2026, 6),
          ),
        ),
      );
      final due = find.textContaining('Vitamin C 500, now');
      expect(due, findsOne);
      expect(tester.getTopLeft(due).dy, lessThan(tester.getTopLeft(find.byType(OrderTrack)).dy));
      await app.tap(find.text('Take'));
      await app.settle(1500);
      expect(due, findsNothing);
      expect(
        app.all.all(Col.doses).where((d) => d.reminderId == 'now').single.state,
        DoseState.taken,
      );
      await app.settle(5000);
    });

    testWidgets('buying again is one tap, and the rest of the list unfolds', (tester) async {
      final app = await open(tester, Paths.customerHome);
      await app.tap(_stepper('Metformin 500').first);
      expect(app.basket, {'metformin-500': 1});
      expect(find.byType(ProductRow), findsNWidgets(2));
      await app.tap(find.text('Show all'));
      expect(find.byType(ProductRow).evaluate().length, greaterThan(4));
      await app.tap(find.text('Show less'));
      expect(find.byType(ProductRow), findsNWidgets(2));
    });

    testWidgets('a closed shop says so and what still works', (tester) async {
      final app = await open(tester, Paths.customerHome);
      expect(find.text('Closed for the moment'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Open now')), findsOne);
      app.as(app.person(Role.shopkeeper).id, 'setShopOpen', {'open': false});
      await app.settle();
      expect(find.text('Closed for the moment'), findsOneWidget);
      expect(find.text('You can still order and choose a time.'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Open now')), findsNothing, reason: 'said once');
    });

    testWidgets('a shop that nobody can order from yet says so', (tester) async {
      await open(
        tester,
        Paths.customerHome,
        prepare: (db) => db.put(Col.settings, db.shop.copyWith(at: const GeoPoint(0, 0))),
      );
      expect(find.text(notReadyTitle), findsOne);
      expect(find.text(notReadyBody), findsOne);
      expect(find.bySemanticsLabel(RegExp('Open now|outside our')), findsNothing);
    });

    testWidgets('says how soon a bag would be at this door', (tester) async {
      final app = await open(tester, Paths.customerHome);
      final shop = app.all.shop, addresses = app.container.read(addressesProvider);
      final [first, second, ...] = addresses;
      final near = aboutMinutesTo(shop, first), far = aboutMinutesTo(shop, second);
      expect(near, isNot(far));
      Finder says(int minutes) => find.bySemanticsLabel(RegExp('Open now, about $minutes min'));
      expect(says(near), findsOne);
      app.container
          .read(cartProvider.notifier)
          .change((c) => c.copyWith(addressId: () => second.id));
      await app.settle();
      expect(says(far), findsOne);
      expect(
        tester
            .widget<RollingNumber>(
              find
                  .descendant(of: find.byType(HomeHeader), matching: find.byType(RollingNumber))
                  .first,
            )
            .value,
        far,
      );
      // It is what checkout says too.
      app.cart.setQty(app.all.get(Col.products, 'metformin-500'), 1);
      await app.push(Paths.checkout);
      expect(find.textContaining('About $far min'), findsOne);
    });

    testWidgets('without an address it says how long the shop is open', (tester) async {
      void none(Db db) =>
          db.all(Col.addresses).toList().forEach((a) => db.remove(Col.addresses, a.id));
      final app = await open(tester, Paths.customerHome, prepare: none);
      expect(find.bySemanticsLabel('Add your address. Open day and night'), findsOne);
      final shop = app.all.shop;
      app.as(
        app.person(Role.admin).id,
        'saveSettings',
        shop.copyWith(opensAt: 8 * 60, closesAt: 22 * 60).toJson(),
      );
      await app.settle();
      expect(find.bySemanticsLabel('Add your address. Open until 10 pm'), findsOne);
    });

    testWidgets('from noon it says that the shop is closed tomorrow', (tester) async {
      // It is a Thursday.
      void off(Db db) => db.put(
        Col.settings,
        db.shop.copyWith(closedWeekdays: const [DateTime.friday], closesAt: 22 * 60),
      );
      final early = await open(tester, Paths.customerHome, prepare: off);
      final minutes = aboutMinutesTo(early.all.shop, early.all.get(Col.addresses, 'adr_home'));
      expect(find.bySemanticsLabel(RegExp('Open now, about $minutes min. Change')), findsOne);
      final noon = DateTime(2026, 6, 18, 12, 30);
      await open(tester, Paths.customerHome, prepare: off, now: noon);
      expect(
        find.bySemanticsLabel(RegExp('About $minutes min, closed tomorrow. Change')),
        findsOne,
      );
    });

    testWidgets('an address too far away is only that', (tester) async {
      await open(
        tester,
        Paths.customerHome,
        prepare: (db) {
          for (final a in db.all(Col.addresses).toList()) {
            db.put(Col.addresses, a.copyWith(at: GeoPoint(a.at.lat + 2, a.at.lng)));
          }
        },
      );
      expect(find.bySemanticsLabel(RegExp('outside our delivery area. Change')), findsOne);
    });

    testWidgets('its shelves are those anybody can buy from', (tester) async {
      final app = await open(tester, Paths.customerHome);
      final front = app.container.read(frontShelvesProvider);
      expect(front.map((c) => c.name), [
        'Pain & fever',
        'Cold & cough',
        'Stomach',
        'Skin & eyes',
        'Vitamins',
        'First aid',
        'Baby & mother',
        'Devices',
      ]);
    });

    testWidgets('the address capsule changes where it goes', (tester) async {
      final app = await open(tester, Paths.customerHome);
      final addresses = app.container.read(addressesProvider);
      final other = addresses.firstWhere((a) => a.label != 'Home');
      await app.tap(find.bySemanticsLabel(RegExp('^Deliver to Home')));
      await app.tap(find.text(other.label).last);
      expect(app.container.read(cartProvider).addressId, other.id);
      expect(find.bySemanticsLabel(RegExp('^Deliver to ${other.label}')), findsOneWidget);
    });

    testWidgets('all shelves are in a sheet and open their page', (tester) async {
      final app = await open(tester, Paths.customerHome);
      await app.see(find.text('Shop by need'));
      expect(find.text('Antibiotics'), findsNothing);
      await app.tap(
        find.descendant(
          of: find.ancestor(of: find.text('Shop by need'), matching: find.byType(SectionTitle)),
          matching: find.text('See all'),
        ),
      );
      expect(app.container.read(categoriesProvider).map((c) => c.id), contains('antibiotics'));
      await app.tap(find.text('Antibiotics'));
      expect(app.path, Paths.category('antibiotics'));
    });

    testWidgets('posters lead somewhere, and those that do not are left out', (tester) async {
      final app = await open(tester, Paths.customerHome);
      final before = app.container.read(promosProvider).length;
      final promo = app.all.all(Col.promos).firstWhere((p) => p.target.startsWith('product:'));
      final id = promo.target.split(':').last;
      app.as(app.person(Role.shopkeeper).id, 'setProductActive', {'id': id, 'active': false});
      await app.settle();
      expect(app.container.read(promosProvider).length, before - 1);
      await app.see(find.byType(PromoCard).first);
      await app.tap(find.byType(PromoCard).first);
      expect(app.path, Paths.offers);
    });

    testWidgets('a saved item that is back comes first, until it is hidden', (tester) async {
      const id = 'diaper-rash-cream-50';
      final app = await open(tester, Paths.product(id));
      await app.tap(find.text('Tell me'));
      expect(app.me.favourites, contains(id));
      expect(find.text('Saved'), findsWidgets);
      app.as(app.person(Role.shopkeeper).id, 'addStock', {
        'id': id,
        'batch': StockBatch(batchNo: 'NEW1', expiry: DateTime(2028), qty: 20).toJson(),
      });
      await app.settle(5000); // Until the message at the top has gone.
      await app.back();
      expect(find.text('Back in stock'), findsOneWidget);
      await app.tap(find.text('Hide'));
      expect(find.text('Back in stock'), findsNothing);
    });

    for (final text in const [1.0, 1.3, 1.5]) {
      testWidgets('tears no word when letters are $text times as large', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          size: const Size(360, 780),
          text: text,
          lessMotion: true,
        );
        final torn = <String>{};
        for (var i = 0; i < 12; i++) {
          torn.addAll(tornWords(tester, find.byType(Scaffold).last));
          await tester.dragFrom(const Offset(4, 600), const Offset(0, -400));
          await app.settle(200);
        }
        expect(torn, isEmpty);
      });
    }
  });

  group('the basket bar', () {
    testWidgets('comes with the first item, counts, and goes with the last', (tester) async {
      final app = await open(tester, Paths.customerHome);
      expect(_bar(tester), isNull);
      await app.tap(_stepper('Metformin 500').first);
      expect(_bar(tester), 'View basket, 1 pack, ₹25.70, ₹274 more for free delivery');
      app.cart.setQty(app.all.get(Col.products, 'metformin-500'), 0);
      await app.settle();
      expect(_bar(tester), isNull);
    });

    testWidgets('leaves as it was, and starts from nothing the next time', (tester) async {
      final app = await open(tester, Paths.customerHome);
      Iterable<Money> shown() => tester
          .widgetList<RollingMoney>(
            find.descendant(of: find.byType(BasketBar), matching: find.byType(RollingMoney)),
          )
          .map((r) => r.value);
      final product = app.all.get(Col.products, 'metformin-500');
      await app.tap(_stepper(product.name).first);
      expect(shown(), contains(product.price));
      app.cart.setQty(product, 0);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 40));
      expect(shown(), contains(product.price));
      await app.settle();
      expect(shown(), isEmpty);
      await tester.tap(_stepper(product.name).first);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 240));
      expect(shown(), contains(Money.zero));
      await app.settle(700);
      expect(shown(), contains(product.price));
    });

    testWidgets('holds back the news until the pack has landed', (tester) async {
      final app = await open(tester, Paths.customerHome);
      Finder shown(String words) =>
          find.descendant(of: find.byType(BasketBar), matching: find.bySemanticsLabel(words));
      await tester.tap(_stepper('Metformin 500').first);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 240));
      // It is up already and still says that nothing is in it.
      final rolling = tester.widgetList<RollingMoney>(
        find.descendant(of: find.byType(BasketBar), matching: find.byType(RollingMoney)),
      );
      expect(rolling.map((r) => r.value), contains(Money.zero));
      await app.settle(700);
      expect(
        tester
            .widgetList<RollingMoney>(
              find.descendant(of: find.byType(BasketBar), matching: find.byType(RollingMoney)),
            )
            .map((r) => r.value),
        contains(app.all.get(Col.products, 'metformin-500').price),
      );
      expect(shown('nothing'), findsNothing);
    });

    testWidgets('says when delivery is free and opens the basket', (tester) async {
      final app = await open(tester, Paths.customerHome);
      app.cart.setQty(app.all.get(Col.products, 'bp-monitor'), 1);
      await app.settle();
      expect(_bar(tester), endsWith('Free delivery'));
      expect(find.text('Free delivery'), findsOneWidget);
      await app.tap(find.byType(BasketBar).hitTestable());
      expect(app.path, Paths.cart);
    });

    testWidgets('stays the same with less movement', (tester) async {
      final app = await open(tester, Paths.customerHome, lessMotion: true);
      await tester.tap(_stepper('Metformin 500').first);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_bar(tester), 'View basket, 1 pack, ₹25.70, ₹274 more for free delivery');
      await app.settle();
    });

    testWidgets('wanting more than allowed says why', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('paracetamol');
      final product = app.all.get(Col.products, _parol);
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(tester.getCenter(_stepperOf(_parol)) + const Offset(36, 0));
        await app.settle(500);
      }
      expect(app.basket, {_parol: 2});
      await tester.tapAt(tester.getCenter(_stepperOf(_parol)) + const Offset(36, 0));
      await app.settle(500);
      expect(app.basket, {_parol: 2});
      expect(find.text(app.cart.whyNoMore(product)), findsOneWidget);
    });
  });

  group('search', () {
    testWidgets('opens from the home page and finds from the first letters', (tester) async {
      final app = await open(tester, Paths.customerHome);
      await app.tap(find.byType(SearchPill));
      expect(app.path, Paths.search);
      expect(tester.testTextInput.isVisible, isTrue);
      await app.type('metf');
      final found = app.container.read(foundProvider('metf'));
      expect(find.bySemanticsLabel('${found.length} products'), findsOneWidget);
      expect(find.byType(ProductRow).evaluate().length, found.length);
    });

    testWidgets('filters narrow it down and can be taken off again', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('fever');
      final all = app.container.read(foundProvider('fever'));
      final free = arrange(all, only: {ShelfFilter.noRx});
      expect(free.length, lessThan(all.length));
      await app.tap(find.text('No prescription'));
      expect(find.bySemanticsLabel('${free.length} products'), findsOneWidget);
      await app.type('metformin');
      expect(find.text('None of them fit'), findsOneWidget);
      await app.tap(find.textContaining('Show all'));
      expect(find.text('None of them fit'), findsNothing);
      expect(find.byType(ProductRow), findsWidgets);
    });

    testWidgets('forgives a slip and says so', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('paracetmol');
      expect(find.bySemanticsLabel(RegExp(r'^\d+ close match')), findsOneWidget);
    });

    testWidgets('a whole shelf turns up under its name', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('first aid');
      await app.tap(find.textContaining('See all'));
      expect(app.path, Paths.category('first-aid'));
    });

    testWidgets('remembers what led somewhere, and forgets on request', (tester) async {
      final app = await open(tester, Paths.search);
      List<String> recent() => app.container.read(recentSearchesProvider);
      await app.type('zzzzzz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await app.settle(300);
      expect(recent(), isEmpty);
      await app.type('metformin');
      await app.tap(find.byType(ProductRow).first);
      expect(app.path, Paths.product('metformin-500'));
      expect(recent(), ['metformin']);
      await app.back();
      await app.type('');
      await app.tap(find.text('Cough'));
      await tester.showKeyboard(find.byType(TextField));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await app.settle(300);
      expect(recent(), ['Cough', 'metformin']);
      await app.type('');
      await app.tap(find.bySemanticsLabel('Forget metformin'));
      expect(recent(), ['Cough']);
      await app.tap(find.text('Clear'));
      expect(recent(), isEmpty);
      expect(find.text('Searched before'), findsNothing);
    });

    testWidgets('keeps only the last eight', (tester) async {
      final app = await open(tester, Paths.search);
      final recent = app.container.read(recentSearchesProvider.notifier);
      for (var i = 0; i < 10; i++) {
        recent.add('word $i');
      }
      recent.add('WORD 5');
      final words = app.container.read(recentSearchesProvider);
      expect(words.length, 8);
      expect(words.first, 'WORD 5');
      expect(words.where((w) => w.toLowerCase() == 'word 5'), hasLength(1));
    });

    testWidgets('says why a brand leads to other names', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('crocin');
      final found = app.container.read(foundProvider('crocin'));
      final why = whyThese('crocin', found)!;
      expect(why, startsWith('Crocin has paracetamol in it. So do these '));
      expect(find.text(why), findsOne);
      expect(find.bySemanticsLabel(RegExp(r'^\d+ (product|close)')), findsNothing);
      // The filters leave fewer, and the sentence counts those.
      await app.tap(find.text('For a child'));
      final kids = arrange(found, only: {ShelfFilter.forChild});
      expect(kids, isNotEmpty);
      expect(find.text(whyThese('crocin', kids)!), findsOne);
    });

    testWidgets('understands words from home and shows what they stand for', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('bukhar');
      expect(find.text('For fever'), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r'^\d+ products?$')), findsOne);
    });

    testWidgets('waits while the words say nothing yet', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('medicine for');
      expect(find.text('What is it for?'), findsOne);
      expect(find.byType(EmptyState), findsNothing);
      await app.type('medicine for fever');
      expect(find.byType(ProductRow), findsWidgets);
      expect(find.text('What is it for?'), findsNothing);
    });

    testWidgets('in an emergency it says who to call, before anything else', (tester) async {
      final app = await open(tester, Paths.search);
      final real = Launch.opener, called = <String>[];
      Launch.opener = (uri, _) async {
        called.add('$uri');
        return true;
      };
      addTearDown(() => Launch.opener = real);
      await app.type('chest pain');
      expect(find.text('If this is happening now, call 112.'), findsOne);
      await app.tap(find.text('Call 112'));
      expect(called, ['tel:112']);
      await app.type('suicide');
      expect(find.text('Call 14416'), findsOne);
      expect(find.byType(ProductRow), findsNothing);
      expect(find.byType(EmptyState), findsNothing);
      await app.type('fever');
      expect(find.textContaining('Call 1'), findsNothing);
      expect(find.byType(ProductRow), findsWidgets);
    });

    testWidgets('offers "For a child" only where it tells some from others', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('fever');
      await app.tap(find.text('For a child'));
      final kids = arrange(
        app.container.read(foundProvider('fever')),
        only: {ShelfFilter.forChild},
      );
      expect(kids.length, greaterThan(0));
      expect(find.byType(ProductRow).evaluate().length, kids.length);
      // Where there is no such choice it does not go on hiding things either.
      await app.type('bandage');
      expect(find.text('For a child'), findsNothing);
      expect(find.byType(ProductRow), findsWidgets);
    });

    testWidgets('when only prescription medicines help, it leads to the pharmacist', (
      tester,
    ) async {
      final app = await open(tester, Paths.search);
      const line = 'These need a prescription. Not sure what helps? Ask the pharmacist.';
      final onlyRx = [
        for (final p in app.container.read(productsProvider))
          if (p.needsRx)
            for (final use in p.uses)
              if (app.container.read(foundProvider(use)).every((other) => other.needsRx)) use,
      ];
      await app.type(onlyRx.first);
      expect(find.text(line, findRichText: true), findsOne);
      await app.tap(find.text(line, findRichText: true));
      expect(find.text('Ask the pharmacist'), findsWidgets);
      await app.tap(find.bySemanticsLabel(RegExp('^Close')).first);
      // Whoever asks for it by name knows what they need.
      await app.type('metformin');
      expect(find.text(line, findRichText: true), findsNothing);
    });

    testWidgets('nothing found leads to the pharmacist', (tester) async {
      final app = await open(tester, Paths.search);
      await app.type('zzzzzz');
      expect(find.text('Nothing here under “zzzzzz”'), findsOneWidget);
      await app.tap(find.text('Ask the pharmacist'));
      await app.tap(find.text('Send'));
      final ticket = app.all
          .all(Col.threads)
          .firstWhere((t) => t.kind == ThreadKind.support && t.subject == 'zzzzzz');
      expect(ticket.members, contains(app.me.id));
      expect(app.path, Paths.chat(ticket.id));
    });

    testWidgets('a refused question stays on the page and says why', (tester) async {
      final app = await open(tester, Paths.search);
      for (var i = 0; i < 10; i++) {
        try {
          app.as(app.me.id, 'openTicket', {'subject': 'No $i', 'text': 'Hello', 'topic': 'Order'});
        } on AppFault {
          break;
        }
      }
      await app.type('zzzzzz');
      await app.tap(find.text('Ask the pharmacist'));
      await app.tap(find.text('Send'));
      expect(app.path, Paths.search);
      expect(find.textContaining('You already have 10 open requests'), findsOneWidget);
      expect(app.all.all(Col.threads).where((t) => t.subject == 'zzzzzz'), isEmpty);
    });

    testWidgets('a link with words in it shows the results straight away', (tester) async {
      await open(tester, '${Paths.search}?q=cough');
      expect(find.byType(ProductRow), findsWidgets);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  group('a shelf', () {
    testWidgets('sorts and filters', (tester) async {
      final app = await open(tester, Paths.category('pain-fever'));
      List<String> cards() => [
        for (final card in tester.widgetList<ProductCard>(find.byType(ProductCard)))
          card.product.id,
      ];
      final all = app.container.read(inCategoryProvider('pain-fever'));
      expect(cards().first, arrange(all, by: ShelfSort.popular).first.id);
      await app.tap(find.text('Most bought'));
      await app.tap(find.text('Lowest price'));
      expect(cards().first, arrange(all, by: ShelfSort.cheapest).first.id);
      await app.tap(find.text('No prescription'));
      expect(cards(), isNot(contains('ibuprofen-400')));
    });

    testWidgets('shows the discount again only once the picture has landed', (tester) async {
      final app = await open(tester, Paths.customerHome);
      double shown(Finder card) => tester
          .widget<AnimatedOpacity>(
            find.descendant(of: card, matching: find.byType(AnimatedOpacity)).first,
          )
          .opacity;
      // In a tab and on a page of its own, which are covered in different ways.
      for (final path in [Paths.customerHome, Paths.category('devices')]) {
        if (app.path != path) await app.push(path);
        await app.see(find.byType(ProductCard));
        final card = find.byType(ProductCard).hitTestable().first;
        expect(shown(find.descendant(of: card, matching: find.byType(StaysHere))), 1);
        await app.tap(find.descendant(of: card, matching: find.byType(PackPicture)));
        expect(app.path, startsWith('/c/product/'));
        app.router.pop();
        await app.settle(100);
        expect(shown(find.descendant(of: card, matching: find.byType(StaysHere))), 0);
        await app.settle();
        expect(shown(find.descendant(of: card, matching: find.byType(StaysHere))), 1);
      }
    });

    testWidgets('that is gone says so', (tester) async {
      final app = await open(tester, Paths.category('no-such-id'));
      expect(find.text('This shelf is no longer here'), findsOneWidget);
      await app.tap(find.text('Search the shop'));
      expect(app.path, Paths.search);
    });
  });

  group('a product', () {
    testWidgets('shows the photo the pharmacy took, and closer on tap', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      expect(find.byType(PackPhoto), findsNothing);
      final photo = await app.backend.putPhoto(notedPng);
      app.as(
        demoIds[Role.shopkeeper]!,
        'saveProduct',
        app.all.get(Col.products, _parol).copyWith(photo: () => photo).toJson(),
      );
      await app.settle();
      await app.tap(find.bySemanticsLabel('Photo of the pack'));
      expect(find.bySemanticsLabel(RegExp('^Close')), findsOneWidget);
    });

    testWidgets('leads to a library that says more about what is in it', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      final real = Launch.opener, opened = <String>[];
      Launch.opener = (uri, _) async {
        opened.add('$uri');
        return true;
      };
      addTearDown(() => Launch.opener = real);
      await app.see(find.text('Read about paracetamol'));
      expect(find.text('MedlinePlus calls it acetaminophen'), findsOne);
      await app.tap(find.text('Read about paracetamol'));
      expect(opened, ['https://medlineplus.gov/druginfo/meds/a681004.html']);
    });

    testWidgets('goes into the basket from the dock and rolls its price', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      final dock = _stepperOf(_parol).last;
      await app.tap(dock);
      await tester.tapAt(tester.getCenter(dock) + const Offset(44, 0));
      await app.settle();
      expect(app.basket, {_parol: 2});
      final price = app.all.get(Col.products, _parol).price;
      expect(find.text('2 at $price each'), findsOneWidget);
    });

    testWidgets('can be swapped for the same medicine at a better price, and back', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      await app.tap(_stepperOf(_parol).last);
      await app.see(find.bySemanticsLabel('Swap for the one from Suryanil Remedies'));
      await app.tap(find.bySemanticsLabel('Swap for the one from Suryanil Remedies'));
      expect(app.basket, {_cheapParol: 1});
      final less =
          app.all.get(Col.products, _parol).price - app.all.get(Col.products, _cheapParol).price;
      expect(find.text('Swapped. You pay $less less'), findsOneWidget);
      // The one on this page is no longer in the basket, so nothing is in there twice.
      expect(find.text('Paracetamol twice'), findsNothing);
      await app.tap(find.text('Undo'));
      expect(app.basket, {_parol: 1});
    });

    testWidgets('that is sold out offers every other maker, also for more', (tester) async {
      final app = await open(
        tester,
        Paths.product(_cheapParol),
        prepare: (db) =>
            db.put(Col.products, db.get(Col.products, _cheapParol).copyWith(batches: const [])),
      );
      expect(find.text('Same medicine, in stock'), findsOneWidget);
      final more =
          app.all.get(Col.products, _parol).price - app.all.get(Col.products, _cheapParol).price;
      await app.see(find.textContaining('$more more'));
      await app.see(_stepperOf(_parol));
      await app.tap(_stepperOf(_parol));
      expect(app.basket, {_parol: 1});
    });

    testWidgets('a prescription swap says that the pharmacist checks it', (tester) async {
      final app = await open(tester, Paths.product('metformin-500'));
      await app.see(find.textContaining('checks the change against your prescription'));
      app.cart.setQty(app.all.get(Col.products, 'metformin-500'), 2);
      await app.settle();
      await app.see(find.text('Swap').first);
      await app.tap(find.text('Swap').first);
      expect(app.basket.keys.single, startsWith('metformin-500-'));
      expect(find.textContaining('The pharmacist checks it against'), findsOneWidget);
    });

    testWidgets('that needs a prescription says so and leads there', (tester) async {
      final app = await open(tester, Paths.product('amoxicillin-500'));
      await app.see(find.text('Needs a prescription'));
      // Lakshmi in this family must not have penicillin.
      expect(find.textContaining('Lakshmi'), findsOneWidget);
      await app.tap(find.text('Needs a prescription'));
      expect(app.path, Paths.newPrescription);
    });

    testWidgets('says when the prescription for it was good for one order', (tester) async {
      final app = await open(tester, Paths.customerHome);
      app.as('usr_ravi', 'reviewPrescription', {
        'id': 'rx_ananya',
        'approve': true,
        'onceOnly': true,
        'found': {'azithromycin-500': true},
      });
      await app.push(Paths.product('azithromycin-500'));
      await app.see(find.text('Needs a new prescription'));
      expect(find.textContaining('was good for one order'), findsOneWidget);
      await app.tap(find.text('Needs a new prescription'));
      expect(app.path, Paths.newPrescription);
    });

    testWidgets('on prescription is no offer, and nobody gives it stars', (tester) async {
      const id = 'amoxicillin-500';
      final app = await open(
        tester,
        Paths.product(id),
        prepare: (db) =>
            db.put(Col.products, db.get(Col.products, id).copyWith(rating: 4.5, ratingCount: 12)),
      );
      final p = app.all.get(Col.products, id);
      expect(p.offPercent, greaterThan(0));
      expect(find.text('MRP ${p.mrp}, you pay ${p.price}'), findsOne);
      expect(find.byType(StarRating), findsNothing);
      expect(find.textContaining('% off'), findsNothing);
      expect(spokenProduct(p), isNot(contains('% off')));
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -4000));
      await app.settle();
      expect(find.text('Reviews', skipOffstage: false), findsNothing);
      // On its shelf the printed price is a fact too, and nothing is struck through.
      await app.push(Paths.category('antibiotics'));
      expect(find.text('MRP ${p.mrp}'), findsOne);
      expect(find.textContaining('% off'), findsNothing);
    });

    testWidgets('says from which age it is, on the pack and in words', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      expect(app.all.get(Col.products, _parol).fromYears, 12);
      expect(find.text('For people from 12 years'), findsOne);
      expect(find.bySemanticsLabel('From 12 years'), findsOne);
      expect(spokenProduct(app.all.get(Col.products, _parol)), endsWith('from 12 years'));
      // The first warning can be read without opening the row.
      final first = app.all.get(Col.products, _parol).warnings.first;
      await app.see(find.text('Warnings'));
      expect(find.text(first), findsOne);
      await app.tap(find.text('Warnings'));
      expect(find.text(first), findsOne);
      // Where a doctor decides, the age is not said.
      await app.push(Paths.product('ibuprofen-400'));
      expect(find.bySemanticsLabel('Prescription needed'), findsWidgets);
      expect(find.textContaining('For people from'), findsNothing);
    });

    testWidgets('that no rider may carry is not for the basket', (tester) async {
      const id = 'amoxicillin-500';
      final app = await open(
        tester,
        Paths.product(id),
        prepare: (db) =>
            db.put(Col.products, db.get(Col.products, id).copyWith(schedule: Schedule.x)),
      );
      final p = app.all.get(Col.products, id);
      expect(p.schedule.counterOnly, isTrue);
      expect(find.text('Only in the shop'), findsWidgets);
      expect(find.text('Needs a prescription'), findsNothing);
      expect(_stepperOf(id), findsNothing);
      await app.tap(find.text('In the shop'));
      expect(find.text(p.limitBeside(const [])), findsOne);
      expect(app.basket, isEmpty);
    });

    testWidgets('warns about the same ingredient in the basket', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      expect(find.text('Paracetamol twice'), findsNothing);
      app.cart.setQty(app.all.get(Col.products, 'paracetamol-syrup-60'), 1);
      await app.settle();
      await app.see(find.text('Paracetamol twice'));
      expect(find.text('Paracetamol twice'), findsOneWidget);
    });

    testWidgets('warns about two makers of it only once both are in the basket', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      app.cart.setQty(app.all.get(Col.products, _cheapParol), 1);
      await app.settle();
      expect(app.container.read(safetyOfProvider(_parol)), isEmpty);
      app.cart.setQty(app.all.get(Col.products, _parol), 1);
      await app.settle();
      expect(app.container.read(safetyOfProvider(_parol)), hasLength(1));
    });

    testWidgets('unfolds its leaflet', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      final p = app.all.get(Col.products, _parol);
      await app.see(find.text('Storage'));
      expect(find.text(p.uses.first), findsOneWidget);
      expect(find.text(p.storage), findsNothing);
      await app.tap(find.text('Storage'));
      expect(find.text(p.storage), findsOneWidget);
      await app.tap(find.text('Storage'));
      expect(find.text(p.storage), findsNothing);
    });

    testWidgets('can be reviewed once it was delivered', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      await app.see(find.text('Write a review'));
      await app.tap(find.text('Write a review'));
      expect(
        tester.widget<CapsuleButton>(find.widgetWithText(CapsuleButton, 'Send review')).onPressed,
        isNull,
      );
      final stars = tester.getRect(find.byType(StarPicker));
      await tester.tapAt(stars.centerRight - const Offset(20, 0));
      await app.settle(600);
      await tester.enterText(find.byType(TextField).last, 'Fresh stock.');
      await app.tap(find.text('Send review'));
      final mine = app.all
          .all(Col.reviews)
          .firstWhere((r) => r.productId == _parol && r.userId == app.me.id);
      expect((mine.stars, mine.text), (5, 'Fresh stock.'));
      await app.see(find.text('Change your review'));
      expect(find.text('You'), findsOneWidget);
    });

    testWidgets('a review with a rude word keeps all its other words', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      await app.see(find.text('Write a review'));
      await app.tap(find.text('Write a review'));
      final stars = tester.getRect(find.byType(StarPicker));
      await tester.tapAt(stars.centerLeft + const Offset(20, 0));
      await app.settle(600);
      Iterable<String> mine() => app.all
          .all(Col.reviews)
          .where((r) => r.productId == _parol && r.userId == app.me.id)
          .map((r) => r.text);
      await app.type('What a sh1t strip.');
      await app.tap(find.text('Send review'));
      expect(find.text('Please say it without that word.'), findsOneWidget);
      expect(mine(), isEmpty);
      expect(find.text('What a sh1t strip.'), findsOneWidget);
      await app.settle(5000);
      await app.type('What a bad strip.');
      await app.tap(find.text('Send review'));
      expect(mine(), ['What a bad strip.']);
    });

    testWidgets('a reported review is gone at once, wherever it was reported', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      List<ChatThread> reports() => app.all.all(Col.threads).where((t) => t.isReport).toList();
      List<Review> shown() => app.container.read(reviewsProvider(_parol));
      Finder report(Review r) => find.bySemanticsLabel('Report the review of ${r.userName}');
      final all = shown();
      expect(all.length, greaterThan(2));
      await app.see(find.text('See all'));
      expect(report(all.first), findsOneWidget);
      expect(tester.getSize(report(all.first)).shortestSide, greaterThanOrEqualTo(48));

      await app.tap(find.text('See all').hitTestable());
      expect(find.text('All reviews'), findsOneWidget);
      await app.tap(report(all.last).last);
      expect(find.text('Report this review'), findsOneWidget);
      final send = find.widgetWithText(CapsuleButton, 'Send report');
      expect(tester.widget<CapsuleButton>(send).onPressed, isNull, reason: 'no reason yet');
      await app.tap(find.text('Something else'));
      await app.tap(send);
      expect(find.text('Say in a few words what is wrong.'), findsOneWidget);
      expect(reports(), isEmpty);
      await app.type('It is about another shop.');
      await app.tap(send);
      expect(find.text('Thank you. The pharmacy looks at it.'), findsOneWidget);
      expect(reports().single.reportedId, all.last.id);
      expect(reports().single.last!.text, 'It is about another shop.');
      expect(report(all.last), findsNothing);
      expect(find.text('All reviews'), findsOneWidget, reason: 'only the question has closed');
      expect(shown(), hasLength(all.length - 1));

      await app.tap(find.bySemanticsLabel('Close').last);
      await app.see(report(all.first));
      await app.tap(report(all.first));
      await app.tap(find.text('Wrong about a medicine'));
      await app.tap(find.text('Send report'));
      expect(reports().last.last!.text, 'Wrong about a medicine');
      expect(report(all.first), findsNothing);
    });

    testWidgets('the stars stay for whoever reported the only review', (tester) async {
      const id = 'vapour-rub-25';
      final app = await open(tester, Paths.product(id));
      expect(app.container.read(hadDeliveredProvider(id)), isFalse, reason: 'no button to keep it');
      final only = app.container.read(reviewsProvider(id)).single;
      app.as(app.me.id, 'report', {'id': only.id, 'reason': 'advertising'});
      await app.settle();
      await app.tap(find.bySemanticsLabel('${only.stars} out of 5 stars, 1 rating'));
      final title = find.text('Reviews').hitTestable();
      expect(title, findsOne);
      final stars = find.byType(StarRating).hitTestable();
      expect(tester.getCenter(stars).dy, greaterThan(tester.getCenter(title).dy));
      expect(find.text('Nobody has reviewed it yet'), findsNothing);
      expect(find.text(only.text), findsNothing);
    });

    testWidgets('nobody reports what they wrote themselves', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      app.as(app.me.id, 'reviewProduct', {'id': _parol, 'stars': 4, 'text': 'Fresh stock.'});
      await app.settle();
      await app.see(find.text('See all'));
      await app.tap(find.text('See all').hitTestable());
      final all = app.container.read(reviewsProvider(_parol));
      final sheet = find.ancestor(of: find.text('All reviews'), matching: find.byType(Navigator));
      expect(find.descendant(of: sheet.first, matching: find.text('You')), findsWidgets);
      for (final r in all) {
        final isMine = r.userId == app.me.id;
        expect(
          find.bySemanticsLabel('Report the review of ${r.userName}'),
          isMine ? findsNothing : findsWidgets,
        );
      }
    });

    testWidgets('that never came cannot be reviewed', (tester) async {
      final app = await open(tester, Paths.product('pulse-oximeter'));
      expect(app.container.read(hadDeliveredProvider('pulse-oximeter')), isFalse);
      await app.see(find.textContaining('not medical advice'));
      expect(find.text('Write a review'), findsNothing);
    });

    testWidgets('is saved with the heart, and let go again', (tester) async {
      const id = 'pulse-oximeter';
      final app = await open(tester, Paths.product(id));
      await app.tap(find.byType(HeartButton));
      expect(app.me.favourites.first, id);
      await app.tap(find.byType(HeartButton));
      expect(app.me.favourites, isNot(contains(id)));
    });

    testWidgets('leaves calmly when the shop stops selling it', (tester) async {
      final app = await open(tester, Paths.product('pulse-oximeter'));
      app.as(app.person(Role.shopkeeper).id, 'setProductActive', {
        'id': 'pulse-oximeter',
        'active': false,
      });
      await app.settle();
      expect(find.text('We no longer sell this'), findsOneWidget);
    });

    testWidgets('a question goes to the pharmacist', (tester) async {
      final app = await open(tester, Paths.product(_parol));
      // The demo has asked something about it before.
      final before = {for (final t in app.all.all(Col.threads)) t.id};
      await app.see(find.text('Ask the pharmacist about this'));
      await app.tap(find.text('Ask the pharmacist about this'));
      await tester.enterText(find.byType(TextField).last, 'Can I take it with tea?');
      await app.tap(find.text('Send'));
      final ticket = app.all.all(Col.threads).firstWhere((t) => !before.contains(t.id));
      expect(ticket.subject, 'Paracetamol 650');
      expect(ticket.messages.first.text, 'Can I take it with tea?');
      expect(app.path, Paths.chat(ticket.id));
    });
  });

  group('offers', () {
    String? code(TestApp app) => app.container.read(cartProvider).couponCode;

    testWidgets('tearing off a ticket puts its code in the basket', (tester) async {
      final app = await open(tester, Paths.offers);
      app.cart.setQty(app.all.get(Col.products, 'moisturiser-lotion-200'), 2);
      await app.settle();
      final before = app.container.read(glanceProvider).goods;
      await app.tap(find.text('CARE15'));
      await app.settle();
      expect(code(app), 'CARE15');
      expect(app.container.read(glanceProvider).goods, lessThan(before));
      expect(find.textContaining('You save'), findsOneWidget);
      // One code at a time.
      await app.tap(find.text('SAVE50'));
      await app.settle();
      expect(code(app), 'SAVE50');
      expect(find.bySemanticsLabel(RegExp('Use CARE15')), findsOneWidget);
      await app.tap(find.text('Take out'));
      expect(code(app), isNull);
      expect(find.bySemanticsLabel(RegExp('Use SAVE50')), findsOneWidget);
    });

    testWidgets('a ticket names what the order really costs less', (tester) async {
      final app = await open(tester, Paths.offers);
      final lotion = app.all.get(Col.products, 'moisturiser-lotion-200');
      Money total() => app.container.read(cartViewProvider).bill.total;
      app.cart.setQty(lotion, 1);
      app.cart.setQty(app.all.get(Col.products, 'calamine-lotion-100'), 1);
      await app.settle();
      final before = total(), fee = app.all.shop.deliveryFee;
      expect(app.container.read(cartViewProvider).bill.deliveryFee, Money.zero);
      app.cart.change((c) => c.copyWith(couponCode: () => 'CARE15'));
      await app.settle();
      final bill = app.container.read(cartViewProvider).bill;
      expect(bill.deliveryFee, fee, reason: 'the coupon takes the basket below the limit');
      final saves = before - bill.total;
      expect(saves, lessThan(bill.couponOff));
      expect(find.text('You save $saves'), findsOneWidget);
      await app.push(Paths.cart);
      expect(find.text('You save $saves'), findsOneWidget);
    });

    testWidgets('a ticket that would change nothing cannot be used', (tester) async {
      final app = await open(tester, Paths.offers);
      final lotion = app.all.get(Col.products, 'moisturiser-lotion-200');
      final ticket = find.ancestor(of: find.text('FREERIDE'), matching: find.byType(CouponTicket));
      app.cart.setQty(lotion, 2);
      await app.settle();
      expect(find.text('Delivery is already free'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Use FREERIDE')), findsNothing);
      await tester.tap(ticket);
      await app.settle();
      expect(code(app), isNull);
      // With less in the basket the delivery has its price again.
      app.cart.setQty(lotion, 1);
      await app.settle();
      expect(find.text('Delivery is already free'), findsNothing);
      await app.tap(find.text('FREERIDE'));
      expect(code(app), 'FREERIDE');
    });

    testWidgets('each ticket says what it still needs', (tester) async {
      final app = await open(tester, Paths.offers);
      expect(find.textContaining('For baskets from ₹149'), findsOneWidget);
      app.cart.setQty(app.all.get(Col.products, _parol), 1);
      await app.settle();
      expect(find.textContaining('Add ₹120.20 more'), findsOneWidget);
      expect(find.textContaining('Ends Sunday'), findsOneWidget);
      await app.see(find.text('First order only'));
      expect(find.bySemanticsLabel(RegExp('Use WELCOME20')), findsNothing);
      await tester.tap(
        find.ancestor(of: find.text('WELCOME20'), matching: find.byType(CouponTicket)),
      );
      await app.settle();
      expect(code(app), isNull);
    });

    testWidgets('a code before the basket is full enough waits there', (tester) async {
      final app = await open(tester, Paths.offers);
      app.cart.setQty(app.all.get(Col.products, _parol), 1);
      await app.settle();
      await app.tap(find.text('CARE15'));
      expect(code(app), 'CARE15');
      expect(find.textContaining('more and it counts'), findsOneWidget);
    });
  });

  testWidgets('what somebody looked for is kept for them, and only for them', (tester) async {
    final app = await open(tester, Paths.customerHome);
    app.container.read(recentSearchesProvider.notifier).add('metformin');
    app.as(app.me.id, 'toggleFavourite', {'id': 'diaper-rash-cream-50'});
    await app.settle();
    expect(app.container.read(myStoreProvider).keys, unorderedEquals(['searches', 'waiting']));
    app.container.read(backendProvider).signOut().ignore();
    await app.settle();
    expect(app.container.read(recentSearchesProvider), isEmpty);
    expect(app.container.read(waitingProvider), isEmpty);
  });

  testWidgets('everything also works with less movement', (tester) async {
    final app = await open(tester, Paths.category('pain-fever'), lessMotion: true);
    await app.tap(find.text('Most bought'));
    await app.tap(find.text('Lowest price'));
    expect(find.text('Lowest price'), findsOneWidget);

    final recent = app.container.read(recentSearchesProvider.notifier);
    ['cough', 'fever', 'BP monitor', 'baby wipes', 'metformin'].forEach(recent.add);
    await app.push(Paths.search);
    for (final words in ['metformin', 'cough', 'fever']) {
      await app.tap(find.bySemanticsLabel('Forget $words'));
    }
    expect(app.container.read(recentSearchesProvider), ['baby wipes', 'BP monitor']);

    app.cart.setQty(app.all.get(Col.products, _parol), 2);
    await app.push(Paths.offers);
    await app.tap(find.text('CARE15'));
    expect(app.container.read(cartProvider).couponCode, 'CARE15');
    await app.tap(find.text('Take out'));
    expect(app.container.read(cartProvider).couponCode, isNull);

    await app.push(Paths.product(_parol));
    final saved = app.me.favourites.contains(_parol);
    await app.tap(find.byType(HeartButton));
    expect(app.me.favourites.contains(_parol), !saved);
    await app.see(find.text('Swap'));
    await app.tap(find.text('Swap').first);
    expect(app.basket, {_cheapParol: 2});
    await app.see(find.text('Storage'));
    await app.tap(find.text('Storage'));
    expect(find.text(app.all.get(Col.products, _parol).storage), findsOneWidget);
  });

  group('saved items', () {
    testWidgets('removing one closes the gap, and undo brings it back', (tester) async {
      final app = await open(tester, Paths.favourites);
      final first = app.me.favourites.first;
      final count = app.me.favourites.length;
      await app.tap(find.byType(HeartButton).first);
      expect(app.me.favourites, isNot(contains(first)));
      expect(find.byType(ProductCard).evaluate().length, lessThanOrEqualTo(count - 1));
      await app.tap(find.text('Undo'));
      expect(app.me.favourites, contains(first));
    });

    testWidgets('an empty page leads to the shelves', (tester) async {
      final app = await open(
        tester,
        Paths.favourites,
        prepare: (db) {
          final me = db.all(Col.users).firstWhere((u) => u.favourites.isNotEmpty);
          db.put(Col.users, me.copyWith(favourites: const []));
        },
      );
      expect(find.text('Nothing saved yet'), findsOneWidget);
      await app.tap(find.text('Find something'));
      expect(app.path, Paths.search);
    });
  });

  group('the rules behind it', () {
    final world = buildDemoWorld(DateTime(2026, 6, 18, 11, 20)).db;
    Product product(String id) => world.get(Col.products, id);

    test('matching letters', () {
      expect(matchesIn('Paracetamol 650', 'par'), [(0, 3)]);
      expect(matchesIn('Paracetamol 650', '650mg'), [(12, 15)]);
      expect(matchesIn('Home first aid kit', 'first aid'), [(5, 10), (11, 14)]);
      // The middle of a word says something in a name, but not in "For headaches".
      expect(matchesIn('Paracetamol', 'cetam', inside: true), [(4, 9)]);
      expect(matchesIn('Paracetamol', 'cetam'), isEmpty);
      // Two letters there are chance.
      expect(matchesIn('Paracetamol', 'ta', inside: true), isEmpty);
      expect(matchesIn('Paracetamol', 'para paracet'), [(0, 7)]);
      expect(matchesIn('Paracetamol', ''), isEmpty);
      expect(isExact(product(_parol), 'paracetamol 650mg'), isTrue);
      expect(isExact(product(_parol), 'paracetmol'), isFalse);
      expect(whyFound(product(_parol), 'para'), isNull);
      expect(whyFound(product(_parol), 'fever'), 'For fever');
      expect(whyFound(product('ors-orange'), 'rehydration'), 'Contains oral rehydration salts');
    });

    test('packs of different sizes compare by what is in them', () {
      final p = product(_parol);
      expect(unitsIn(p), 15);
      final small = p.copyWith(id: 'x', pack: 'Strip of 10 tablets', price: p.price * (2 / 3));
      expect(priceBeside(small, p), closeTo(1, 0.01));
      expect(priceBeside(product(_cheapParol), p), closeTo(21.5 / 28.8, 0.001));
      expect(unitsIn(p.copyWith(pack: '2 strips of 10 tablets')), 20);
      expect(unitsIn(p.copyWith(pack: 'Tube of 0.5 g')), 0.5);
      expect(unitsIn(p.copyWith(pack: 'One tube')), isNull);
    });

    group('what to read about a medicine', () {
      Product made(String salt, [DosageForm form = DosageForm.tablet]) =>
          product(_parol).copyWith(salt: salt, form: form);
      List<String> about(Product p) => [for (final page in readingAbout(p)) page.about];
      String page(Product p) => readingAbout(p).single.url.split('/').last;

      test('is about each thing in it, in the same order', () {
        expect(about(product('cold-relief-tablets-10')), [
          'paracetamol',
          'phenylephrine',
          'chlorpheniramine',
        ]);
        expect(about(product('calcium-d3-500')), ['calcium carbonate', 'cholecalciferol']);
      });

      test('is one page about two that belong together, however a shop writes them', () {
        for (final salt in [
          'Amoxicillin and clavulanic acid',
          'Amoxicillin + Clavulanic Acid',
          'AMOXICILLIN 500 mg&clavulanic acid 125 mg',
        ]) {
          final pages = about(made(salt));
          expect(pages, [
            if (salt.contains('500')) 'amoxicillin' else 'amoxicillin and clavulanic acid',
          ]);
        }
        expect(about(made('Paracetamol IP 500mg + Caffeine 30mg')), ['paracetamol']);
      });

      test('goes by the form, since the same thing is used in another way', () {
        expect(page(made('Diclofenac')), 'a689002.html');
        expect(page(made('Diclofenac diethylamine', DosageForm.cream)), 'a611002.html');
        expect(page(product('salbutamol-inhaler')), 'a682145.html');
        expect(page(made('Salbutamol', DosageForm.syrup)), 'a607004.html');
        expect(about(made('Azithromycin', DosageForm.drops)), isEmpty);
      });

      test('is left out where the library has nothing, or the name only looks alike', () {
        expect(about(product('saline-nasal-drops-10')), isEmpty);
        expect(about(made('Esomeprazole')), ['esomeprazole']);
        expect(about(made('Pseudometformin')), isEmpty);
        for (final p in world.all(Col.products)) {
          if (p.form == DosageForm.device) expect(about(p), isEmpty, reason: p.id);
        }
      });
    });

    test('sorting keeps what is out of stock at the end', () {
      final all = arrange(world.all(Col.products), by: ShelfSort.cheapest);
      final firstOut = all.indexWhere((p) => !p.inStock);
      expect(firstOut, greaterThan(0));
      expect(all.skip(firstOut).every((p) => !p.inStock), isTrue);
    });

    test('posters lead to places a customer may go', () {
      expect(promoPath('category:skin'), Paths.category('skin'));
      expect(promoPath('product:x'), Paths.product('x'));
      expect(promoPath('coupon:SAVE50'), Paths.offers);
      expect(promoPath('route:${Paths.newPrescription}'), Paths.newPrescription);
      expect(promoPath('route:/admin'), Paths.offers);
      expect(promoPath('anything'), Paths.offers);
    });

    test('the hours of a shop in another time zone are by the clock of this phone', () {
      DateTime june(int day, int hour) => DateTime(2026, 6, day, hour);
      // There it is an hour and a half later than here.
      final shop = world
          .all(Col.settings)
          .first
          .copyWith(
            opensAt: 8 * 60,
            closesAt: 22 * 60,
            open: true,
            closedDates: [june(19, 0)],
            utcOffset: () => june(18, 0).timeZoneOffset.inMinutes + 90,
          );
      expect(openWords(shop, june(18, 10)), 'Open until 8:30 pm');
      expect(openWords(shop, june(18, 11)), 'Open until 8:30 pm, closed tomorrow');
      expect(closedWords(shop, june(18, 6)), 'Closed now. We open at 6:30 am');
      expect(closedWords(shop, june(18, 21)), 'Closed now. We open on Saturday at 6:30 am');
      expect(daysOffWords(shop, june(18, 12)), 'Closed on 19 Jun.');
    });

    test('closed words', () {
      final shop = world
          .all(Col.settings)
          .first
          .copyWith(opensAt: 8 * 60, closesAt: 22 * 60, open: true);
      expect(closedWords(shop, DateTime(2026, 6, 18, 6)), 'Closed now. We open at 8 am');
      expect(closedWords(shop, DateTime(2026, 6, 18, 23)), 'Closed now. We open tomorrow at 8 am');
      expect(
        closedWords(shop.copyWith(open: false), DateTime(2026, 6, 18, 12)),
        'Closed for the moment',
      );
      // It is a Thursday.
      final off = shop.copyWith(
        closedWeekdays: const [DateTime.thursday, DateTime.sunday],
        closedDates: [DateTime(2026, 6, 19)],
      );
      final noon = DateTime(2026, 6, 18, 12);
      expect(closedWords(off, noon), 'Closed now. We open on Saturday at 8 am');
      expect(daysOffWords(off, noon), 'Closed on Thursdays, on Sundays and on 19 Jun.');
      expect(openWords(off, DateTime(2026, 6, 20, 11)), 'Open until 10 pm');
      expect(openWords(off, DateTime(2026, 6, 20, 15)), 'Open until 10 pm, closed tomorrow');
      final always = shop.copyWith(
        opensAt: 0,
        closesAt: 24 * 60,
        closedDates: [DateTime(2026, 6, 19)],
      );
      expect(openWords(always), 'Open day and night');
      expect(openWords(always, noon), 'Open until 12 am, closed tomorrow');
      expect(daysOffWords(shop, noon), isNull);
    });

    test('an order on its way, in a few words', () {
      final now = DateTime(2026, 6, 18, 11, 20);
      final order = world.all(Col.orders).firstWhere((o) => o.number == 'P-1440');
      expect(homeStory(order, now: now).headline, 'On the way, about 7 min');
      expect(homeStory(order, now: now).detail, 'Kiran has your bag');
      // Nobody can say how long it takes once the promised time has passed.
      final late = homeStory(order, now: now.add(const Duration(hours: 1)));
      expect(late.number, isNull);
      expect(late.detail, 'Taking a little longer than planned');
      expect(
        homeStory(order.copyWith(status: OrderStatus.arrived), now: now).detail,
        'Your code for Kiran is ${order.deliveryCode}',
      );
    });

    test('a rider who is late is not nearly there', () {
      final now = DateTime(2026, 6, 18, 11, 20), start = world.shop.at;
      final order = world.all(Col.orders).firstWhere((o) => o.number == 'P-1440');
      // The plan says they are at the door by now, but they still stand near the shop.
      final late = order.copyWith(eta: () => now, riderAt: () => start);
      final minutes = (rideTime(late.kmFrom(start)).inSeconds / 60).ceil() - 1;
      expect(minutes, greaterThan(5));
      expect(homeStory(late, now: now).headline, 'On the way, about $minutes min');
      final story = storyOf(late, now: now, me: order.customer.id);
      expect(story.headline, 'Kiran is $minutes min away');
      expect(story.detail, 'With you around ${clockLabel(late.arrivesAt(now)!)}');
      // At the last corner they are.
      final near = late.copyWith(riderAt: () => order.address!.at);
      expect(storyOf(near, now: now, me: order.customer.id).headline, 'Kiran is nearly there');
    });
  });
}
