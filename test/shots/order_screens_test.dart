import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/help_bag.dart';
import 'package:pharmacy/features/order/widgets/checkout_parts.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

void main() {
  void fill(TestApp app, Map<String, int> items) {
    app.container.read(cartProvider.notifier).change((c) => c.copyWith(items: items));
  }

  const everyday = {'paracetamol-650': 2, 'vitamin-c-500': 1, 'ors-orange': 4};
  const onPrescription = {'metformin-500': 2, 'telmisartan-40': 1, 'paracetamol-650': 1};

  /// Signs in and goes straight to [path], without building the home page first.
  Future<TestApp> open(
    WidgetTester tester, {
    String path = Paths.customerOrders,
    bool dark = false,
    double text = 1,
    Size size = phone,
    DateTime? now,
    void Function(Db db)? prepare,
  }) async {
    final app = await startApp(
      tester,
      dark: dark,
      text: text,
      size: size,
      now: now,
      prepare: prepare,
    );
    await app.backend.signIn(demoLogins[Role.customer]!, demoPassword);
    await app.go(path);
    return app;
  }

  Future<void> scrollTo(TestApp app, double y) async {
    await app.tester.drag(find.byType(CustomScrollView).first, Offset(0, -y));
    await app.settle(600);
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('something else, $look', (tester) async {
      final app = await open(tester, dark: dark);
      String asked() {
        final now = app.container.read(clockProvider)();
        final draft = OrderDraft(
          items: [
            for (final MapEntry(:key, :value) in everyday.entries)
              CartItem(productId: key, qty: value),
          ],
          addressId: 'adr_home',
          slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
          payMethod: PayMethod.cash,
        );
        final id = Order.fromJson(app.as(app.me.id, 'placeOrder', draft.toJson())! as Json).id;
        app
          ..as('usr_ravi', 'acceptOrder', {'id': id})
          ..as('usr_ravi', 'offerInstead', {
            'id': id,
            'productId': 'paracetamol-650',
            'insteadId': 'paracetamol-650-suryanil',
            'qty': 2,
          });
        return id;
      }

      final yes = asked();
      await app.push(Paths.customerOrder(yes));
      await shot(tester, 'order_else_$look');
      app.as(app.me.id, 'answerOffer', {'id': yes, 'yes': true});
      await filmstrip(tester, 'order_else_yes_$look', [
        for (var ms = 0; ms <= 2000; ms += 125) ms,
      ], columns: 6);
      final no = asked();
      await app.push(Paths.customerOrder(no));
      app.as(app.me.id, 'answerOffer', {'id': no, 'yes': false});
      await filmstrip(tester, 'order_else_no_$look', [
        for (var ms = 0; ms <= 1250; ms += 125) ms,
      ], columns: 6);
    });

    testWidgets('before a day off, $look', (tester) async {
      final app = await open(
        tester,
        path: Paths.customerHome,
        dark: dark,
        now: DateTime(2026, 6, 18, 15, 20),
        prepare: (db) => db.put(
          Col.settings,
          db.shop.copyWith(closedWeekdays: const [DateTime.friday], closesAt: 22 * 60),
        ),
      );
      await shot(tester, 'order_off_home_$look');
      fill(app, everyday);
      await app.push(Paths.checkout);
      await tester.tap(find.text('As soon as possible'));
      await app.settle();
      await shot(tester, 'order_off_checkout_$look');
    });

    testWidgets('in another time zone than the shop, $look', (tester) async {
      final now = DateTime(2026, 6, 18, 15, 20);
      final app = await open(
        tester,
        path: Paths.customerHome,
        dark: dark,
        now: now,
        prepare: (db) => db.put(
          Col.settings,
          db.shop.copyWith(
            opensAt: 8 * 60,
            closesAt: 22 * 60,
            utcOffset: () => now.timeZoneOffset.inMinutes + 90,
          ),
        ),
      );
      fill(app, everyday);
      await app.push(Paths.checkout);
      await tester.tap(find.text('As soon as possible'));
      await app.settle();
      await tester.tap(find.text('Tomorrow'));
      await app.settle();
      await shot(tester, 'order_abroad_checkout_$look');
    });

    testWidgets('basket, $look', (tester) async {
      final app = await open(tester, dark: dark);
      fill(app, everyday);
      await app.push(Paths.cart);
      await shot(tester, 'order_cart_$look');
      await scrollTo(app, 500);
      await shot(tester, 'order_cart_end_$look');
      fill(app, onPrescription);
      await app.settle();
      await scrollTo(app, -600);
      await shot(tester, 'order_cart_rx_$look');
      await scrollTo(app, 420);
      await shot(tester, 'order_cart_rx_end_$look');
      fill(app, const {});
      await app.settle();
      await scrollTo(app, -2000);
      await shot(tester, 'order_cart_empty_$look');
    });
  }

  for (final (text, name) in const [(1.3, 'larger'), (1.5, 'largest')]) {
    testWidgets('$name letters on a small phone', (tester) async {
      final app = await open(tester, size: const Size(360, 780), text: text);
      await shot(tester, 'order_${name}_list_1');
      await scrollTo(app, 560);
      await shot(tester, 'order_${name}_list_2');
      final past = app.container
          .read(ordersProvider)
          .firstWhere((o) => o.status == OrderStatus.delivered && o.rating == null);
      await app.push(Paths.customerOrder(past.id));
      await shot(tester, 'order_${name}_past_1');
      await scrollTo(app, 560);
      await shot(tester, 'order_${name}_past_2');
      fill(app, const {
        'paracetamol-650': 2,
        'metformin-500': 1,
        'cough-syrup-100': 1,
        'nasal-spray-10': 1,
      });
      await app.go(Paths.customerHome);
      await app.push(Paths.cart);
      await shot(tester, 'order_${name}_cart_1');
      await scrollTo(app, 560);
      await shot(tester, 'order_${name}_cart_2');
      await app.push(Paths.checkout);
      await shot(tester, 'order_${name}_checkout_1');
      await scrollTo(app, 560);
      await shot(tester, 'order_${name}_checkout_2');
    });
  }

  testWidgets('basket, large text on a small phone', (tester) async {
    final app = await open(tester, size: const Size(320, 640), text: 2);
    fill(app, onPrescription);
    await app.push(Paths.cart);
    await shot(tester, 'order_cart_large');
  });

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('checkout, $look', (tester) async {
      final app = await open(tester, dark: dark);
      fill(app, everyday);
      await app.push(Paths.checkout);
      await shot(tester, 'order_checkout_$look');
      await tester.tap(find.text('As soon as possible'));
      await app.settle();
      await tester.tap(find.text('Tomorrow'));
      await app.settle();
      await shot(tester, 'order_checkout_when_$look');
      await tester.tap(find.text('Cash at the door'));
      await app.settle();
      await shot(tester, 'order_checkout_pay_$look');
      await scrollTo(app, 400);
      await tester.tap(find.text('Total'));
      await app.settle();
      await scrollTo(app, 400);
      await shot(tester, 'order_checkout_end_$look');
    });
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('placing an order, $look', (tester) async {
      final app = await open(tester, dark: dark);
      fill(app, everyday);
      await app.push(Paths.checkout);
      final track = tester.getRect(find.byType(SwipeToConfirm));
      await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
      await filmstrip(tester, 'order_placing_$look', [
        for (var ms = 200; ms <= 4000; ms += ms < 2800 ? 130 : 400) ms,
      ], columns: 8);
      await shot(tester, 'order_placed_$look');
    });
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('orders, $look', (tester) async {
      final app = await open(tester, dark: dark);
      await shot(tester, 'order_list_$look');
      await scrollTo(app, 560);
      await shot(tester, 'order_list_past_$look');
    });
  }

  testWidgets('orders, large text on a small phone', (tester) async {
    await open(tester, size: const Size(320, 640), text: 2);
    await shot(tester, 'order_list_large');
  });

  testWidgets('orders, none yet', (tester) async {
    await open(
      tester,
      prepare: (db) => db.all(Col.orders).toList().forEach((o) => db.remove(Col.orders, o.id)),
    );
    await shot(tester, 'order_list_empty');
  });

  /// The live order of the demo customer.
  Order liveOrder(TestApp app) => app.all
      .all(Col.orders)
      .firstWhere((o) => o.customer.id == app.me.id && o.status == OrderStatus.pickedUp);

  /// Puts the live order back to an earlier step.
  void Function(Db db) at(OrderStatus status, {bool rider = false, int packed = 0}) => (db) {
    final order = db
        .all(Col.orders)
        .firstWhere((o) => o.customer.id == 'usr_ananya' && o.status == OrderStatus.pickedUp);
    final steps = order.events.takeWhile((e) => e.status != status).toList();
    db.put(
      Col.orders,
      order.copyWith(
        status: status,
        events: [...steps, order.events.firstWhere((e) => e.status == status)],
        rider: rider ? null : () => null,
        riderAt: () => null,
        lines: [for (final (i, l) in order.lines.indexed) l.copyWith(packed: i < packed)],
      ),
    );
  };

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('an order on its way, $look', (tester) async {
      final app = await open(tester, dark: dark);
      final id = liveOrder(app).id;
      await app.push(Paths.customerOrder(id));
      await app.settle(1500);
      await shot(tester, 'order_live_$look');
      await scrollTo(app, 420);
      await shot(tester, 'order_live_up_$look');
      await scrollTo(app, 700);
      await shot(tester, 'order_live_more_$look');
      await scrollTo(app, 900);
      await shot(tester, 'order_live_end_$look');
    });

    testWidgets('an order being packed, $look', (tester) async {
      final app = await open(tester, dark: dark, prepare: at(OrderStatus.accepted, packed: 1));
      final id = app.container.read(openOrdersProvider).first.id;
      await app.push(Paths.customerOrder(id));
      await app.settle(1500);
      await shot(tester, 'order_packing_$look');
    });

    testWidgets('the page after an order while the shop is at it, $look', (tester) async {
      final app = await open(tester, dark: dark);
      final paper = app.all
          .all(Col.prescriptions)
          .firstWhere((rx) => rx.userId == app.me.id && rx.status == RxStatus.pending);
      final now = app.container.read(clockProvider)();
      final draft = OrderDraft(
        items: const [
          CartItem(productId: 'azithromycin-500', qty: 1),
          CartItem(productId: 'ors-orange', qty: 4),
        ],
        addressId: 'adr_home',
        slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
        payMethod: PayMethod.cash,
        prescriptionId: paper.id,
        note: guardNote,
      );
      final id = Order.fromJson(app.as(app.me.id, 'placeOrder', draft.toJson())! as Json).id;
      void shop(String command, [Json args = const {}]) =>
          app.as('usr_ravi', command, {'id': id, ...args});
      await app.go(Paths.orderPlaced(id));
      await shot(tester, 'order_steps_check_$look');
      app.as('usr_ravi', 'reviewPrescription', {
        'id': paper.id,
        'approve': true,
        'found': {'azithromycin-500': true},
        'doctorName': 'Dr Meera Shetty',
        'doctorAddress': 'Indiranagar Clinic, Bengaluru',
      });
      shop('acceptOrder');
      shop('setLinePacked', {'productId': 'ors-orange', 'packed': true});
      await filmstrip(tester, 'order_steps_tube_$look', [
        for (var ms = 0; ms <= 1400; ms += 200) ms,
      ], columns: 8);
      await shot(tester, 'order_steps_packing_$look');
      shop('setLinePacked', {'productId': 'azithromycin-500', 'packed': true});
      shop('packOrder');
      app.as('usr_santhosh', 'setOnline', {'online': true});
      shop('assignRider', {'riderId': 'usr_santhosh'});
      app.as('usr_santhosh', 'pickUp', {'id': id, 'code': app.all.get(Col.orders, id).pickupCode});
      await app.settle(2000);
      await shot(tester, 'order_steps_road_$look');
      app.as('usr_santhosh', 'arrive', {'id': id});
      await app.settle(2000);
      await shot(tester, 'order_steps_door_$look');
    });

    testWidgets('papers, change and what came back, $look', (tester) async {
      final app = await open(tester, dark: dark);
      fill(app, const {'azithromycin-500': 1});
      final cart = app.container.read(cartProvider.notifier)
        ..change((c) => c.copyWith(prescriptionId: () => 'rx_ananya'));
      await app.push(Paths.cart);
      await shot(tester, 'order_cart_rx_check_$look');
      app.as('usr_ravi', 'reviewPrescription', {
        'id': 'rx_ananya',
        'approve': true,
        'onceOnly': true,
        'found': {'azithromycin-500': true},
      });
      cart.change((c) => c.copyWith(prescriptionId: () => null));
      await app.settle();
      await shot(tester, 'order_cart_rx_used_$look');

      // Little enough that bringing it costs something.
      fill(app, const {'paracetamol-650': 1});
      await app.settle();
      await scrollTo(app, 500);
      await tester.tap(find.bySemanticsLabel(RegExp('^Delivery, ')));
      await app.settle();
      await shot(tester, 'order_cart_delivery_$look');
      fill(app, everyday);
      await app.push(Paths.checkout);
      await tester.tap(find.text('Cash at the door'));
      await app.settle();
      await tester.tap(find.text('₹500'));
      await app.settle();
      await shot(tester, 'order_checkout_cash_$look');

      final past = app.container
          .read(ordersProvider)
          .firstWhere((o) => o.status == OrderStatus.delivered);
      app
        ..as('usr_farah', 'refundOrder', {
          'id': past.id,
          'amount': past.lines.first.price.minor,
          'reason': 'One pack was missing',
          'items': [CartItem(productId: past.lines.first.productId, qty: 1).toJson()],
        })
        ..as('usr_ravi', 'counterSale', {
          'items': [const CartItem(productId: 'ors-orange', qty: 4).toJson()],
          'method': 'cash',
          'customerId': past.customer.id,
        });
      await app.go(Paths.customerOrders);
      await scrollTo(app, 300);
      await shot(tester, 'order_list_counter_$look');
      await tester.tap(find.text('At the counter').first);
      await app.settle();
      await shot(tester, 'order_counter_$look');
      await app.push(Paths.customerOrder(past.id));
      await shot(tester, 'order_refunded_$look');
    });

    testWidgets('a past order, $look', (tester) async {
      final app = await open(tester, dark: dark);
      final past = app.container
          .read(ordersProvider)
          .firstWhere((o) => o.status == OrderStatus.delivered && o.rating == null);
      await app.push(Paths.customerOrder(past.id));
      await shot(tester, 'order_past_$look');
      await scrollTo(app, 640);
      await shot(tester, 'order_past_end_$look');
    });
  }

  testWidgets('the rider arrives and hands over', (tester) async {
    final app = await open(tester);
    final order = liveOrder(app);
    final rider = order.rider!.id;
    await app.push(Paths.customerOrder(order.id));
    await app.settle(1500);
    app.as(rider, 'arrive', {'id': order.id});
    await filmstrip(tester, 'order_arrived', [
      for (var ms = 0; ms <= 1500; ms += 125) ms,
    ], columns: 7);
    await shot(tester, 'order_arrived_light');
    app.as(rider, 'deliver', {'id': order.id, 'code': order.deliveryCode, 'paidBy': 'upi'});
    await filmstrip(tester, 'order_handover', [
      for (var ms = 100; ms <= 4000; ms += 300) ms,
    ], columns: 7);
    await shot(tester, 'order_handed_over');
  });

  testWidgets('checkout, tips', (tester) async {
    final app = await open(tester);
    fill(app, everyday);
    await app.push(Paths.checkout);
    await tester.tap(find.text('Tip your rider'));
    await app.settle();
    await tester.tap(find.bySemanticsLabel('Tip ₹30'));
    await filmstrip(
      tester,
      'order_tip',
      [0, 80, 160, 240, 320, 400, 480, 700],
      columns: 4,
      crop: const Rect.fromLTRB(0, 560, 390, 740),
    );
  });

  testWidgets('checkout, large text on a small phone', (tester) async {
    final app = await open(tester, size: const Size(320, 640), text: 2);
    fill(app, onPrescription);
    await app.push(Paths.checkout);
    await shot(tester, 'order_checkout_large');
  });

  testWidgets('a basket with problems', (tester) async {
    final now = DateTime.now();
    final app = await open(
      tester,
      now: DateTime(now.year, now.month, now.day, 11, 20),
      prepare: (db) {
        void batches(String id, List<StockBatch> batches) =>
            db.put(Col.products, db.find(Col.products, id)!.copyWith(batches: batches));
        batches('vitamin-c-500', const []);
        batches('ors-orange', [StockBatch(batchNo: 'A1', expiry: DateTime(now.year + 1), qty: 3)]);
        batches('nasal-spray-10', [
          StockBatch(batchNo: 'A2', expiry: DateTime(now.year, now.month, now.day), qty: 9),
        ]);
      },
    );
    fill(app, const {
      'vitamin-c-500': 1,
      'ors-orange': 5,
      'nasal-spray-10': 1,
      'paracetamol-650': 1,
      'cough-syrup-100': 1,
    });
    app.container
        .read(cartProvider.notifier)
        .change((c) => c.copyWith(slot: () => slotsFrom(app.all.shop, now).last));
    await app.push(Paths.cart);
    await shot(tester, 'order_cart_trouble');
    await tester.tap(find.textContaining('Update'));
    await filmstrip(tester, 'order_cart_fixed', [80, 200, 400, 900], columns: 4);
    await scrollTo(app, 300);
    await shot(tester, 'order_cart_after_fix');
  });

  testWidgets('coupons', (tester) async {
    final app = await open(tester);
    fill(app, everyday);
    await app.push(Paths.cart);
    await scrollTo(app, 300);
    await tester.tap(find.textContaining(' applied'));
    await app.settle();
    await shot(tester, 'order_coupons');
  });

  testWidgets('a line is swiped away', (tester) async {
    final app = await open(tester);
    fill(app, everyday);
    await app.push(Paths.cart);
    final row = tester.getCenter(find.text('Paracetamol 650').first);
    final finger = await tester.startGesture(row);
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-50, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await shot(tester, 'order_cart_swipe_1');
    await finger.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await shot(tester, 'order_cart_swipe_2');
    await finger.up();
    await filmstrip(
      tester,
      'order_cart_swipe_3',
      [80, 200, 320, 440, 800],
      crop: const Rect.fromLTRB(0, 60, 390, 560),
      columns: 5,
    );
  });

  testWidgets('the code pops out', (tester) async {
    final app = await open(tester);
    await app.push(Paths.customerOrder(liveOrder(app).id));
    await app.settle(1500);
    await tester.tap(find.bySemanticsLabel('Show code'));
    await filmstrip(
      tester,
      'order_code',
      [40, 120, 200, 280, 360, 440, 560, 700, 1000, 1400],
      columns: 5,
      crop: const Rect.fromLTRB(0, 350, 390, 710),
    );
  });

  testWidgets('an order moves on', (tester) async {
    final app = await open(tester, prepare: at(OrderStatus.accepted, packed: 2));
    final order = app.container.read(openOrdersProvider).first;
    await app.push(Paths.customerOrder(order.id));
    await app.settle(1500);
    const shop = 'usr_ravi', kiran = 'usr_kiran';
    for (final line in order.lines) {
      app.as(shop, 'setLinePacked', {'id': order.id, 'productId': line.productId, 'packed': true});
    }
    app.as(shop, 'packOrder', {'id': order.id});
    await filmstrip(tester, 'order_moves_packed', [
      for (var ms = 0; ms <= 700; ms += 100) ms,
    ], columns: 8);
    app
      ..as(kiran, 'setOnline', {'online': true})
      ..as(shop, 'assignRider', {'id': order.id, 'riderId': kiran});
    await app.settle();
    await shot(tester, 'order_waiting_for_rider');
    app.as(kiran, 'pickUp', {'id': order.id, 'code': app.all.get(Col.orders, order.id).pickupCode});
    await filmstrip(tester, 'order_moves_off', [
      for (var ms = 0; ms <= 1050; ms += 150) ms,
    ], columns: 8);
  });

  testWidgets('an order on its way, large text on a small phone', (tester) async {
    final app = await open(tester, size: const Size(320, 640), text: 2);
    await app.push(Paths.customerOrder(liveOrder(app).id));
    await app.settle(1500);
    await shot(tester, 'order_live_large');
  });

  testWidgets('on a tablet', (tester) async {
    final app = await open(tester, size: const Size(834, 1112));
    await shot(tester, 'order_list_tablet');
    await app.push(Paths.customerOrder(liveOrder(app).id));
    await app.settle(1500);
    await shot(tester, 'order_live_tablet');
    fill(app, onPrescription);
    await app.go(Paths.customerHome);
    await app.push(Paths.cart);
    await shot(tester, 'order_cart_tablet');
    await app.push(Paths.checkout);
    await shot(tester, 'order_checkout_tablet');
  });

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('a turned down prescription, $look', (tester) async {
      final app = await open(
        tester,
        dark: dark,
        prepare: (db) {
          at(OrderStatus.placed)(db);
          final order = db
              .all(Col.orders)
              .firstWhere((o) => o.customer.id == 'usr_ananya' && o.status == OrderStatus.placed);
          final rx = db
              .all(Col.prescriptions)
              .firstWhere((rx) => rx.userId == 'usr_ananya' && rx.status == RxStatus.rejected);
          final medicine = db.get(Col.products, 'azithromycin-500');
          db.put(
            Col.orders,
            order.copyWith(
              prescriptionId: () => rx.id,
              lines: [
                order.lines.first.copyWith(
                  productId: medicine.id,
                  name: medicine.name,
                  pack: medicine.pack,
                  needsRx: true,
                ),
                ...order.lines.skip(1),
              ],
            ),
          );
        },
      );
      await app.push(Paths.customerOrder(app.container.read(openOrdersProvider).first.id));
      await app.settle(1500);
      await shot(tester, 'order_rx_no_$look');
      await tester.tap(find.text('Choose another one'));
      await app.settle();
      await shot(tester, 'order_rx_pick_$look');
    });

    testWidgets('sheets of an order, $look', (tester) async {
      final app = await open(tester, dark: dark);
      final past = app.container
          .read(ordersProvider)
          .firstWhere((o) => o.status == OrderStatus.delivered && o.rating == null);
      await app.push(Paths.customerOrder(past.id));
      final stars = tester.getRect(find.byType(StarPicker));
      await tester.tapAt(Offset(stars.left + stars.width * 0.7, stars.center.dy));
      await app.settle();
      await shot(tester, 'order_rate_$look');
      app.router.pop();
      await app.settle();
      await scrollTo(app, 600);
      await tester.tap(find.text('Review what you bought'));
      await app.settle();
      await shot(tester, 'order_review_$look');
      app.router.pop();
      await app.settle();
      await tester.tap(find.text('Get help with this order'));
      await app.settle();
      await shot(tester, 'order_help_$look');
      await tester.tap(find.text('Something is missing'));
      await app.settle();
      final lines = find.descendant(of: find.byType(BagTicks), matching: find.byType(PanelRow));
      await tester.tap(lines.first);
      await app.settle();
      await shot(tester, 'order_help_form_$look');
      await tester.tap(find.byWidgetPredicate((w) => w is RoundButton && w.label == 'Back').last);
      await app.settle();
      await tester.tap(find.text('Something is wrong or damaged'));
      await app.settle();
      await tester.tap(lines.last);
      await app.settle();
      await tester.tap(find.text('Broken or leaking'));
      await app.settle();
      await shot(tester, 'order_help_wrong_$look');
      await tester.tap(find.text('Send'));
      await app.settle(1600);
      await shot(tester, 'order_help_sent_$look');
    });

    testWidgets('how orders end, $look', (tester) async {
      final app = await open(tester, dark: dark);
      final orders = app.container.read(ordersProvider);
      for (final (name, order) in [
        ('cancelled', orders.where((o) => o.status == OrderStatus.cancelled).firstOrNull),
        ('returned', orders.where((o) => o.status == OrderStatus.returned).firstOrNull),
        ('refund', orders.where((o) => !o.status.isFailed && o.refunded.isPositive).firstOrNull),
        ('rated', orders.where((o) => o.rating != null).firstOrNull),
      ]) {
        if (order == null) continue;
        await app.push(Paths.customerOrder(order.id));
        await shot(tester, 'order_end_${name}_$look');
        if (name == 'rated') {
          await scrollTo(app, 2000);
          await shot(tester, 'order_end_${name}_2_$look');
        }
        app.router.pop();
        await app.settle();
      }
      // Watching it happen.
      final live = liveOrder(app);
      await app.push(Paths.customerOrder(live.id));
      app.as(live.rider!.id, 'failDelivery', {'id': live.id, 'reason': 'Nobody was home'});
      await app.settle(1500);
      await shot(tester, 'order_end_now_$look');
    });
  }

  testWidgets('whole pages with very large text', (tester) async {
    final app = await open(tester, size: const Size(320, 2300), text: 2);
    await shot(tester, 'order_large_list');
    Future<void> back() async {
      app.router.pop();
      await app.settle();
    }

    final past = app.container
        .read(ordersProvider)
        .firstWhere((o) => o.status == OrderStatus.delivered && o.rating == null);
    await app.push(Paths.customerOrder(liveOrder(app).id));
    await app.settle(1500);
    await scrollTo(app, 1200);
    await shot(tester, 'order_large_live');
    await back();
    await app.push(Paths.customerOrder(past.id));
    await shot(tester, 'order_large_past');
    await back();
    fill(app, onPrescription);
    await app.push(Paths.cart);
    await shot(tester, 'order_large_cart');
    fill(app, const {});
    await app.settle();
    await shot(tester, 'order_large_empty');
    await back();
    fill(app, everyday);
    await app.push(Paths.checkout);
    await tester.tap(find.text('As soon as possible'));
    await app.settle();
    await tester.tap(find.text('Tomorrow'));
    await app.settle();
    await shot(tester, 'order_large_when');
    await tester.tap(find.text('Cash at the door'));
    await app.settle();
    await shot(tester, 'order_large_pay');
  });

  testWidgets('sheets with very large text', (tester) async {
    final app = await open(tester, size: const Size(320, 1100), text: 2);
    Future<void> back() async {
      app.router.pop();
      await app.settle();
    }

    Future<void> tap(Finder what) async {
      Scrollable.ensureVisible(tester.element(what.first), alignment: 0.5).ignore();
      await app.settle();
      await tester.tap(what.first);
      await app.settle();
    }

    final past = app.container
        .read(ordersProvider)
        .firstWhere((o) => o.status == OrderStatus.delivered && o.rating == null);
    await app.push(Paths.customerOrder(past.id));
    final stars = tester.getRect(find.byType(StarPicker));
    await tester.tapAt(Offset(stars.left + stars.width * 0.7, stars.center.dy));
    await app.settle();
    await shot(tester, 'order_large_rate');
    await back();
    await scrollTo(app, 1400);
    await tap(find.text('Review what you bought'));
    await shot(tester, 'order_large_review');
    await back();
    await tap(find.text('Get help with this order'));
    await shot(tester, 'order_large_help');
    await tap(find.text('Something is wrong or damaged'));
    await tap(find.descendant(of: find.byType(BagTicks), matching: find.byType(PanelRow)));
    await shot(tester, 'order_large_help_form');
    await app.go(Paths.customerOrders);
    fill(app, everyday);
    await app.push(Paths.cart);
    await scrollTo(app, 600);
    await tap(find.textContaining(' applied'));
    await shot(tester, 'order_large_coupons');
  });

  testWidgets('order placed, large text on a small phone', (tester) async {
    final app = await open(tester, size: const Size(320, 640), text: 2);
    await app.go(Paths.orderPlaced(liveOrder(app).id));
    await shot(tester, 'order_placed_large');
  });
}
