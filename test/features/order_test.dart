import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/coupon_offers.dart';
import 'package:pharmacy/features/common/order_words.dart';
import 'package:pharmacy/features/order/order_placed_screen.dart';
import 'package:pharmacy/features/order/widgets/basket_facts.dart';
import 'package:pharmacy/features/order/widgets/checkout_parts.dart';
import 'package:pharmacy/features/order/widgets/other_pack.dart';
import 'package:pharmacy/features/order/widgets/placing.dart';
import 'package:pharmacy/features/order/widgets/safety_block.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';
import '../support/words.dart';

const _ananya = 'usr_ananya', _shop = 'usr_ravi', _rider = 'usr_santhosh';

/// About ₹160 of things that need no prescription.
const _everyday = {'paracetamol-650': 2, 'vitamin-c-500': 1, 'ors-orange': 4};

/// The demo pharmacy behind a connection that can lose an answer.
final class _Server extends PharmacyServer {
  _Server(super.inner);

  /// Every order as it was asked for.
  final asked = <String>[];

  /// What happens to the next answers. After those, all is well.
  final faults = <AppFault>[];

  /// Whether an order gets through when its answer is lost.
  bool arrives = true;

  /// How long an answer takes.
  Duration pause = Duration.zero;

  /// Like the real one, it knows an order that comes again and gives the first answer.
  final _answers = <String, Object?>{};

  Engine get engine => inner.engine;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    if (method != 'placeOrder') return inner.call(method, args);
    final key = jsonEncode(args);
    asked.add(key);
    final fault = faults.isEmpty ? null : faults.removeAt(0);
    if (fault == null || arrives) _answers[key] ??= await inner.call(method, args);
    await Future<void>.delayed(pause);
    if (fault != null) throw fault;
    return _answers[key];
  }
}

/// Everything that is handed to another app from now on.
List<ShareParams> catchShares() {
  final sent = <ShareParams>[], before = Share.sender;
  Share.sender = (params) async {
    sent.add(params);
    return const ShareResult('', ShareResultStatus.success);
  };
  addTearDown(() => Share.sender = before);
  return sent;
}

/// What the hand feels from now on.
List<String> catchHaptics(WidgetTester tester) {
  final felt = <String>[], phone = tester.binding.defaultBinaryMessenger;
  phone.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') felt.add('${call.arguments}'.split('.').last);
    return null;
  });
  addTearDown(() => phone.setMockMethodCallHandler(SystemChannels.platform, null));
  return felt;
}

/// A round button, by what it says to a screen reader.
Finder round(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

extension on TestApp {
  Cart get cart => container.read(cartProvider);
  CartView get view => container.read(cartViewProvider);

  void edit(Cart Function(Cart) change) => container.read(cartProvider.notifier).change(change);
  void fill(Map<String, int> items) => edit((c) => c.copyWith(items: items));

  /// Ananya's orders, newest first.
  List<Order> get orders =>
      [...all.all(Col.orders).where((o) => o.customer.id == _ananya)]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Order order(String id) => all.get(Col.orders, id);

  /// What the headline of the order page or the first card says.
  String get news {
    final story = tester.widget<StoryHeadline>(find.byType(StoryHeadline).first).story;
    return story.headline;
  }

  Finder get _page => find.byType(CustomScrollView).last;

  /// Scrolls until [what] exists, brings it to the middle and taps it.
  Future<void> press(Finder what) async {
    await find_(what);
    await tester.tap(what.first);
    await settle();
  }

  Future<void> find_(Finder what) async {
    for (var i = 0; i < 14 && what.evaluate().isEmpty; i++) {
      await tester.drag(_page, const Offset(0, -240));
      await settle(300);
    }
    final target = tester.element(what.first);
    if (Scrollable.maybeOf(target) != null) {
      Scrollable.ensureVisible(target, alignment: 0.5).ignore();
      await settle(200);
    }
  }

  Future<void> say(String words) => press(find.text(words));

  Future<void> swipe() async {
    final track = tester.getRect(find.byType(SwipeToConfirm));
    await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
    // The celebration, and the track that keeps its tick for a moment.
    await settle(2600);
  }

  /// Goes over from the demo to a pharmacy with a server.
  Future<_Server> connect() => connectTo(_Server.new, Role.customer);

  /// Places an order without the screens. Returns its id.
  String ordered(
    Map<String, int> items, {
    PayMethod pay = PayMethod.cash,
    String? prescriptionId,
    bool useWallet = false,
  }) {
    final now = container.read(clockProvider)();
    final draft = OrderDraft(
      items: [
        for (final MapEntry(key: id, value: qty) in items.entries)
          CartItem(productId: id, qty: qty),
      ],
      addressId: 'adr_home',
      slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
      payMethod: pay,
      prescriptionId: prescriptionId,
      useWallet: useWallet,
    );
    return Order.fromJson(asJson(as(_ananya, 'placeOrder', draft.toJson()))).id;
  }

  /// The shop accepts a placed order and puts everything in the bag.
  void pack(String id) {
    as(_shop, 'acceptOrder', {'id': id});
    for (final line in order(id).lines) {
      as(_shop, 'setLinePacked', {'id': id, 'productId': line.productId, 'packed': true});
    }
    as(_shop, 'packOrder', {'id': id});
  }

  /// Takes a placed order to the point where it is on the road with [_rider].
  void sendOff(String id) {
    pack(id);
    this
      ..as(_rider, 'setOnline', {'online': true})
      ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider})
      ..as(_rider, 'pickUp', {'id': id, 'code': order(id).pickupCode});
  }
}

void main() {
  Future<TestApp> customer(
    WidgetTester tester, {
    String path = Paths.customerOrders,
    void Function(Db db)? prepare,
    DateTime? now,
    bool lessMotion = false,
  }) => startApp(
    tester,
    role: Role.customer,
    path: path,
    prepare: prepare,
    now: now,
    lessMotion: lessMotion,
  );

  /// Changes a product before the app starts.
  void Function(Db db) product(String id, Product Function(Product p) change) =>
      (db) => db.put(Col.products, change(db.get(Col.products, id)));

  group('every page', () {
    /// Names, amounts and lists as long as they get in life.
    void stretch(Db db) {
      const long = 'Venkatanarasimharajuvaripeta Subrahmanyam';
      for (final p in db.all(Col.products).toList()) {
        db.put(
          Col.products,
          p.copyWith(
            name: '${p.name} Prolonged Release Gastro Resistant Tablets',
            price: Money.of(24890.5),
            mrp: Money.of(25990),
            maxPerOrder: 20,
          ),
        );
      }
      for (final a in db.all(Col.addresses).toList()) {
        db.put(Col.addresses, a.copyWith(label: 'The office behind the old railway station'));
      }
      for (final o in db.all(Col.orders).where((o) => o.customer.id == _ananya).toList()) {
        db.put(
          Col.orders,
          o.copyWith(
            lines: [
              for (var i = 0; i < 4; i++)
                for (final l in o.lines)
                  l.copyWith(name: '${l.name} Prolonged Release Gastro Resistant Tablets', qty: 20),
            ],
            bill: o.bill.copyWith(
              subtotal: Money.of(128450.5),
              tip: Money.of(1000),
              total: Money.of(129495.5),
              walletUsed: Money.of(12845.5),
            ),
            rider: o.rider == null
                ? null
                : () => o.rider!.copyWith(name: long, detail: 'Electric scooter · KA 01 AB 12345'),
            customerNote: 'Ring twice. ' * 20,
            shopNote: 'We replaced one strip. ' * 10,
          ),
        );
      }
    }

    for (final (name, size, text, dark) in const [
      ('a small phone with large text', Size(320, 640), 2.0, true),
      ('a phone', Size(390, 844), 1.0, false),
      ('a phone on its side', Size(844, 390), 1.0, false),
      ('a tablet', Size(834, 1112), 1.3, false),
    ]) {
      testWidgets('fits $name from top to bottom', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          path: Paths.customerOrders,
          size: size,
          text: text,
          dark: dark,
          prepare: stretch,
        );
        Order one(bool Function(Order o) test) => app.orders.firstWhere(test);
        final open = one((o) => o.status.isOpen);
        final pages = [
          Paths.customerOrders,
          Paths.customerOrder(open.id),
          Paths.customerOrder(one((o) => o.status == OrderStatus.delivered).id),
          Paths.customerOrder(one((o) => o.status == OrderStatus.cancelled).id),
          Paths.orderPlaced(open.id),
          Paths.cart,
          Paths.checkout,
        ];
        app
          ..fill(const {'metformin-500': 20, 'vitamin-c-500': 1, 'ors-orange': 18})
          ..edit((c) => c.copyWith(note: 'Ring twice. ' * 20, useWallet: true));
        for (final path in pages) {
          await app.go(Paths.customerHome);
          await app.go(path);
          for (var i = 0; i < 12; i++) {
            expect(tester.takeException(), isNull, reason: '$path, $i screens down');
            await tester.dragFrom(Offset(8, size.height - 150), Offset(0, -size.height * 0.5));
            await app.settle(200);
          }
        }
        // The rider comes and goes while it is on show.
        await app.go(Paths.customerOrder(open.id));
        app.as(open.rider!.id, 'arrive', {'id': open.id});
        await app.settle();
        app.as(open.rider!.id, 'deliver', {
          'id': open.id,
          'code': open.deliveryCode,
          'paidBy': 'upi',
        });
        await app.settle(5000);
        expect(tester.takeException(), isNull);
      });
    }

    for (final text in const [1.0, 1.3, 1.5]) {
      testWidgets('tears no word when letters are $text times as large', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          path: Paths.customerOrders,
          size: const Size(360, 780),
          text: text,
          lessMotion: true,
        );
        app.fill(const {
          'paracetamol-650': 2,
          'metformin-500': 1,
          'cough-syrup-100': 1,
          'nasal-spray-10': 1,
          'calcium-d3-500': 1,
        });
        final torn = <String>{};
        for (final path in [
          Paths.customerOrders,
          for (final status in [OrderStatus.pickedUp, OrderStatus.delivered, OrderStatus.cancelled])
            Paths.customerOrder(app.orders.firstWhere((o) => o.status == status).id),
          Paths.cart,
          Paths.checkout,
        ]) {
          await app.go(Paths.customerHome);
          await app.go(path);
          for (var i = 0; i < 9; i++) {
            final words = tornWords(tester, find.byType(Scaffold).last);
            torn.addAll({for (final word in words) '$word on $path'});
            await tester.dragFrom(const Offset(8, 600), const Offset(0, -400));
            await app.settle(200);
          }
        }
        expect(torn, isEmpty);
      });
    }

    testWidgets('can be used by touch and by ear', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await customer(tester, lessMotion: true);
      app.fill(const {'metformin-500': 2, 'vitamin-c-500': 1});
      final open = app.orders.firstWhere((o) => o.status.isOpen);
      final past = app.orders.firstWhere((o) => o.status == OrderStatus.delivered);
      for (final path in [
        Paths.customerOrders,
        Paths.customerOrder(open.id),
        Paths.customerOrder(past.id),
        Paths.orderPlaced(open.id),
        Paths.cart,
        Paths.checkout,
      ]) {
        await app.go(Paths.customerHome);
        await app.go(path);
        // Further down, rows that are half under the title bar would count as too low.
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: path);
        for (var i = 0; i < 4; i++) {
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: path);
          await tester.dragFrom(const Offset(8, 600), const Offset(0, -420));
          await app.settle(200);
        }
      }
      semantics.dispose();
    });
  });

  group('basket', () {
    testWidgets('changes how many, and says why there is no more', (tester) async {
      final app = await customer(tester);
      app.fill(const {'paracetamol-650': 1});
      await app.push(Paths.cart);
      final before = app.view.bill.total;
      final more = find.bySemanticsLabel('One more Paracetamol 650');
      await tester.tap(more);
      await app.settle();
      expect(app.cart.items['paracetamol-650'], 2);
      expect(app.view.bill.total, greaterThan(before));
      await tester.tap(more);
      await app.settle(500);
      expect(app.cart.items['paracetamol-650'], 2, reason: 'one order may take two');
      final p = app.all.get(Col.products, 'paracetamol-650');
      expect(find.text(app.container.read(cartProvider.notifier).whyNoMore(p)), findsOne);
    });

    testWidgets('a line can be swiped away and brought back', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.cart);
      await tester.drag(find.text('Vitamin C 500'), const Offset(-260, 0));
      await app.settle();
      expect(app.cart.items.keys, isNot(contains('vitamin-c-500')));
      expect(find.text('Vitamin C 500 removed'), findsOne);
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(app.cart.items, _everyday);
      expect([...app.cart.items.keys], [..._everyday.keys], reason: 'back in its old place');
    });

    testWidgets('what cannot be delivered is put right in one tap', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) {
          product('vitamin-c-500', (p) => p.copyWith(batches: const []))(db);
          product(
            'ors-orange',
            (p) => p.copyWith(
              batches: [StockBatch(batchNo: 'A1', expiry: DateTime(2028), qty: 3)],
            ),
          )(db);
        },
      );
      app.fill(_everyday);
      await app.push(Paths.cart);
      expect(find.text('Out of stock'), findsWidgets);
      expect(find.text('Only 3 left'), findsOne);
      expect(find.text('Checkout'), findsNothing);
      await app.say('Make it 3');
      expect(app.cart.items['ors-orange'], 3);
      await app.say('Update the basket');
      expect(app.cart.items, {'paracetamol-650': 2, 'ors-orange': 3});
      expect(find.text('Checkout'), findsOne);
    });

    testWidgets('says when something expires before the chosen time', (tester) async {
      final app = await customer(
        tester,
        prepare: product(
          'nasal-spray-10',
          (p) => p.copyWith(
            batches: [StockBatch(batchNo: 'A1', expiry: DateTime(2026, 6, 18), qty: 9)],
          ),
        ),
      );
      final now = app.container.read(clockProvider)();
      app
        ..fill(const {'nasal-spray-10': 1, 'paracetamol-650': 1})
        ..edit((c) => c.copyWith(slot: () => slotsFrom(app.all.shop, now).last));
      await app.push(Paths.cart);
      expect(find.textContaining('Expires before'), findsOne);
      await app.say('Deliver sooner');
      expect(app.cart.slot, isNull);
      expect(app.container.read(troubleProvider), isEmpty);
    });

    testWidgets('a prescription medicine waits for a prescription', (tester) async {
      final app = await customer(tester);
      app.fill(const {'azithromycin-500': 1});
      await app.push(Paths.cart);
      expect(find.text('Checkout'), findsNothing);
      expect(find.text('Choose one'), findsOne);
      // The one the pharmacist did not accept is not offered.
      expect(find.text('Vihaan Rao'), findsNothing);
      await app.say('Karthik Rao');
      expect(app.container.read(basketRxProvider)!.patientName, 'Karthik Rao');
      expect(find.text('Checkout'), findsOne);
    });

    testWidgets('chooses the approved prescription by itself', (tester) async {
      final app = await customer(tester);
      app.fill(const {'metformin-500': 2});
      await app.push(Paths.cart);
      expect(find.text('Added'), findsOne);
      expect(find.text('Checkout'), findsOne);
    });

    testWidgets('says why the chosen prescription is no good', (tester) async {
      final app = await customer(tester);
      app
        ..as(_shop, 'reviewPrescription', {
          'id': 'rx_ananya',
          'approve': false,
          'found': {'azithromycin-500': false},
        })
        ..fill(const {'metformin-500': 2, 'azithromycin-500': 1})
        ..edit((c) => c.copyWith(prescriptionId: () => 'rx_ananya'));
      await app.push(Paths.cart);
      expect(
        find.text(
          'Azithromycin 500 is not on that prescription. Order it separately, with another one.',
        ),
        findsOne,
      );
      expect(find.text('Choose a prescription'), findsOne);
      app.fill(const {'metformin-500': 2});
      await app.settle();
      expect(find.text('Checkout'), findsOne);
    });

    testWidgets('one that does not list the medicine goes along to be checked', (tester) async {
      final app = await customer(tester);
      app
        ..fill(const {'azithromycin-500': 1})
        ..edit((c) => c.copyWith(prescriptionId: () => 'rx_ananya'));
      await app.push(Paths.cart);
      expect(find.text('Added'), findsNothing);
      expect(find.widgetWithText(Tag, 'Will be checked'), findsOne);
      expect(
        find.text('The pharmacist looks for Azithromycin 500 on it before packing.'),
        findsOne,
      );
      await app.push(Paths.checkout);
      await app.find_(find.text('Prescription for Lakshmi Rao'));
      expect(find.text('Will be checked'), findsOne);
    });

    testWidgets('one that was good for one order stays in sight, but cannot go again', (
      tester,
    ) async {
      final app = await customer(tester);
      app.as(_shop, 'reviewPrescription', {
        'id': 'rx_ananya',
        'approve': true,
        'onceOnly': true,
        'found': {'azithromycin-500': true},
      });
      final gone = app.all.get(Col.prescriptions, 'rx_ananya').usedOn;
      expect(gone, isNotNull);
      app.fill(const {'azithromycin-500': 1});
      await app.push(Paths.cart);
      expect(find.text('Choose one'), findsOne);
      await app.press(find.text('Used on $gone'));
      expect(app.container.read(basketRxProvider), isNull);
      expect(find.text('Checkout'), findsNothing);
      // The news about it leads to a new one, like the last card in the row.
      await tester.tap(
        find.descendant(of: find.byType(Overlay), matching: find.text('Add one')).last,
      );
      await app.settle();
      expect(app.path, Paths.newPrescription);
    });

    testWidgets('people without a prescription can leave those items out', (tester) async {
      final app = await customer(tester);
      const items = {'azithromycin-500': 1, 'paracetamol-650': 1};
      app.fill(items);
      await app.push(Paths.cart);
      await app.say('Remove this item instead');
      expect(app.cart.items, {'paracetamol-650': 1});
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(app.cart.items, items);
    });

    testWidgets('an allergy is pointed out and stops nobody', (tester) async {
      final app = await customer(tester);
      app.fill(const {'amoxicillin-500': 1});
      await app.push(Paths.cart);
      await app.find_(find.text('Ask the pharmacist'));
      expect(find.textContaining('Lakshmi'), findsWidgets);
      await app.say('Karthik Rao');
      expect(find.text('Checkout'), findsOne);
    });

    testWidgets('an allergy to a brand counts for the same medicine under another name', (
      tester,
    ) async {
      final app = await customer(tester);
      final plain = app.all.get(Col.products, 'paracetamol-650').toJson();
      app
        ..as(_shop, 'saveProduct', {...plain, 'id': '', 'name': 'Febrolin', 'barcode': null})
        ..as(_ananya, 'savePatient', {
          ...app.me.patients.last.toJson(),
          'allergies': ['Febrolin'],
        })
        ..fill(const {'paracetamol-650': 1});
      await app.push(Paths.cart);
      await app.find_(find.text('Ask the pharmacist'));
      expect(find.textContaining(app.me.patients.last.name.split(' ').first), findsWidgets);
    });

    testWidgets('the best coupon goes on by itself, until somebody takes it off', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      final before = app.view.bill.total, fee = app.all.shop.deliveryFee;
      app.router.push<void>(Paths.cart).ignore();
      await app.settle(700);
      expect(find.text('Save $fee'), findsOne, reason: 'first they see what it costs without');
      await app.settle();
      expect(app.cart.couponCode, 'FREERIDE');
      expect(app.view.bill.total, before - fee);
      expect(find.text('FREERIDE applied'), findsOne);
      expect(find.text('You save $fee'), findsOne);
      // For more in the basket another one is worth more.
      app.fill(const {'bp-monitor': 1});
      await app.settle();
      final best = app.container.read(bestCouponProvider)!.coupon.code;
      expect(best, isNot('FREERIDE'));
      expect(app.cart.couponCode, best);
      app.fill(_everyday);
      await app.settle();
      expect(app.cart.couponCode, 'FREERIDE');

      await app.press(round('Remove coupon'));
      expect((app.cart.couponCode, app.view.bill.total), (null, before));
      app.router.pop();
      await app.settle();
      await app.push(Paths.cart);
      await app.settle();
      expect(app.cart.couponCode, isNull, reason: 'they did not want it');
      expect(find.text('Save $fee'), findsOne);
    });

    testWidgets('a coupon can be chosen, and says why a code does not work', (tester) async {
      final app = await customer(tester);
      app
        ..fill(_everyday)
        ..edit((c) => c.copyWith(couponCode: () => null));
      await app.push(Paths.cart);
      final before = app.view.bill.total;
      await app.say('With FREERIDE');
      expect(find.text('Best for you'), findsOne);
      expect(find.text('FESTIVE25'), findsNothing, reason: 'it is over');
      await tester.enterText(find.byType(EditableText).last, 'nosuch');
      await tester.tap(find.text('Apply').last);
      await app.settle();
      expect(find.text('We do not know the code NOSUCH.'), findsOne);
      await tester.enterText(find.byType(EditableText).last, 'save50');
      await tester.tap(find.text('Apply').last);
      await app.settle();
      expect(app.cart.couponCode, isNull);
      expect(find.textContaining('₹499'), findsWidgets);
      await tester.tap(find.text('Best for you'));
      await app.settle();
      expect(app.cart.couponCode, 'FREERIDE');
      expect(app.view.bill.total, before - app.all.shop.deliveryFee);
      expect(find.text('FREERIDE applied'), findsOne);
      await tester.tap(round('Remove coupon'));
      await app.settle();
      expect(app.cart.couponCode, isNull);
    });

    testWidgets('says what was rounded for an amount without small change', (tester) async {
      final app = await customer(tester);
      app.fill(const {'paracetamol-650': 1});
      await app.push(Paths.cart);
      final Bill(:roundOff, :total) = app.view.bill;
      expect((roundOff.isZero, total.minor % 100), (false, 0));
      await app.find_(find.text('Round off'));
      expect(find.text(roundOff.format(plus: true)), findsOne);
    });

    testWidgets('bringing it is one amount, and a tap says what it is made of', (tester) async {
      final app = await customer(tester);
      app
        ..fill(_everyday)
        ..edit((c) => c.copyWith(couponCode: () => null));
      await app.push(Paths.cart);
      final Bill(:deliveryFee, :expressFee, :handlingFee) = app.view.bill;
      final all = deliveryFee + expressFee + handlingFee;
      expect(find.text('Express'), findsNothing);
      await app.press(find.bySemanticsLabel('Delivery, $all'));
      expect(
        find.text('Delivery $deliveryFee, right away $expressFee, packing $handlingFee'),
        findsOne,
      );
      expect(find.bySemanticsLabel(RegExp('^Delivery, $all. Delivery')), findsOne);
    });

    testWidgets('free delivery stays free, and what is left to pay has its own name', (
      tester,
    ) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.cart);
      final Bill(:deliveryFee, :expressFee, :handlingFee) = app.view.bill;
      expect(
        (deliveryFee.isZero, expressFee.isPositive, handlingFee.isPositive),
        (true, true, true),
      );
      expect(find.text('Delivery is free'), findsOne);
      await app.find_(find.text('Right away and packing'));
      expect(
        find.byWidgetPredicate((w) => w is RollingMoney && w.value == expressFee + handlingFee),
        findsOne,
      );
      expect(find.text('Free'), findsOne);
      expect(find.bySemanticsLabel(RegExp('^Delivery, ₹')), findsNothing);
    });

    testWidgets('points pay for a part of it', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.cart);
      final before = app.view.bill.total;
      await app.press(find.textContaining(RegExp(r'^Use \d+ points$')));
      expect(app.view.bill.pointsUsed, greaterThan(0));
      expect(app.view.bill.total, lessThan(before));
    });

    testWidgets('an empty one leads somewhere', (tester) async {
      final app = await customer(tester);
      await app.push(Paths.cart);
      expect(find.text('Your basket is empty'), findsOne);
      await app.find_(find.text('Buy again'));
      await app.press(find.bySemanticsLabel(RegExp('^Add ')));
      expect(app.cart.units, 1);
      expect(find.text('Checkout'), findsOne);
      app.fill(const {});
      await app.settle();
      await app.say('Browse the shop');
      expect(app.path, Paths.customerHome);
    });
  });

  group('checkout', () {
    testWidgets('most people only swipe', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      final before = app.orders.length;
      final total = app.view.bill.total;
      expect(find.text('Swipe to order, $total'), findsOne);
      await app.swipe();
      final order = app.orders.first;
      expect(app.orders, hasLength(before + 1));
      expect(order.status, OrderStatus.placed);
      expect(order.bill.total, total);
      expect(order.payMethod, PayMethod.cash);
      expect({for (final l in order.lines) l.productId: l.qty}, _everyday);
      expect(app.path, Paths.orderPlaced(order.id));
      expect(app.cart.isEmpty, isTrue);
      expect(find.text('Order placed!'), findsOne);
      expect(find.textContaining(order.number), findsOne);
    });

    testWidgets('a keyboard is enough', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      final before = app.orders.length;
      bool isThere() =>
          primaryFocus?.context?.findAncestorWidgetOfExactType<SwipeToConfirm>() != null;
      for (var i = 0; i < 40 && !isThere(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(isThere(), isTrue);
      expect(app.orders, hasLength(before));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await app.settle(3000);
      expect(app.orders, hasLength(before + 1));
      expect(app.path, Paths.orderPlaced(app.orders.first.id));
    });

    testWidgets('a later time, a card, a tip and a note go along', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.say('As soon as possible');
      await app.say('Tomorrow');
      final slot = app.cart.slot!;
      expect(slot.start.day, 19);
      expect(app.view.bill.expressFee.isZero, isTrue);
      await app.say('Cash at the door');
      await app.say('Card');
      expect(find.text('Card at the door'), findsOne);
      expect(find.bySemanticsLabel('Tip ₹20'), findsNothing, reason: 'nobody has to look at it');
      await app.say('Tip your rider');
      await app.press(find.bySemanticsLabel('Tip ₹20'));
      expect(find.text('₹20, all of it goes to them'), findsOne);
      await app.say('Add a note');
      await tester.enterText(find.byType(EditableText).last, 'The blue gate');
      await app.say('Save the note');
      expect(find.text('The blue gate'), findsOne);
      await app.swipe();
      final order = app.orders.first;
      expect(order.slot!.start, slot.start);
      expect(order.payMethod, PayMethod.card);
      expect(order.bill.tip, Money.of(20));
      expect(order.customerNote, 'The blue gate');
      expect(find.text('We bring it tomorrow'), findsOne);
    });

    testWidgets('right away costs more, and says so where it is chosen', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.say('As soon as possible');
      expect(find.text('As soon as possible, +\u2060${app.all.shop.expressFee}'), findsOne);
      app.as(
        app.person(Role.admin).id,
        'saveSettings',
        app.all.shop.copyWith(expressFee: Money.zero).toJson(),
      );
      await app.settle();
      expect(find.text('As soon as possible'), findsNWidgets(2), reason: 'the row and the chip');
    });

    testWidgets('a day on which the shop is closed says so', (tester) async {
      // It is a Thursday.
      final app = await customer(
        tester,
        prepare: (db) => db.put(
          Col.settings,
          db.shop.copyWith(
            closedWeekdays: const [DateTime.friday],
            closedDates: [DateTime(2026, 6, 21), DateTime(2026, 6, 22)],
          ),
        ),
      );
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.say('As soon as possible');
      final chips = tester.widget<ChoiceChips<DateTime?>>(find.byType(ChoiceChips<DateTime?>));
      expect([for (final c in chips.options) c.label].skip(1), [
        'Today',
        'Tomorrow, closed',
        'Saturday',
        'Sunday to Monday, closed',
        'Tuesday',
      ]);
      await app.say('Tomorrow, closed');
      expect(app.cart.slot, isNull);
      await app.say('Saturday');
      expect(app.cart.slot!.start.day, 20);
    });

    testWidgets('in another time zone than the shop the times are by this phone', (tester) async {
      // There it is an hour and a half later than here.
      final ahead = DateTime(2026, 6, 18).timeZoneOffset.inMinutes + 90;
      final app = await customer(
        tester,
        prepare: (db) => db.put(
          Col.settings,
          db.shop.copyWith(opensAt: 8 * 60, closesAt: 22 * 60, utcOffset: () => ahead),
        ),
      );
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.say('As soon as possible');
      expect(find.textContaining('In the shop it is 12:50 pm now.'), findsOne);
      await app.say('Tomorrow');
      expect(find.bySemanticsLabel('6:30 am to 8:30 am'), findsOne);
      expect(app.cart.slot!.start, DateTime(2026, 6, 19, 8, 30));
      await app.swipe();
      expect(app.orders.first.slot!.start, DateTime(2026, 6, 19, 8, 30));
    });

    testWidgets('the rider brings change for the note they pay with', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      final due = app.view.bill.payable, note = Money.of(500);
      await app.say('Cash at the door');
      expect(find.text('What will you pay with?'), findsOne);
      await app.say('$note');
      expect(find.text('You pay with $note and get ${note - due} back'), findsOne);
      await app.say('UPI');
      expect(find.text('What will you pay with?'), findsNothing);
      await app.say('Cash');
      expect(find.text('You pay with $note and get ${note - due} back'), findsOne);
      await app.swipe();
      final order = app.orders.first;
      expect((order.payWith, order.changeToBring), (note, note - due));

      await app.go(Paths.customerOrder(order.id));
      await app.find_(find.text('You pay with $note'));
      expect(find.text('It comes to $due. The rider brings ${note - due} change.'), findsOne);
      app
        ..sendOff(order.id)
        ..as(_rider, 'arrive', {'id': order.id});
      await app.settle();
      expect(
        find.text('Give your code and $note to get the bag and ${note - due} back'),
        findsWidgets,
      );
    });

    testWidgets('the wallet pays all of it, or the first part', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.say('Cash at the door');
      await app.say('Wallet');
      expect(find.text('Paid from your wallet'), findsOne);
      // It pays whole amounts, so that the rest can be counted out.
      final wallet = app.view.wallet.floor();
      // Too much for the wallet now, so the rest has to come from somewhere else.
      app.fill(const {'bp-monitor': 1});
      await app.settle();
      final short = app.view.bill.payable;
      expect(app.view.bill.walletUsed, wallet);
      await app.say('Pay the other $short in cash');
      expect(app.cart.payMethod, PayMethod.cash);
      expect(app.cart.useWallet, isTrue);
      await app.swipe();
      expect(app.orders.first.bill.walletUsed, wallet);
      expect(app.orders.first.bill.payable, short);
    });

    testWidgets('an address too far away', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) {
          final amma = db.get(Col.addresses, 'adr_amma');
          db.put(Col.addresses, amma.copyWith(at: GeoPoint(amma.at.lat + 0.4, amma.at.lng)));
        },
      );
      app
        ..fill(_everyday)
        ..edit((c) => c.copyWith(addressId: () => 'adr_amma'));
      await app.push(Paths.checkout);
      expect(find.byType(SwipeToConfirm), findsNothing);
      expect(find.textContaining('We deliver up to'), findsOne);
      await app.say('Choose another address');
      await app.say('Work');
      expect(app.cart.addressId, 'adr_work');
      expect(find.textContaining('We deliver up to'), findsNothing);
      expect(find.byType(SwipeToConfirm), findsOne);
    });

    testWidgets('shows a price that changes meanwhile', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      final p = app.all.get(Col.products, 'vitamin-c-500');
      app.as(_shop, 'saveProduct', p.copyWith(price: p.price - Money.of(5)).toJson());
      await app.settle();
      expect(find.text('Prices changed'), findsOne);
      expect(find.textContaining('it was ${p.price}'), findsOne);
      expect(find.text('Swipe to order, ${app.view.bill.total}'), findsOne);
      await app.swipe();
      expect(app.orders.first.bill.total, lessThan(Money.of(203.6)));
    });

    testWidgets('a refusal leaves the basket and allows another swipe', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      server
        ..arrives = false
        ..faults.add(const AppFault('price-changed', 'Prices changed while you were shopping.'));
      final before = app.orders.length;
      await app.swipe();
      expect(app.path, Paths.checkout);
      expect(app.cart.items, _everyday);
      expect(find.textContaining('Prices changed while'), findsOne);
      expect(find.textContaining('did not hear back'), findsNothing);
      await app.swipe();
      expect(app.orders, hasLength(before + 1));
      expect(app.cart.isEmpty, isTrue);
    });

    testWidgets('a code that the shop refuses can be taken off', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app
        ..fill(_everyday)
        ..edit((c) => c.copyWith(couponCode: () => 'FREERIDE'));
      await app.push(Paths.checkout);
      expect(app.view.bill.couponCode, 'FREERIDE');
      server
        ..arrives = false
        ..faults.add(const AppFault('coupon', 'FREERIDE is not for this number.'));
      await app.swipe();
      expect(find.textContaining('not for this number'), findsOne);
      expect(find.byType(SwipeToConfirm), findsNothing);
      await app.say('Take FREERIDE off');
      expect(app.cart.couponCode, isNull);
      await app.swipe();
      expect(app.orders.first.bill.couponCode, isNull);
      expect(app.path, Paths.orderPlaced(app.orders.first.id));
    });

    testWidgets('something sells out at the last moment', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      final p = app.all.get(Col.products, 'vitamin-c-500');
      app.as(_shop, 'saveProduct', p.copyWith(active: true).toJson());
      for (final b in p.batches) {
        app.as(_shop, 'adjustStock', {
          'id': p.id,
          'batchNo': b.batchNo,
          'qty': 0,
          'reason': 'Counted again',
        });
      }
      await app.settle();
      expect(find.text('Your basket needs a look'), findsOne);
      expect(find.byType(SwipeToConfirm), findsNothing);
      await app.say('Update the basket');
      expect(app.cart.items.keys, isNot(contains('vitamin-c-500')));
      expect(find.byType(SwipeToConfirm), findsOne);
    });

    testWidgets('the shop closes, so the next possible time is chosen', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      app.as(_shop, 'setShopOpen', {'open': false});
      await app.settle();
      expect(app.cart.slot, isNotNull);
      expect(find.textContaining('The shop is closed now'), findsOne);
      expect(find.text('As soon as possible'), findsNothing);
      await app.swipe();
      expect(app.orders.first.isScheduled, isTrue);
    });

    testWidgets('an answer that gets lost does not order twice', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      final before = app.orders.length;
      // Neither the order nor the answer gets through the first time, the answer alone the
      // second time.
      server
        ..arrives = false
        ..faults.addAll(const [AppFault.offline(), AppFault('no-answer', 'No answer.')]);
      await app.swipe();
      expect(find.textContaining('did not hear back'), findsOne);
      expect(app.orders, hasLength(before));
      expect(app.cart.items, _everyday);
      // Time goes on, and it is still the same order.
      await app.settle(4000);
      await app.swipe();
      await app.settle(4000);
      await app.swipe();
      expect(server.asked, hasLength(3));
      expect(server.asked.toSet(), hasLength(1), reason: 'the server must recognise it');
      expect(app.orders, hasLength(before + 1));
      expect(app.path, Paths.orderPlaced(app.orders.first.id));
      expect(app.cart.isEmpty, isTrue);
    });

    testWidgets('goes on by itself when a lost order turns up', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      server.faults.add(const AppFault('no-answer', 'No answer.'));
      await app.swipe();
      final order = app.orders.first;
      expect(server.asked, hasLength(1));
      expect(app.path, Paths.orderPlaced(order.id));
      expect(app.cart.isEmpty, isTrue);
    });

    testWidgets('remembers a lost order when the page is left', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      server
        ..arrives = false
        ..faults.add(const AppFault.offline());
      await app.swipe();
      app.router.pop();
      await app.settle(4000);
      await app.push(Paths.checkout);
      expect(find.textContaining('did not hear back'), findsOne);
      await app.swipe();
      expect(server.asked, hasLength(2));
      expect(server.asked.toSet(), hasLength(1));
      expect(app.cart.isEmpty, isTrue);
    });

    testWidgets('empties the basket when people leave before the answer', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      server.pause = const Duration(seconds: 3);
      final track = tester.getRect(find.byType(SwipeToConfirm));
      await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
      await app.settle(600);
      app.router.pop();
      await app.settle(4000);
      expect(app.path, Paths.customerOrders);
      expect(app.cart.isEmpty, isTrue);
      final order = app.orders.first;
      await tester.tap(find.text('Follow it'));
      await app.settle();
      expect(app.path, Paths.customerOrder(order.id));
    });

    testWidgets('goes out once when people come back and swipe before the answer', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      server.pause = const Duration(seconds: 5);
      final before = app.orders.length;
      Future<void> swipe() async {
        final track = tester.getRect(find.byType(SwipeToConfirm));
        await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
        await app.settle(600);
      }

      await app.push(Paths.checkout);
      await swipe();
      app.router.pop();
      await app.settle(600);
      await app.push(Paths.checkout);
      await swipe();
      await app.settle(6000);
      expect(
        server.asked,
        hasLength(1),
        reason: 'the server would take another one for a new order',
      );
      expect(app.orders, hasLength(before + 1));
      expect(app.path, Paths.orderPlaced(app.orders.first.id));
      expect(app.cart.isEmpty, isTrue);
    });

    testWidgets('says so when people leave and the order does not go through', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      server
        ..arrives = false
        ..pause = const Duration(seconds: 3)
        ..faults.add(const AppFault('price-changed', 'Prices changed while you were shopping.'));
      final before = app.orders.length;
      final track = tester.getRect(find.byType(SwipeToConfirm));
      await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
      await app.settle(600);
      app.router.pop();
      await app.settle(4000);
      expect(app.path, Paths.customerOrders);
      expect(find.text('Your order needs another look'), findsOne);
      expect(app.orders, hasLength(before));
      expect(app.cart.items, _everyday);
      await tester.tap(find.text('Check it'));
      await app.settle();
      expect(app.path, Paths.checkout);
      expect(find.byType(SwipeToConfirm), findsOne);
    });

    testWidgets('after a lost answer a change makes it a new order', (tester) async {
      final app = await customer(tester);
      final server = await app.connect();
      app.fill(_everyday);
      await app.push(Paths.checkout);
      server
        ..arrives = false
        ..faults.add(const AppFault.offline());
      await app.swipe();
      await app.say('Tip your rider');
      await app.press(find.bySemanticsLabel('Tip ₹10'));
      expect(find.textContaining('did not hear back'), findsNothing);
      await app.swipe();
      expect(server.asked.toSet(), hasLength(2));
      expect(app.orders.first.bill.tip, Money.of(10));
    });

    testWidgets('with nothing in the basket', (tester) async {
      final app = await customer(tester, path: Paths.checkout);
      await app.say('Browse the shop');
      expect(app.path, Paths.customerHome);
    });
  });

  group('after ordering', () {
    testWidgets('back leads home, and the order is one tap away', (tester) async {
      final app = await customer(tester);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.swipe();
      final id = app.orders.first.id;
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(app.path, Paths.customerHome);
      await app.go(Paths.orderPlaced(id));
      await app.say('Follow your order');
      expect(app.path, Paths.customerOrder(id));
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(app.path, Paths.customerOrders);
    });

    testWidgets('with less movement the page is there at once', (tester) async {
      final app = await customer(tester, lessMotion: true);
      app.fill(_everyday);
      await app.push(Paths.checkout);
      await app.swipe();
      expect(find.byType(OrderPlacedScreen), findsOne);
      expect(find.text('Order placed!'), findsOne);
      expect(app.container.read(celebrationProvider), isNull);
    });

    testWidgets('offers to tell when the rider is close', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      app.alerts.answer = AlertAccess.denied;
      await app.go(Paths.orderPlaced(id));
      await app.say('Tell me when it is close');
      app.alerts.answer = AlertAccess.granted;
      await app.say('Keep me posted');
      expect(find.text('Tell me when it is close'), findsNothing);
    });

    testWidgets('the steps go on while the page is open', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      await app.go(Paths.orderPlaced(id));
      expect(find.text('We pack your bag'), findsOne);
      expect(find.text('A rider brings it to you'), findsOne);
      expect(find.text('Give the rider your code at the door'), findsOne);
      expect(find.byIcon(Icons.check_rounded), findsNothing);

      app.as(_shop, 'acceptOrder', {'id': id});
      await app.settle();
      expect(find.text('We are packing your bag'), findsOne);
      app.as(_shop, 'setLinePacked', {'id': id, 'productId': 'ors-orange', 'packed': true});
      await app.settle();
      expect(find.text('1 of 3 items in it'), findsOne);
      for (final item in ['paracetamol-650', 'vitamin-c-500']) {
        app.as(_shop, 'setLinePacked', {'id': id, 'productId': item, 'packed': true});
      }
      app.as(_shop, 'packOrder', {'id': id});
      await app.settle(2000);
      expect(find.textContaining(RegExp(r'^Packed at 11:2\d am$')), findsOne);
      expect(find.byIcon(Icons.check_rounded), findsOne);
      app
        ..as(_rider, 'setOnline', {'online': true})
        ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider})
        ..as(_rider, 'pickUp', {'id': id, 'code': app.order(id).pickupCode});
      await app.settle(2000);
      expect(find.text('Santhosh has your bag'), findsOne);
      expect(find.text('View'), findsNothing);

      app.as(_rider, 'arrive', {'id': id});
      await app.settle(2000);
      expect(app.news, 'Santhosh is at your door');
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
      expect(find.text('View'), findsNothing, reason: 'the page tells it, so no toast comes');
      await app.say('Show your code');
      expect(app.path, Paths.customerOrder(id));
    });

    testWidgets('the prescription is checked before anything is packed', (tester) async {
      final app = await customer(tester);
      final paper = app.all
          .all(Col.prescriptions)
          .firstWhere((rx) => rx.userId == _ananya && rx.status == RxStatus.pending);
      final id = app.ordered(const {'azithromycin-500': 1}, prescriptionId: paper.id);
      await app.go(Paths.orderPlaced(id));
      expect(find.text('The pharmacist checks your prescription'), findsOne);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      app.as(_shop, 'reviewPrescription', {
        'id': paper.id,
        'approve': true,
        'found': {'azithromycin-500': true},
      });
      await app.settle(2000);
      expect(find.text('Prescription checked'), findsOne);
      expect(find.byIcon(Icons.check_rounded), findsOne);
    });

    testWidgets('it says so when the order cannot come', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      await app.go(Paths.orderPlaced(id));
      app.as(_shop, 'cancelOrder', {'id': id, 'reason': 'Out of stock'});
      await app.settle();
      expect(find.text('Order placed!'), findsNothing);
      expect(app.news, 'The pharmacy cancelled this order');
      expect(find.text('We pack your bag'), findsNothing);
      await app.say('See what happened');
      expect(app.path, Paths.customerOrder(id));
    });

    testWidgets('the guard who takes it in gets the code', (tester) async {
      final app = await customer(tester);
      final shared = catchShares();
      app
        ..fill(_everyday)
        ..edit((c) => c.copyWith(note: '$guardNote, please'));
      await app.push(Paths.checkout);
      await app.swipe();
      final order = app.orders.first;
      await app.say('Send the guard the code');
      expect(shared.single.text, contains('The code for the rider is ${order.deliveryCode}.'));
      expect(shared.single.text, contains('${order.bill.payable} is still to pay, cash or UPI.'));
      await app.go(Paths.orderPlaced(app.ordered(_everyday)));
      expect(find.text('Send the guard the code'), findsNothing, reason: 'nobody said guard');
    });

    testWidgets('an order that is not there', (tester) async {
      final app = await customer(tester, path: Paths.orderPlaced('gone'));
      await app.say('See your orders');
      expect(app.path, Paths.customerOrders);
    });
  });

  group('orders', () {
    testWidgets('shows what is on its way first, then what was', (tester) async {
      final app = await customer(tester);
      expect(app.news, matches(r'^Kiran is \d+ min away$'));
      expect(find.text('This month'), findsOne);
      await tester.tap(find.text('Cancelled or returned'));
      await app.settle();
      expect(find.text('Delivered'), findsOne, reason: 'only the chip is left');
      await tester.tap(find.byType(OrderTrack));
      await app.settle();
      expect(app.path, Paths.customerOrder(app.orders.firstWhere((o) => o.status.isOpen).id));
    });

    testWidgets('a night later last month is not this month any more', (tester) async {
      final app = await customer(tester, now: DateTime(2026, 6, 30, 22, 30));
      expect(find.text('This month'), findsOne);
      await app.putAway(const Duration(hours: 10));
      expect(find.text('This month'), findsNothing);
      expect(find.text('Jun 2026'), findsOne);
    });

    testWidgets('orders again, and says what could not come along', (tester) async {
      final app = await customer(tester);
      final past = app.orders.firstWhere((o) => o.status == OrderStatus.delivered);
      final first = app.all.get(Col.products, past.lines.first.productId);
      app.as(_shop, 'saveProduct', first.copyWith(active: false).toJson());
      await app.settle();
      await app.press(find.text('Order again'));
      expect(app.path, Paths.cart);
      expect(app.cart.items.keys, [for (final l in past.lines.skip(1)) l.productId]);
      expect(find.text('An item we no longer sell could not be added in full'), findsOne);
    });

    testWidgets('none yet', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) {
          for (final o in db.all(Col.orders).toList()) {
            db.remove(Col.orders, o.id);
          }
        },
      );
      expect(find.text('No orders yet'), findsOne);
      await app.say('Browse the shop');
      expect(app.path, Paths.customerHome);
    });
  });

  group('something else', () {
    const twin = 'paracetamol-650-suryanil';

    /// An order that the shop has accepted, and the question about its paracetamol.
    Future<(TestApp, String)> asked(
      WidgetTester tester, {
      Map<String, int> items = _everyday,
      bool lessMotion = false,
      Map<String, Object?> instead = const {'insteadId': twin, 'qty': 2},
      void Function(TestApp app)? before,
    }) async {
      final app = await customer(tester, lessMotion: lessMotion);
      before?.call(app);
      final id = app.ordered(items);
      app
        ..as(_shop, 'acceptOrder', {'id': id})
        ..as(_shop, 'offerInstead', {'id': id, 'productId': 'paracetamol-650', ...instead});
      return (app, id);
    }

    testWidgets('a yes puts it into the bag, and the capsule clicks shut', (tester) async {
      final (app, id) = await asked(tester);
      await app.push(Paths.customerOrder(id));
      final old = app.order(id), line = old.lineOf('paracetamol-650')!;
      final other = app.all.get(Col.products, twin);
      expect(app.news, 'Will something else do?');
      expect(find.text('Paracetamol 650 is out of stock.'), findsOne);
      expect(find.text('Paracetamol 650 by ${other.maker}'), findsOne);
      expect(find.text(packWords(2, other.pack)), findsWidgets);
      final more = offerPreview(old, line, other, 2, shop: app.all.shop);
      expect(find.text('${more.bill.total} in all'), findsOne);
      expect(find.textContaining('Without an answer by'), findsOne);

      await tester.tap(find.text('Yes, take it'));
      await app.settle(500);
      expect(app.order(id).lineOf(twin)?.qty, 2);
      expect(find.byType(OtherPack), findsOne);
      expect(find.text('Paracetamol 650 by ${other.maker}'), findsWidgets, reason: 'it turns over');
      await app.settle(2600);
      expect(app.news, 'Your order is being packed');
      expect(find.text('Yes, take it'), findsNothing);
      expect(app.order(id).bill.total, more.bill.total);
    });

    testWidgets('a no leaves it out, also for whoever wants less motion', (tester) async {
      for (final lessMotion in [false, true]) {
        final (app, id) = await asked(tester, lessMotion: lessMotion);
        await app.push(Paths.customerOrder(id));
        await app.say('No, leave it out');
        await app.settle();
        expect(app.order(id).lineOf('paracetamol-650'), isNull);
        expect(app.order(id).offer, isNull);
        expect(find.text('No, leave it out'), findsNothing);
      }
    });

    testWidgets('without an answer it goes by itself', (tester) async {
      final (app, id) = await asked(tester);
      await app.push(Paths.customerOrder(id));
      expect(find.text('Yes, take it'), findsOne);
      app.as(_shop, 'setLinePacked', {'id': id, 'productId': 'paracetamol-650', 'packed': true});
      await app.settle(2000);
      expect(app.order(id).offer, isNull);
      expect(find.text('Yes, take it'), findsNothing, reason: 'the shop has found it after all');
      expect(app.news, '1 of 3 items packed');
    });

    testWidgets('when it is all there is, a no means a call', (tester) async {
      final (app, id) = await asked(tester, items: const {'paracetamol-650': 2});
      await app.push(Paths.customerOrder(id));
      expect(find.text('No, leave it out'), findsNothing);
      expect(find.textContaining('we call you'), findsOne);
      await app.say('No, thank you');
      expect(app.order(id).offer, isNull);
      expect(app.order(id).lines, hasLength(1));
    });

    testWidgets('an allergy is said here too, and one that is gone cannot be taken', (
      tester,
    ) async {
      final (app, id) = await asked(
        tester,
        before: (app) => app.as(_ananya, 'savePatient', {
          ...app.me.patients.last.toJson(),
          'allergies': ['Paracetamol'],
        }),
      );
      await app.push(Paths.customerOrder(id));
      expect(find.text('Paracetamol allergy'), findsOne);
      expect(find.widgetWithText(SafetyBlock, 'Paracetamol allergy'), findsOne);

      app.as(_shop, 'saveProduct', {...app.all.get(Col.products, twin).toJson(), 'active': false});
      await app.settle();
      expect(find.text('Yes, take it'), findsNothing);
      expect(find.text('What we had in mind instead has gone too.'), findsOne);
      expect(find.text('No, leave it out'), findsOne);
      expect(find.text('Call the pharmacy'), findsOne);
    });

    testWidgets('a yes that comes too late says why, and the question stays', (tester) async {
      final (app, id) = await asked(tester);
      await app.push(Paths.customerOrder(id));
      for (final b in app.all.get(Col.products, twin).batches) {
        app.as(_shop, 'adjustStock', {
          'id': twin,
          'batchNo': b.batchNo,
          'qty': 0,
          'reason': 'Counted again',
        });
      }
      await app.settle();
      await tester.tap(find.text('Yes, take it'));
      await app.settle(500);
      expect(find.text('Paracetamol 650 just went out of stock.'), findsOne);
      expect(app.order(id).offer, isNotNull);
      expect(find.text('No, leave it out'), findsOne);
    });
  });

  group('one order', () {
    testWidgets('from the shop to the door', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday, pay: PayMethod.upi);
      await app.push(Paths.customerOrder(id));
      final total = app.order(id).bill.payable;
      expect(app.news, 'The pharmacy has your order');
      expect(find.byType(LiveMap), findsOne);
      expect(find.byType(CodeBlister), findsNothing);
      await app.find_(find.text('Pay $total by UPI'));
      expect(find.textContaining('shows a QR code'), findsOne);

      app.as(_shop, 'acceptOrder', {'id': id});
      await app.settle();
      expect(app.news, 'Your order is being packed');
      app.as(_shop, 'setLinePacked', {'id': id, 'productId': 'ors-orange', 'packed': true});
      await app.settle();
      expect(app.news, '1 of 3 items packed');
      for (final item in ['paracetamol-650', 'vitamin-c-500']) {
        app.as(_shop, 'setLinePacked', {'id': id, 'productId': item, 'packed': true});
      }
      await app.settle();
      expect(app.news, '3 of 3 items packed');
      app.as(_shop, 'packOrder', {'id': id});
      await app.settle();
      expect(app.news, 'Your bag is packed, waiting for a rider');
      app
        ..as(_rider, 'setOnline', {'online': true})
        ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider});
      await app.settle();
      expect(app.news, 'Santhosh is coming for your bag');
      app.as(_rider, 'pickUp', {'id': id, 'code': app.order(id).pickupCode});
      await app.settle();
      expect(app.news, matches(r'^Santhosh is \d+ min away$'));
      await app.press(find.bySemanticsLabel('Show code'));
      expect(app.order(id).deliveryCode, hasLength(4));

      final road = app.order(id).path;
      app.as(_rider, 'moveRider', {'at': road[road.length ~/ 2].toJson(), 'heading': 90});
      await app.settle();
      final half = rideShare(app.order(id), app.all.shop.at);
      expect(half, inExclusiveRange(0.1, 0.95));

      app.as(_rider, 'arrive', {'id': id});
      await app.settle();
      expect(app.news, 'Santhosh is at your door');
      expect(find.byType(ArrivalScene), findsOne);
      expect(find.byType(LiveMap), findsNothing);
      app.as(_rider, 'deliver', {'id': id, 'code': app.order(id).deliveryCode, 'paidBy': 'upi'});
      await app.settle(4500);
      expect(app.news, 'Delivered');
      expect(find.byType(CodeBlister), findsNothing);
      expect(find.text('How was it?'), findsOne);
    });

    testWidgets('whoever looks on sees the rider come to the door', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      app.sendOff(id);
      await app.push(Paths.customerOrder(id));
      final felt = catchHaptics(tester);
      double enter() => tester.widget<ArrivalScene>(find.byType(ArrivalScene)).enter;
      CodeBlister code() => tester.widget(find.byType(CodeBlister));

      app.as(_rider, 'arrive', {'id': id});
      await tester.pump();
      await tester.pump();
      expect(app.news, 'Santhosh is at your door');
      expect(find.byType(LiveMap), findsOne, reason: 'the street opens up in the pin');
      await app.settle(500);
      expect(find.byType(LiveMap), findsNothing);
      expect(enter(), inExclusiveRange(0.3, ArrivalScene.footDown));
      expect(code().startOpen, isFalse, reason: 'still on the scooter');
      expect(felt, isEmpty);
      await app.settle(700);
      expect((enter(), code().startOpen), (1, true));
      expect(felt.first, 'successNotification');
    });

    testWidgets('whoever comes later finds the rider at the door', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      app
        ..sendOff(id)
        ..as(_rider, 'arrive', {'id': id});
      await app.push(Paths.customerOrder(id));
      final scene = tester.widget<ArrivalScene>(find.byType(ArrivalScene));
      expect((scene.enter, scene.t), (1, ArrivalScene.boxOpen));
      expect(tester.widget<CodeBlister>(find.byType(CodeBlister)).startOpen, isTrue);
      expect(find.byType(LiveMap), findsNothing);
    });

    testWidgets('the stars wait until the bag is on the step', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      app
        ..sendOff(id)
        ..as(_rider, 'arrive', {'id': id});
      await app.push(Paths.customerOrder(id));
      final felt = catchHaptics(tester);
      app.as(_rider, 'deliver', {'id': id, 'code': app.order(id).deliveryCode, 'paidBy': 'cash'});
      await app.settle(700);
      expect(app.news, 'Delivered');
      expect(tester.widget<CodeBlister>(find.byType(CodeBlister)).used, isTrue);
      expect(find.text('How was it?'), findsNothing);
      expect(felt, isEmpty);
      expect(find.bySemanticsLabel('Call Santhosh Naik'), findsOne, reason: 'nothing jumps yet');
      await app.settle(1400);
      expect(felt.first, 'successNotification');
      expect(find.text('How was it?'), findsOne);
      for (final gone in [CodeBlister, OrderTrack]) {
        expect(find.byType(gone), findsNothing);
      }
      // One after another, but each of them all the way.
      expect(find.byType(StarPicker), findsOne);
      await app.settle(600);
      await tester.tap(find.byType(StarPicker));
      await app.settle(1200);
      expect(find.text('Send'), findsOne);
    });

    testWidgets('its track comes along from the card that was tapped', (tester) async {
      final app = await customer(tester);
      final flying = find.byWidgetPredicate(
        (w) => w is OrderTrack && w.heroTag == null,
        description: 'a track in the air',
      );
      for (final path in [Paths.customerOrders, Paths.customerHome]) {
        await app.go(path);
        await app.find_(find.byType(OrderTrack));
        expect(flying, findsNothing);
        await tester.tap(find.byType(OrderTrack).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(flying, findsOne, reason: path);
        await app.settle();
        expect(flying, findsNothing, reason: path);
        expect(find.byType(OrderTrack), findsOne, reason: path);
        app.router.pop();
        await app.settle();
      }
    });

    testWidgets('says that somebody else gets theirs first', (tester) async {
      late Order out;
      final app = await customer(
        tester,
        prepare: (db) {
          out = db
              .all(Col.orders)
              .firstWhere((o) => o.customer.id == _ananya && o.status == OrderStatus.pickedUp);
          db.put(Col.orders, out.copyWith(stopsBefore: 1));
        },
      );
      expect(find.textContaining('One stop before you'), findsOne);
      await app.push(Paths.customerOrder(out.id));
      expect(find.textContaining('One stop before you'), findsOne);
    });

    testWidgets('with less motion the news is the same', (tester) async {
      final app = await customer(tester, lessMotion: true);
      final id = app.ordered(_everyday), other = app.ordered(const {'ors-orange': 10});
      await app.push(Paths.customerOrder(id));
      app.sendOff(id);
      await app.settle();
      expect(app.news, matches(r'^Santhosh is \d+ min away$'));
      await app.find_(find.text('Get help with this order'));
      app.as(_rider, 'arrive', {'id': id});
      await app.settle();
      expect(app.news, 'Santhosh is at your door');
      app.as(_rider, 'deliver', {'id': id, 'code': app.order(id).deliveryCode, 'paidBy': 'cash'});
      await app.settle();
      expect(app.news, 'Delivered');
      expect(find.text('How was it?').hitTestable(), findsOne);

      await app.go(Paths.customerOrders);
      await app.push(Paths.customerOrder(other));
      app.as(_shop, 'cancelOrder', {'id': other, 'reason': 'Out of stock'});
      await app.settle();
      expect(app.news, 'The pharmacy cancelled this order');
      expect(find.byType(LiveMap), findsNothing);
    });

    testWidgets('going straight from an open one to a finished one', (tester) async {
      final app = await customer(tester);
      final open = app.orders.firstWhere((o) => o.status.isOpen);
      final past = app.orders.firstWhere((o) => o.status == OrderStatus.delivered);
      await app.go(Paths.customerOrder(open.id));
      expect(find.byType(LiveMap), findsOne);
      await app.go(Paths.customerOrder(past.id));
      expect(find.byType(LiveMap), findsNothing);
      expect(find.byType(ArrivalScene), findsNothing);
      expect(find.text('Order ${past.number}'), findsOne);
    });

    testWidgets('another prescription when the pharmacist could not use one', (tester) async {
      final app = await customer(tester);
      final waiting = app.all
          .all(Col.prescriptions)
          .firstWhere((rx) => rx.userId == _ananya && rx.status == RxStatus.pending);
      final id = app.ordered(const {'azithromycin-500': 1}, prescriptionId: waiting.id);
      await app.push(Paths.customerOrder(id));
      expect(app.news, 'The pharmacist is checking your prescription');
      app.as(_shop, 'reviewPrescription', {
        'id': waiting.id,
        'approve': false,
        'note': 'The date is cut off in the photo.',
      });
      await app.settle();
      expect(app.news, 'We need another prescription');
      expect(find.text('The date is cut off in the photo.'), findsOne);
      await app.say('Choose another one');
      expect(find.text('Karthik Rao'), findsNothing, reason: 'that is the one they turned down');
      await app.say('Lakshmi Rao');
      expect(app.order(id).prescriptionId, isNot(waiting.id));
      expect(app.news, 'The pharmacist is checking your prescription', reason: 'it is new on hers');
      expect(find.text('Choose another one'), findsNothing);
      app.as(_shop, 'reviewPrescription', {
        'id': app.order(id).prescriptionId,
        'approve': false,
        'found': {'azithromycin-500': false},
      });
      await app.settle();
      expect(app.news, 'We need another prescription');
      expect(
        find.text('Azithromycin 500 is not on that prescription. Please add another one.'),
        findsOne,
      );
    });

    testWidgets('can be cancelled until it is packed', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday, useWallet: true);
      final paid = app.order(id).bill.walletUsed;
      await app.push(Paths.customerOrder(id));
      await app.say('Cancel this order');
      await app.say('Ordered by mistake');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Cancel order'));
      await app.settle();
      expect(app.order(id).status, OrderStatus.cancelled);
      expect(app.news, 'You cancelled this order');
      expect(find.text('$paid is back in your wallet.'), findsOne);
      expect(find.byType(LiveMap), findsNothing);

      final other = app.ordered(_everyday);
      app.pack(other);
      await app.go(Paths.customerOrders);
      await app.push(Paths.customerOrder(other));
      await app.find_(find.text('Get help with this order'));
      expect(find.text('Cancel this order'), findsNothing);
    });

    testWidgets('stars for the pharmacy and the rider, and for what was in it', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday);
      app
        ..sendOff(id)
        ..as(_rider, 'arrive', {'id': id})
        ..as(_rider, 'deliver', {'id': id, 'code': app.order(id).deliveryCode, 'paidBy': 'cash'});
      await app.push(Paths.customerOrder(id));
      final ask = find.byType(StarPicker).first;
      final box = tester.getRect(ask);
      await tester.tapAt(Offset(box.left + box.width * 0.9, box.center.dy));
      await app.settle();
      final stars = find.byWidgetPredicate(
        (w) => w is StarPicker && w.label == 'Rating for Santhosh',
      );
      final rider = tester.getRect(stars);
      await tester.tapAt(Offset(rider.left + rider.width * 0.7, rider.center.dy));
      await app.settle();
      await tester.enterText(find.byType(EditableText).last, 'So quick');
      await tester.tap(find.text('Send'));
      await app.settle(2500);
      final rating = app.order(id).rating!;
      expect((rating.shopStars, rating.riderStars, rating.comment), (5, 4, 'So quick'));
      expect(find.text('How was it?'), findsNothing);

      await app.say('Review what you bought');
      final first = find.byWidgetPredicate(
        (w) => w is StarPicker && w.label == 'Rating for Paracetamol 650',
      );
      final row = tester.getRect(first);
      await tester.tapAt(Offset(row.left + row.width * 0.9, row.center.dy));
      await app.settle();
      Review mine() => app.all
          .all(Col.reviews)
          .firstWhere((r) => r.userId == _ananya && r.productId == 'paracetamol-650');
      expect(mine().stars, 5);
      await app.press(find.text('Add a few words'));
      await tester.enterText(find.byType(EditableText).last, 'Easy to swallow, no bullshit');
      await tester.tap(find.text('Save review'));
      await app.settle();
      expect(find.text('Please say it without that word.'), findsOne);
      expect((mine().stars, mine().text), (5, ''));
      final field = tester.widget<EditableText>(find.byType(EditableText).last);
      expect(field.controller.text, 'Easy to swallow, no bullshit', reason: 'all of it is back');
      await tester.enterText(find.byType(EditableText).last, 'Easy to swallow');
      await tester.tap(find.text('Save review'));
      await app.settle();
      expect((mine().stars, mine().text), (5, 'Easy to swallow'));
      expect(find.text('Save review'), findsNothing);
    });

    testWidgets('one that came back says why and where the money went', (tester) async {
      final app = await customer(tester);
      final id = app.ordered(_everyday, useWallet: true);
      final paid = app.order(id).bill.walletUsed;
      app
        ..sendOff(id)
        ..as(_rider, 'failDelivery', {'id': id, 'reason': 'Nobody was home'});
      await app.push(Paths.customerOrder(id));
      expect(find.text('We could not deliver this order'), findsOne);
      expect(find.text('Nobody was home'), findsWidgets);
      await app.say('$paid is back in your wallet.');
      expect(app.path, Paths.customerWallet);
    });

    testWidgets('what went back stands on it, with the day and the reason', (tester) async {
      final app = await customer(tester);
      final past = app.orders.firstWhere((o) => o.status == OrderStatus.delivered);
      final line = past.lines.first, back = line.price;
      app.as('usr_farah', 'refundOrder', {
        'id': past.id,
        'amount': back.minor,
        'reason': 'One pack was missing',
        'how': 'wallet',
        'items': [CartItem(productId: line.productId, qty: 1).toJson()],
        'restock': false,
      });
      await app.push(Paths.customerOrder(past.id));
      await app.find_(find.text('$back back in your wallet'));
      expect(find.text('Today, for ${line.name}. One pack was missing'), findsOne);
      await app.say('$back back in your wallet');
      expect(app.path, Paths.customerWallet);
    });

    testWidgets('one from the counter is kept with the others', (tester) async {
      final app = await customer(tester);
      final sold = Order.fromJson(
        asJson(
          app.as(_shop, 'counterSale', {
            'items': [
              for (final MapEntry(key: id, value: qty) in _everyday.entries)
                CartItem(productId: id, qty: qty).toJson(),
            ],
            'method': 'cash',
            'customerId': _ananya,
          }),
        ),
      );
      await app.settle();
      await app.press(find.text('At the counter'));
      expect(app.path, Paths.customerOrder(sold.id));
      expect(find.textContaining('Bought at the counter today'), findsOne);
      expect(find.byType(StarPicker), findsNothing, reason: 'nobody brought it');
      await app.find_(find.text('Something wrong with it?'));
      expect(find.text('What you bought'), findsOne);
      expect(find.text('Get help'), findsNothing);
      for (var i = 0; i < 4; i++) {
        expect(find.text('Delivery'), findsNothing);
        expect(find.byType(OrderTimeline), findsNothing, reason: 'it took no way');
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -400));
        await app.settle(200);
      }
      await app.say('Order again');
      expect(app.cart.items, _everyday);
    });

    testWidgets('somebody else can take it in', (tester) async {
      final app = await customer(tester);
      final shared = catchShares();
      final open = app.orders.firstWhere((o) => o.status.isOpen);
      await app.push(Paths.customerOrder(open.id));
      expect(find.bySemanticsLabel('Send the code'), findsNothing, reason: 'still sealed');
      await app.press(find.bySemanticsLabel('Show code'));
      await app.say('Send the code');
      await app.say('Someone else takes it in');
      expect(shared, hasLength(2));
      for (final sent in shared) {
        expect(sent.text, contains('Kiran from Copperpod Pharmacy brings a bag for Ananya'));
        expect(sent.text, contains(open.deliveryCode!));
        for (final line in open.lines) {
          expect(sent.text, isNot(contains(line.name)), reason: 'that is nobody else\'s business');
        }
      }
    });

    testWidgets('one that is gone', (tester) async {
      final app = await customer(tester, path: Paths.customerOrder('gone'));
      expect(find.text('This order is no longer here'), findsOne);
      await tester.tap(round('Back'));
      await app.settle();
      expect(app.path, Paths.customerOrders);
    });
  });
}
