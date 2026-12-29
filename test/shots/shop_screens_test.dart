import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/features/shop/kept.dart';
import 'package:pharmacy/features/shop/widgets/heart.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../kit/services_test.dart' show develop, samplePhoto;
import '../support/app_harness.dart';

/// Pictures of the shopping screens and film strips of what moves in them.
void main() {
  Finder stepperOf(String name) => find.byWidgetPredicate(
    (w) => w is QuantityStepper && w.name == name,
    description: 'stepper of $name',
  );

  Future<TestApp> open(
    WidgetTester tester,
    String path, {
    bool dark = false,
    double text = 1,
    Size size = phone,
    DateTime? now,
    void Function(Db db)? prepare,
  }) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerHome,
      dark: dark,
      text: text,
      size: size,
      now: now,
      prepare: prepare,
    );
    if (path != Paths.customerHome) await app.push(path);
    return app;
  }

  void put(TestApp app, String id, int qty) =>
      app.container.read(cartProvider.notifier).setQty(app.all.get(Col.products, id), qty);

  Future<void> scroll(WidgetTester tester, TestApp app, double by) async {
    await tester.drag(find.byType(CustomScrollView).last, Offset(0, -by));
    await app.settle(700);
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';

    testWidgets('home $look', (tester) async {
      final app = await open(tester, Paths.customerHome, dark: dark);
      await shot(tester, 'shop_home_${look}_1');
      await tester.tap(stepperOf('Paracetamol 650').first);
      await app.settle();
      await shot(tester, 'shop_home_${look}_2');
      await scroll(tester, app, 560);
      await shot(tester, 'shop_home_${look}_3');
      await scroll(tester, app, 700);
      await shot(tester, 'shop_home_${look}_4');
    });

    testWidgets('search $look', (tester) async {
      final app = await open(tester, Paths.search, dark: dark);
      final recent = app.container.read(recentSearchesProvider.notifier);
      ['Cough syrup', 'metformin', 'Baby wipes', 'BP monitor'].forEach(recent.add);
      await app.settle();
      await shot(tester, 'shop_search_${look}_1');
      await tester.enterText(find.byType(TextField), 'par');
      await app.settle();
      await shot(tester, 'shop_search_${look}_2');
      await tester.enterText(find.byType(TextField), 'first aid');
      await app.settle();
      await shot(tester, 'shop_search_${look}_3');
      await tester.enterText(find.byType(TextField), 'zzzzzz');
      await app.settle();
      await shot(tester, 'shop_search_${look}_4');
      for (final (name, words) in const [
        ('brand', 'crocin'),
        ('child', 'fever'),
        ('doctor', 'high sugar'),
        ('help', 'chest pain'),
      ]) {
        await tester.enterText(find.byType(TextField), words);
        await app.settle();
        await shot(tester, 'shop_search_${look}_$name');
      }
    });

    testWidgets('category $look', (tester) async {
      final app = await open(tester, Paths.category('pain-fever'), dark: dark);
      await shot(tester, 'shop_category_${look}_1');
      await scroll(tester, app, 300);
      await shot(tester, 'shop_category_${look}_2');
    });

    testWidgets('offers $look', (tester) async {
      final app = await open(tester, Paths.offers, dark: dark);
      put(app, 'moisturiser-lotion-200', 2);
      await app.settle();
      await shot(tester, 'shop_offers_${look}_1');
      await tester.tap(find.text('CARE15'));
      await app.settle(1600);
      await shot(tester, 'shop_offers_${look}_2');
      await scroll(tester, app, 560);
      await shot(tester, 'shop_offers_${look}_3');
    });

    testWidgets('product $look', (tester) async {
      final app = await open(tester, Paths.product('paracetamol-650'), dark: dark);
      await shot(tester, 'shop_product_${look}_1');
      await tester.tap(stepperOf('Paracetamol 650').last);
      await app.settle();
      await shot(tester, 'shop_product_${look}_2');
      await scroll(tester, app, 520);
      await shot(tester, 'shop_product_${look}_3');
      await scroll(tester, app, 640);
      await shot(tester, 'shop_product_${look}_4');
      await scroll(tester, app, 900);
      await shot(tester, 'shop_product_${look}_5');
    });

    testWidgets('product with a photo $look', (tester) async {
      for (final (size, name) in [(phone, 'phone'), (const Size(320, 640), 'small')]) {
        final app = await open(tester, Paths.customerHome, dark: dark, size: size);
        final id = await tester.runAsync(
          () async => app.backend.putPhoto(await samplePhoto(width: 600, height: 800, seed: 3)),
        );
        app.as(
          demoIds[Role.shopkeeper]!,
          'saveProduct',
          app.all.get(Col.products, 'paracetamol-650').copyWith(photo: () => id).toJson(),
        );
        await app.push(Paths.product('paracetamol-650'));
        await develop(tester);
        await app.settle();
        await shot(tester, 'shop_product_photo_${look}_$name');
        await scroll(tester, app, 90);
        await shot(tester, 'shop_product_photo_${look}_${name}_scrolled');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('prescription product $look', (tester) async {
      final app = await open(tester, Paths.product('amoxicillin-500'), dark: dark);
      await shot(tester, 'shop_product_rx_${look}_1');
      await scroll(tester, app, 420);
      await shot(tester, 'shop_product_rx_${look}_2');
    });

    testWidgets('sold out product $look', (tester) async {
      final app = await open(tester, Paths.product('calcium-d3-500'), dark: dark);
      await shot(tester, 'shop_product_out_${look}_1');
      await tester.tap(find.text('Notify me').last);
      await app.settle(5000);
      await shot(tester, 'shop_product_out_${look}_2');
    });

    testWidgets('favourites $look', (tester) async {
      await open(tester, Paths.favourites, dark: dark);
      await shot(tester, 'shop_favourites_$look');
    });
  }

  for (final (text, name) in const [(0.92, 'smaller'), (1.3, 'larger'), (1.5, 'largest')]) {
    testWidgets('$name letters on a small phone', (tester) async {
      final app = await open(tester, Paths.customerHome, text: text, size: const Size(360, 780));
      for (var i = 1; i <= 4; i++) {
        await shot(tester, 'shop_${name}_home_$i');
        await scroll(tester, app, 560);
      }
      await app.go(Paths.customerHome);
      await app.push(Paths.search);
      await tester.enterText(find.byType(TextField), 'fever');
      await app.settle();
      await shot(tester, 'shop_${name}_search');
      await app.push(Paths.product('paracetamol-650'));
      await shot(tester, 'shop_${name}_product_1');
      await scroll(tester, app, 560);
      await shot(tester, 'shop_${name}_product_2');
      await scroll(tester, app, 560);
      await shot(tester, 'shop_${name}_product_3');
    });
  }

  testWidgets('home, the first time and closed', (tester) async {
    final app = await open(
      tester,
      Paths.customerHome,
      prepare: (db) {
        db.all(Col.orders).toList().forEach((o) => db.remove(Col.orders, o.id));
        db.put(Col.settings, db.all(Col.settings).first.copyWith(open: false));
      },
    );
    await shot(tester, 'shop_home_new_1');
    await scroll(tester, app, 640);
    await shot(tester, 'shop_home_new_2');
  });

  testWidgets('home, when it cannot deliver right now', (tester) async {
    ShopSettings shop(Db db) => db.all(Col.settings).first;
    void hours(Db db, {List<int> closed = const []}) => db.put(
      Col.settings,
      shop(db).copyWith(opensAt: 8 * 60, closesAt: 22 * 60, closedWeekdays: closed),
    );
    void addresses(Db db, Address? Function(Address a) become) {
      for (final a in db.all(Col.addresses).toList()) {
        final b = become(a);
        b == null ? db.remove(Col.addresses, a.id) : db.put(Col.addresses, b);
      }
    }

    for (final (name, now, prepare) in <(String, DateTime?, void Function(Db db))>[
      ('night', DateTime(2026, 6, 18, 23), hours),
      (
        'tomorrow',
        DateTime(2026, 6, 18, 12, 30),
        (db) => hours(db, closed: [DateTime.friday]),
      ),
      ('paused', null, (db) => db.put(Col.settings, shop(db).copyWith(open: false))),
      ('soon', null, (db) => db.put(Col.settings, shop(db).copyWith(at: const GeoPoint(0, 0)))),
      ('nowhere', null, (db) => addresses(db, (a) => null)),
      (
        'far',
        null,
        (db) => addresses(db, (a) => a.copyWith(at: GeoPoint(a.at.lat + 2, a.at.lng))),
      ),
    ]) {
      await open(tester, Paths.customerHome, now: now, prepare: prepare);
      await shot(tester, 'shop_home_$name');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('home, while several orders are open', (tester) async {
    await open(
      tester,
      Paths.customerHome,
      prepare: (db) {
        final order = db.all(Col.orders).firstWhere((o) => o.number == 'P-1440');
        final rx = db.all(Col.prescriptions).firstWhere((r) => r.userId == order.customer.id);
        db
          ..put(Col.prescriptions, rx.copyWith(status: RxStatus.rejected))
          ..put(Col.orders, order.copyWith(status: OrderStatus.arrived))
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
    await shot(tester, 'shop_home_orders');
  });

  testWidgets('all shelves in a sheet', (tester) async {
    final app = await open(tester, Paths.customerHome);
    await scroll(tester, app, 640);
    await tester.tap(find.text('See all').first);
    await app.settle();
    await shot(tester, 'shop_shelves_sheet');
  });

  testWidgets('pages that have nothing', (tester) async {
    final app = await open(
      tester,
      Paths.favourites,
      prepare: (db) {
        final me = db.all(Col.users).firstWhere((u) => u.favourites.isNotEmpty);
        db.put(Col.users, me.copyWith(favourites: const []));
        db.all(Col.coupons).toList().forEach((c) => db.remove(Col.coupons, c.id));
      },
    );
    await shot(tester, 'shop_favourites_empty');
    await app.push(Paths.product('no-such-id'));
    await shot(tester, 'shop_product_gone');
    await app.push(Paths.category('no-such-id'));
    await shot(tester, 'shop_category_gone');
    await app.push(Paths.offers);
    await shot(tester, 'shop_offers_none');
  });

  for (final (name, size, text, dark) in [
    ('text2', phone, 2.0, false),
    ('small', const Size(320, 640), 1.0, false),
    ('small_text2', const Size(320, 640), 2.0, true),
    ('tablet', const Size(834, 1112), 1.0, false),
  ]) {
    testWidgets('on $name', (tester) async {
      final app = await open(tester, Paths.customerHome, size: size, text: text, dark: dark);
      put(app, 'metformin-500', 1);
      await app.settle();
      await shot(tester, 'shop_${name}_home_1');
      await scroll(tester, app, size.height * 0.75);
      await shot(tester, 'shop_${name}_home_2');
      await scroll(tester, app, size.height);
      await shot(tester, 'shop_${name}_home_3');
      await app.push('${Paths.search}?q=par');
      await shot(tester, 'shop_${name}_search');
      await app.push(Paths.category('pain-fever'));
      await shot(tester, 'shop_${name}_category');
      await app.push(Paths.offers);
      await shot(tester, 'shop_${name}_offers');
      await app.push(Paths.product('metformin-500'));
      await shot(tester, 'shop_${name}_product_1');
      await scroll(tester, app, size.height * 0.7);
      await shot(tester, 'shop_${name}_product_2');
      await scroll(tester, app, size.height * 1.4);
      await shot(tester, 'shop_${name}_product_3');
    });
  }

  for (final (look, dark, text, size) in [
    ('light', false, 1.0, phone),
    ('dark', true, 1.0, phone),
    ('large', false, 2.0, const Size(320, 640)),
  ]) {
    testWidgets('a review is reported, $look', (tester) async {
      final app = await open(
        tester,
        Paths.product('paracetamol-650'),
        dark: dark,
        text: text,
        size: size,
      );
      Future<void> tap(Finder what) async {
        Scrollable.ensureVisible(tester.element(what), alignment: 0.5).ignore();
        await app.settle(500);
        await tester.tap(what);
        await app.settle();
      }

      final flags = find.byIcon(Icons.flag_outlined);
      for (var i = 0; i < 20 && flags.evaluate().isEmpty; i++) {
        await scroll(tester, app, 300);
      }
      Scrollable.ensureVisible(tester.element(find.text('Reviews')), alignment: 0.1).ignore();
      await app.settle();
      await shot(tester, 'shop_reviews_$look');
      await tap(find.text('Reviews'));
      final all = find.text('See all').last;
      if (all.evaluate().isNotEmpty) {
        await tap(all);
        await shot(tester, 'shop_reviews_all_$look');
      }
      await tap(flags.hitTestable().first);
      await shot(tester, 'shop_report_$look');
      await tap(find.text('Something else'));
      await shot(tester, 'shop_report_words_$look');
      await tap(find.text('Send report'));
      await shot(tester, 'shop_report_missing_$look');
      await tap(find.text('Advertising'));
      await tap(find.text('Send report'));
      await shot(tester, 'shop_report_sent_$look');

      // Whoever writes a review is told when one of its words has no place there.
      app.router.go(Paths.product('paracetamol-650'));
      await app.settle();
      final rate = find.text('Rate this product');
      for (var i = 0; i < 20 && rate.evaluate().isEmpty; i++) {
        await scroll(tester, app, 300);
      }
      await tap(rate);
      await tester.tapAt(tester.getRect(find.byType(StarPicker)).centerLeft + const Offset(20, 0));
      await app.settle();
      await tester.enterText(find.byType(EditableText).last, 'What a sh1t strip. Two were broken.');
      await tap(find.text('Post review'));
      await shot(tester, 'shop_review_refused_$look');

      // The only words are reported, and the stars are left.
      final only = app.all.all(Col.reviews).singleWhere((r) => r.productId == 'vapour-rub-25');
      app.as(app.me.id, 'report', {'id': only.id, 'reason': 'advertising'});
      app.router.pop();
      await app.settle();
      await app.push(Paths.product(only.productId));
      await app.settle(5000);
      final stars = find.bySemanticsLabel('${only.stars} out of 5 stars, 1 rating');
      for (var i = 0; i < 20 && stars.evaluate().isEmpty; i++) {
        await scroll(tester, app, 100);
      }
      await tap(stars);
      await shot(tester, 'shop_reviews_left_$look');
    });
  }

  testWidgets('the search box flies up', (tester) async {
    final app = await open(tester, Paths.customerHome);
    await tester.tap(find.byType(SearchPill));
    await filmstrip(tester, 'shop_fly_search', [0, 60, 120, 180, 240, 300, 380, 500], columns: 8);
    app.router.pop();
    await filmstrip(tester, 'shop_fly_home', [0, 60, 120, 180, 240, 300, 380, 500], columns: 8);
  });

  testWidgets('a pack flies to its page', (tester) async {
    final app = await open(tester, Paths.category('pain-fever'));
    await tester.tap(find.text('Ibuprofen 400'));
    await filmstrip(tester, 'shop_fly_open', [0, 60, 120, 180, 240, 300, 380, 500], columns: 8);
    await app.settle();
    app.router.pop();
    await filmstrip(tester, 'shop_fly_back', [0, 60, 120, 180, 240, 300, 380, 500], columns: 8);
  });

  testWidgets('adding', (tester) async {
    await open(tester, Paths.customerHome);
    await tester.tap(stepperOf('Paracetamol 650').first);
    await filmstrip(tester, 'shop_add', [
      0, 60, 120, 180, 240, 300, 360, 420, 480, 520, 560, 600, 640, 680, 740, 800, 880, 960, //
    ], columns: 9);
  });

  testWidgets('adding from the page of a product', (tester) async {
    await open(tester, Paths.product('paracetamol-650'));
    await tester.tap(stepperOf('Paracetamol 650').last);
    await filmstrip(tester, 'shop_add_product', [
      0, 60, 120, 180, 240, 300, 360, 420, 480, 520, 560, 600, 640, 680, 740, 800, 880, 960, //
    ], columns: 9);
  });

  testWidgets('swapping', (tester) async {
    final app = await open(tester, Paths.product('paracetamol-650'));
    put(app, 'paracetamol-650', 1);
    await app.settle();
    await scroll(tester, app, 200);
    await tester.tap(find.text('Swap').first);
    await filmstrip(tester, 'shop_swap', [
      0, 80, 160, 240, 320, 400, 480, 560, 640, 720, 800, 1000, //
    ], columns: 6);
  });

  testWidgets('tearing off a ticket', (tester) async {
    final app = await open(tester, Paths.offers);
    put(app, 'moisturiser-lotion-200', 2);
    await app.settle();
    await tester.tap(find.text('CARE15'));
    await filmstrip(tester, 'shop_tear', [
      0, 60, 120, 180, 240, 300, 360, 440, 520, 600, 680, 760, 840, 920, 1000, 1200, //
    ], columns: 8);
    await tester.tap(find.text('Remove'));
    await filmstrip(tester, 'shop_untear', [0, 80, 160, 240, 320, 400, 480, 600], columns: 8);
  });

  testWidgets('the heart', (tester) async {
    await open(tester, Paths.product('pulse-oximeter'));
    final heart = find.byType(HeartButton);
    final near = tester.getRect(heart).inflate(10);
    await tester.tap(heart);
    await filmstrip(
      tester,
      'shop_heart',
      [
        0, 50, 100, 150, 200, 250, 300, 350, 400, 500, 600, 700, //
      ],
      columns: 12,
      crop: near,
    );
  });

  testWidgets('letting a saved item go', (tester) async {
    await open(tester, Paths.favourites);
    await tester.tap(find.byType(HeartButton).first);
    await filmstrip(tester, 'shop_unsave', [0, 60, 120, 180, 240, 300, 400, 520, 700], columns: 9);
  });
}
