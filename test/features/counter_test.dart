import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/ledger.dart';
import 'package:pharmacy/features/common/open_hours.dart' show openWords;
import 'package:pharmacy/features/common/rx_stamp.dart';
import 'package:pharmacy/features/common/sales.dart';
import 'package:pharmacy/features/counter/drawer_screen.dart';
import 'package:pharmacy/features/counter/widgets/needs_you.dart';
import 'package:pharmacy/features/counter/widgets/order_card.dart';
import 'package:pharmacy/features/counter/widgets/order_top.dart';
import 'package:pharmacy/features/counter/widgets/pack_stack.dart';
import 'package:pharmacy/features/counter/widgets/packing_bag.dart';
import 'package:pharmacy/features/counter/widgets/packing_list.dart';
import 'package:pharmacy/features/counter/widgets/work_tile.dart';
import 'package:pharmacy/features/staff/cautions.dart';
import 'package:pharmacy/features/staff/decisions.dart';
import 'package:pharmacy/features/staff/offer_sheet.dart';
import 'package:pharmacy/features/staff/order_facts.dart' show PrintBill;
import 'package:pharmacy/features/staff/order_sheets.dart' show NewBill;
import 'package:pharmacy/features/staff/order_steps.dart';
import 'package:pharmacy/features/staff/riders_here.dart';
import 'package:pharmacy/features/staff/sales_figures.dart';
import 'package:pharmacy/features/staff/step_button.dart';
import 'package:pharmacy/features/staff/unpack_bag.dart' show BagComesBack;
import 'package:pharmacy/features/staff/words.dart' show whole;
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';
import '../support/words.dart';

const _shop = 'usr_ravi';
const _rohan = 'usr_rohan', _pooja = 'usr_pooja', _lalitha = 'usr_lalitha';
const _meenakshi = 'usr_meenakshi', _gurpreet = 'usr_gurpreet', _ananya = 'usr_ananya';
const _rider = 'usr_santhosh';

/// The demo pharmacy behind a connection that can fail.
final class _Server extends PharmacyServer {
  _Server(super.inner);

  /// What happens to the next commands with this name. After those, all is well.
  final faults = <String, List<AppFault>>{};

  /// Every command as it was sent.
  final asked = <(String, String)>[];

  /// How long an answer takes.
  Duration pause = Duration.zero;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    asked.add((method, jsonEncode(args)));
    if (pause > Duration.zero) await Future<void>.delayed(pause);
    final next = faults[method] ?? const [];
    if (next.isNotEmpty) throw next.removeAt(0);
    return inner.call(method, args);
  }
}

/// A round button, by what it says to a screen reader.
Finder _round(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

/// A big button, by its words.
Finder _button(String label) => find.widgetWithText(CapsuleButton, label);

/// A sale over the counter that is too old to be undone.
Order _oldSale(Db db) => db
    .all(Col.orders)
    .where((o) => o.isCounter && o.status == OrderStatus.delivered)
    .reduce((a, b) => a.createdAt.isBefore(b.createdAt) ? a : b);

/// Any words that contain [part].
Finder _words(Pattern part) => find.textContaining(part, findRichText: true);

extension on TestApp {
  DateTime get now => container.read(clockProvider)();
  Order order(String id) => all.get(Col.orders, id);

  /// The latest order of a customer.
  Order from(String customer) => all
      .all(Col.orders)
      .where((o) => o.customer.id == customer)
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  Prescription rxFor(String patient) =>
      all.all(Col.prescriptions).lastWhere((rx) => rx.patientName == patient);

  /// The latest notice somebody got.
  Notice noticeTo(String userId) => all
      .all(Col.notices)
      .where((n) => n.userId == userId)
      .reduce((a, b) => b.at.isBefore(a.at) ? a : b);

  /// A scanner that types without anybody having tapped a field.
  Future<void> scan(String code) async {
    for (final letter in code.split('')) {
      await simulateKeyDownEvent(LogicalKeyboardKey(letter.codeUnitAt(0)), character: letter);
      await simulateKeyUpEvent(LogicalKeyboardKey(letter.codeUnitAt(0)));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(900);
  }

  /// The maker calls the packs back that an order has of an item.
  void recall(OrderLine line) => as(_shop, 'recallBatch', {
    'id': line.productId,
    'batchNo': line.batches.first.batchNo,
    'reason': 'The seal may be broken.',
  });

  Finder get _page => find.byType(CustomScrollView).last;

  /// Scrolls until [what] exists, brings it to the middle and taps it.
  Future<void> press(Finder what, {bool settled = true}) async {
    await reach(what);
    await tester.tap(what.first);
    settled ? await settle() : await tester.pump();
  }

  Future<void> reach(Finder what) async {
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

  /// Waits until a yes can no longer be taken back, so that the shop has heard of it.
  Future<void> letItStand() => settle(Decisions.regret.inMilliseconds + 400);

  Future<void> tab(Stage stage) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^${stage.label}(, [0-9]+)?\$')).first);
    await settle();
  }

  /// How many a tab of the orders says it holds.
  int badge(Stage stage) =>
      tester
          .widget<CapsuleTabs<Stage>>(find.byType(CapsuleTabs<Stage>))
          .options
          .firstWhere((o) => o.value == stage)
          .badge ??
      0;

  /// The orders on show, from the top.
  List<String> get cards => [
    for (final e in find.byType(OrderCard).evaluate()) (e.widget as OrderCard).order.number,
  ];

  /// Goes over from the demo to a pharmacy with a server.
  Future<_Server> connect() => connectTo(_Server.new, Role.shopkeeper);

  /// Places an order without the screens. Returns its id.
  String ordered(
    Map<String, int> items, {
    PayMethod pay = PayMethod.cash,
    String? prescriptionId,
    bool useWallet = false,
    DeliverySlot? slot,
    String? coupon,
    int points = 0,
    Money tip = Money.zero,
  }) {
    final draft = OrderDraft(
      items: [for (final e in items.entries) CartItem(productId: e.key, qty: e.value)],
      addressId: 'adr_home',
      slot: slot ?? DeliverySlot(kind: SlotKind.express, start: now, end: now),
      payMethod: pay,
      prescriptionId: prescriptionId,
      useWallet: useWallet,
      couponCode: coupon,
      points: points,
      tip: tip,
    );
    return Order.fromJson(asJson(as(_ananya, 'placeOrder', draft.toJson()))).id;
  }

  void pack(String id) {
    if (order(id).status == OrderStatus.placed) as(_shop, 'acceptOrder', {'id': id});
    for (final line in order(id).lines) {
      as(_shop, 'setLinePacked', {'id': id, 'productId': line.productId, 'packed': true});
    }
    as(_shop, 'packOrder', {'id': id});
  }

  /// Takes an order to the point where it is on the road.
  void sendOff(String id) {
    pack(id);
    this
      ..as(_rider, 'setOnline', {'online': true})
      ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider})
      ..as(_rider, 'pickUp', {'id': id, 'code': order(id).pickupCode});
  }
}

/// Catches what is shared, and gives back its name and words.
List<ShareParams> _catchShares() {
  final shared = <ShareParams>[];
  final before = Share.sender;
  Share.sender = (params) async {
    shared.add(params);
    return const ShareResult('', ShareResultStatus.success);
  };
  addTearDown(() => Share.sender = before);
  return shared;
}

/// Notes which haptics the phone played.
List<String> _catchHaptics() {
  final felt = <String>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') felt.add('${call.arguments}');
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return felt;
}

void main() {
  setUpAll(loadFonts);

  Future<TestApp> counter(
    WidgetTester tester, {
    String path = Paths.shopHome,
    void Function(Db db)? prepare,
    DateTime? now,
    bool lessMotion = false,
    Role role = Role.shopkeeper,
  }) =>
      startApp(tester, role: role, path: path, prepare: prepare, now: now, lessMotion: lessMotion);

  group('today', () {
    testWidgets('the shutter opens and closes the shop', (tester) async {
      final app = await counter(tester);
      bool isOpen() => app.all.shop.open;
      final open = find.text(openWords(app.all.shop));
      expect(isOpen(), isTrue);
      expect(open, findsOne);

      final semantics = tester.ensureSemantics();
      final shutter = find.semantics.byLabel('Copperpod Pharmacy, open for orders');
      tester.semantics.tap(shutter);
      await app.settle(2000);
      expect(isOpen(), isFalse);
      expect(find.text('Closed'), findsOne);
      expect(open, findsNothing);
      // At most one short line says what goes on behind the shutter.
      final left = app.all.all(Col.orders).where((o) => o.status.isOpen).length;
      expect(find.text('$left orders still to deliver'), findsOne);

      tester.semantics.tap(shutter);
      await app.settle(2000);
      expect(isOpen(), isTrue);
      expect(open, findsOne);
      expect(find.text('Closed'), findsNothing);
      semantics.dispose();
    });

    testWidgets('says when the shop opens while its hours have not begun', (tester) async {
      await counter(
        tester,
        prepare: (db) =>
            db.put(Col.settings, db.shop.copyWith(opensAt: 13 * 60, closesAt: 20 * 60)),
      );
      expect(find.text('Closed'), findsOne);
      expect(find.text('Opens at 1 pm'), findsOne);
    });

    testWidgets('what waits comes first, each tile one tap from its work', (tester) async {
      final app = await counter(tester);
      // Read like a page: line by line, from the left.
      double place(String title) {
        final at = tester.getTopLeft(find.text(title));
        return at.dy * 1000 + at.dx;
      }

      final titles = [
        'New orders',
        'Prescriptions',
        'Questions',
        'To pack',
        'Returns',
        'Waiting for rider',
        'Cash to collect',
      ];
      final places = titles.map(place).toList();
      expect(places, [...places]..sort());
      expect(find.text('Waiting 4 min'), findsOne);

      for (final (title, path) in [
        ('New orders', Paths.shopOrders),
        ('Prescriptions', Paths.shopPrescriptions),
        (
          'Questions',
          Paths.chat(
            app.all
                .all(Col.threads)
                .firstWhere((t) => t.isForPharmacist && t.status == TicketStatus.open)
                .id,
          ),
        ),
        ('To pack', Paths.shopOrder(app.from(_lalitha).id)),
        ('Returns', Paths.shopOrder(app.all.all(Col.orders).singleWhere((o) => o.comingBack).id)),
        ('Waiting for rider', Paths.shopOrder(app.from(_meenakshi).id)),
        ('Cash to collect', Paths.shopRiders),
      ]) {
        await app.go(Paths.shopHome);
        await app.say(title);
        expect(app.path, path, reason: title);
      }
    });

    testWidgets('a tile says how many, and the others close up when it goes', (tester) async {
      for (final lessMotion in [false, true]) {
        final app = await counter(tester, lessMotion: lessMotion);
        Finder tile(String label) =>
            find.byWidgetPredicate((w) => w is WorkTile && w.label == label, description: label);
        final cash = Money.sum(app.container.read(riderBooksProvider).map((b) => b.cash));
        expect(find.bySemanticsLabel('Prescriptions, 2'), findsOne);
        expect(find.bySemanticsLabel('To pack, 1'), findsOne);
        expect(find.bySemanticsLabel('Cash to collect, $cash'), findsOne);

        final first = tester.getRect(tile('Prescriptions')),
            second = tester.getRect(tile('Questions'));
        expect(second.top, first.top);
        expect(second.left, greaterThan(first.right));
        expect(second.size, first.size);

        final question = app.all
            .all(Col.threads)
            .singleWhere((t) => t.isForPharmacist && t.status == TicketStatus.open);
        app.as(_shop, 'sendMessage', {'id': question.id, 'text': 'I will call you.'});
        if (!lessMotion) {
          await app.settle(100);
          // On its way: it still is there, and the next one is not in its place yet.
          expect(tile('Questions'), findsOne);
          expect(tester.getRect(tile('To pack')).topLeft, isNot(second.topLeft));
        }
        await app.settle();
        expect(tile('Questions'), findsNothing);
        expect(tester.getRect(tile('To pack')), second);
        // The last one has no neighbour any more and takes the whole line.
        expect(tester.getRect(tile('Cash to collect')).left, first.left);
        expect(tester.getRect(tile('Cash to collect')).right, second.right);
      }
    });

    testWidgets('lines go when their work is done, until all is caught up', (tester) async {
      final app = await counter(tester);
      for (final o in app.all.all(Col.orders).where((o) => o.status.isOpen).toList()) {
        if (o.status.index <= OrderStatus.packed.index) {
          app.as(_shop, 'cancelOrder', {'id': o.id, 'reason': 'Test'});
        }
      }
      for (final rx in app.all.all(Col.prescriptions).toList()) {
        if (rx.status == RxStatus.pending) {
          app.as(_shop, 'reviewPrescription', {'id': rx.id, 'approve': true});
        }
      }
      for (final o in app.all.all(Col.orders).where((o) => o.comingBack).toList()) {
        app.as(_shop, 'bagIsBack', {'id': o.id, 'waste': const <String>[]});
      }
      for (final t in app.all.all(Col.threads).where((t) => t.isForPharmacist).toList()) {
        if (t.status == TicketStatus.open) {
          app.as(_shop, 'sendMessage', {'id': t.id, 'text': 'I will call you.'});
        }
      }
      await app.settle();
      expect(find.text('New orders'), findsNothing);
      expect(find.text('Prescriptions'), findsNothing);
      expect(find.text('Cash to collect'), findsOne);
      expect(find.text('All caught up'), findsNothing);

      for (final b in app.container.read(riderBooksProvider)) {
        if (b.cash.isPositive) {
          app.as(_shop, 'settleCash', {'riderId': b.rider.id, 'amount': b.cash.minor});
        }
      }
      await app.settle();
      expect(find.text('Cash to collect'), findsNothing);
      expect(find.text('All caught up'), findsOne);

      app.ordered({'ors-orange': 6});
      await app.settle();
      expect(find.text('All caught up'), findsNothing);
      expect(find.text('New order'), findsOne);
    });

    testWidgets('a rider at the counter stands above everything else', (tester) async {
      final app = await counter(tester);
      final bag = app.from(_meenakshi), open = app.from(_lalitha);
      app.as(_rider, 'setOnline', {'online': true});
      for (final o in [bag, open]) {
        app.as(_shop, 'assignRider', {'id': o.id, 'riderId': _rider});
      }
      app.as(_rider, 'atCounter');
      await app.settle();
      // At the top edge they are on every page. Pushed up there, they stand in the list.
      await tester.fling(
        find.bySemanticsLabel(RegExp('^Santhosh is here for ')),
        const Offset(0, -60),
        900,
      );
      await app.settle();
      Finder here() =>
          find.descendant(of: find.byType(NeedsYou), matching: find.text(isHere('Santhosh')));
      expect(tester.getTopLeft(here()).dy, lessThan(tester.getTopLeft(find.text('New orders')).dy));
      // One line for both bags, about the one that can go.
      expect(find.text(bag.number), findsOne);
      expect(find.text(bag.pickupCode!), findsOne);
      app.as(_rider, 'pickUp', {'id': bag.id, 'code': bag.pickupCode});
      await app.settle();
      expect(find.text('${open.number}, not packed yet'), findsOne);
      expect(find.text(open.pickupCode!), findsNothing);
      await tester.tap(here());
      await app.settle();
      expect(app.path, Paths.shopOrder(open.id));
      // Once, and not again beside the address.
      expect(_words('Here since '), findsOne);
    });

    testWidgets('counts the sales, beside last week only when that says something', (tester) async {
      final app = await counter(tester);
      final mine = placedBetween(
        app.all.all(Col.orders),
        dayOf(app.now),
        daysAfter(dayOf(app.now), 1),
      ).where((o) => o.isSale);
      final sales = Sales.of(mine);
      await app.reach(find.text('Average order'));
      final tiles = tester.widgetList<StatTile>(find.byType(StatTile));
      expect(tiles.map((t) => t.label), containsAll(['Total', 'Orders', 'Average order']));
      expect(tiles.every((t) => t.change == null), isTrue, reason: 'one order is no comparison');
      final figures = tester.widgetList<RollingMoney>(
        find.descendant(of: find.byType(StatTile), matching: find.byType(RollingMoney)),
      );
      expect(figures.map((f) => f.value), [sales.total, whole(sales.basket)]);
    });
  });

  group('orders', () {
    testWidgets('an accepted order flies to the next tab, which counts it when it lands', (
      tester,
    ) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final order = app.from(_rohan);
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (2, 2));
      await tester.tap(_button('Accept'));
      await app.settle(250);
      // Its card is still in the air.
      expect(app.cards, contains(order.number));
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (1, 2));
      await app.settle();
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (1, 3));
      expect(app.cards, isNot(contains(order.number)));
      await app.tab(Stage.packing);
      expect(app.cards, contains(order.number));
      expect(app.order(order.id).status, OrderStatus.placed, reason: 'it can still be undone');
      await app.letItStand();
      expect(app.order(order.id).status, OrderStatus.accepted);
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (1, 3));
    });

    testWidgets('the one that waits longest is on top, and nothing moves when one comes in', (
      tester,
    ) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final pooja = app.from(_pooja), rohan = app.from(_rohan);
      expect(pooja.createdAt.isBefore(rohan.createdAt), isTrue);
      expect(app.cards, [pooja.number, rohan.number]);
      final felt = _catchHaptics(), before = tester.getRect(_button('Accept'));
      final number = app.order(app.ordered({'ors-orange': 6})).number;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.getRect(_button('Accept').first), before);
      }
      expect(app.cards, [pooja.number, rohan.number, number]);
      expect(app.badge(Stage.fresh), 3);
      expect(felt, isNotEmpty);
      // Whoever looks at another tab sees the count go up.
      await app.tab(Stage.road);
      app.ordered({'ors-orange': 7});
      await app.settle();
      expect(app.badge(Stage.fresh), 4);
    });

    testWidgets('one that waits for the customer stands behind those that wait for the shop', (
      tester,
    ) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final pooja = app.from(_pooja), rohan = app.from(_rohan);
      app.as(_shop, 'reviewPrescription', {
        'id': pooja.prescriptionId,
        'approve': false,
        'note': 'The date is missing.',
      });
      await app.settle();
      expect(app.cards, [rohan.number, pooja.number]);
      await app.go(Paths.shopHome);
      expect(find.text('New order'), findsOne);
      expect(find.text('2 new orders'), findsNothing);
    });

    testWidgets('a thumb that was too fast takes it back, and nobody hears of it', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final order = app.from(_rohan), notices = app.all.all(Col.notices).length;
      await tester.tap(_button('Accept'));
      await app.settle();
      expect(find.text('${order.number} accepted'), findsOne);
      expect(app.cards, isNot(contains(order.number)));
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(app.cards, contains(order.number));
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (2, 2));
      await app.letItStand();
      expect(app.order(order.id).status, OrderStatus.placed);
      expect(app.all.all(Col.notices), hasLength(notices));
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('a yes is sent by the next one, and when the phone is put away', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final first = app.from(_rohan).id, second = app.ordered({'ors-orange': 6});
      await app.settle();
      await tester.tap(_button('Accept').first);
      await app.settle();
      expect(app.order(first).status, OrderStatus.placed);
      await tester.tap(_button('Accept').first);
      await app.settle();
      expect(app.order(first).status, OrderStatus.accepted);
      expect(app.order(second).status, OrderStatus.placed);
      expect(find.text('${app.order(second).number} accepted'), findsOne);

      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await app.settle(200);
      expect(app.order(second).status, OrderStatus.accepted);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await app.settle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('says why when the shop does not take a yes, and the card is back', (tester) async {
      final app = await counter(tester);
      final order = app.from(_rohan), server = await app.connect();
      server.faults['acceptOrder'] = [const AppFault.offline()];
      await app.go(Paths.shopOrders);
      await tester.tap(_button('Accept').first);
      await app.settle();
      expect(app.cards, isNot(contains(order.number)));
      await app.letItStand();
      expect(_words(const AppFault.offline().message), findsOne);
      expect(app.cards, contains(order.number));
    });

    testWidgets('every card does its next step', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final pooja = app.from(_pooja);
      await tester.tap(_button('Review prescription'));
      await app.settle();
      expect(app.path, Paths.shopPrescription(pooja.prescriptionId!));
      await tester.tap(_button('Approve order'));
      await app.settle(1000);
      // Back at the list, where the order can be seen going on to packing.
      expect(app.path, Paths.shopOrders);
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (2, 2));
      await app.settle(1600);
      expect((app.badge(Stage.fresh), app.badge(Stage.packing)), (1, 3));
      expect(_button('Review prescription'), findsNothing);
      await app.letItStand();
      expect(app.order(pooja.id).status, OrderStatus.accepted);
      expect(app.rxFor('Pooja Patil').status, RxStatus.approved);

      await app.tab(Stage.packing);
      await tester.tap(
        find.descendant(
          of: find.ancestor(of: find.text('Lalitha Subramaniam'), matching: find.byType(OrderCard)),
          matching: _button('Pack'),
        ),
      );
      await app.settle();
      expect(app.path, Paths.shopOrder(app.from(_lalitha).id));
      await tester.tap(_round('Back'));
      await app.settle();

      await app.press(_button('Assign rider'));
      await app.say('Santhosh Naik');
      expect(app.from(_meenakshi).rider?.id, _rider);
      expect(find.text('Santhosh is coming'), findsOne);
      expect(_button('Assign rider'), findsNothing);
    });

    testWidgets('a packed one shows the code, and that the rider is here', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final id = app.from(_meenakshi).id, code = app.order(id).pickupCode!;
      app
        ..as(_rider, 'setOnline', {'online': true})
        ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider});
      await app.tab(Stage.packing);
      expect(find.text('Santhosh is coming'), findsOne);
      expect(find.text(code), findsOne);
      app.as(_rider, 'atCounter');
      await app.settle();
      expect(find.text(isHere('Santhosh')), findsWidgets);
      await tester.pump(const Duration(minutes: 3));
      await app.settle();
      expect(find.text('${isHere('Santhosh')}, 3 min'), findsOne);
      expect(find.text(code), findsOne);
    });

    testWidgets('shows its packs as pictures, and a tick on each that is in the bag', (
      tester,
    ) async {
      final app = await counter(tester, path: Paths.shopOrders);
      PackStack packs(String customer) => tester.widget(
        find.descendant(
          of: find.byWidgetPredicate((w) => w is OrderCard && w.order.customer.id == customer),
          matching: find.byType(PackStack),
        ),
      );
      expect(packs(_rohan).ticks, isFalse, reason: 'nobody has said yes');
      await app.tab(Stage.packing);
      final lalitha = app.from(_lalitha);
      expect(packs(_lalitha).ticks, isTrue);
      expect(lalitha.packedCount, isPositive);
      expect(
        find.descendant(of: find.byType(PackStack), matching: find.byIcon(Icons.check_rounded)),
        findsNWidgets(lalitha.packedCount),
      );
      expect(packs(_meenakshi).ticks, isFalse, reason: 'that bag is shut');
    });

    testWidgets('looks the same with the largest letters on a small phone', (tester) async {
      for (final text in [0.92, 1.3]) {
        final app = await startApp(
          tester,
          role: Role.shopkeeper,
          path: Paths.shopOrders,
          size: const Size(360, 780),
          text: text,
        );
        // Every tab is to be seen, without pushing the bar to the side.
        final bar = tester.getRect(find.byType(CapsuleTabs<Stage>));
        for (final stage in Stage.values) {
          final word = tester.getRect(find.text(stage.label).last);
          expect(word.right, lessThan(bar.right), reason: '${stage.label} at $text');
          expect(word.left, greaterThan(bar.left), reason: '${stage.label} at $text');
        }
        await app.tab(Stage.packing);
        for (final card in find.byType(OrderCard).evaluate()) {
          final order = (card.widget as OrderCard).order;
          Rect of(Finder what) =>
              tester.getRect(find.descendant(of: find.byWidget(card.widget), matching: what));
          final name = of(find.text(order.customer.name)), amount = of(_words('₹'));
          expect(amount.left, greaterThan(name.right), reason: 'beside it at $text');
          expect(amount.center.dy, moreOrLessEquals(name.center.dy, epsilon: 4));
          expect(of(find.byType(PackStack)).top, greaterThan(name.bottom));
          expect(tester.widget<PackStack>(find.byType(PackStack).first).lines, isNotEmpty);
        }
        expect(cutWords(tester, find.byType(OrderCard)), isEmpty, reason: 'letters at $text');
      }
    });

    testWidgets('says in a few words what is special about it', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      Finder tag(String words) => find.descendant(
        of: find.byType(OrderCard),
        matching: find.byWidgetPredicate((w) => w is Tag && w.label == words, description: words),
      );
      expect(find.descendant(of: find.byType(OrderCard), matching: find.byType(Tag)), findsNothing);
      final slot = slotsFrom(app.all.shop, app.now).lastWhere((s) => s.kind != SlotKind.express);
      final later = app.ordered({'ors-orange': 6}, slot: slot);
      await app.settle();
      expect(tag(slotLabel(slot, app.now)), findsOne);

      app.as(_shop, 'reviewPrescription', {
        'id': app.from(_pooja).prescriptionId,
        'approve': false,
        'note': 'The date is missing.',
      });
      await app.settle();
      await app.reach(tag('Waiting for new prescription'));

      app
        ..as(_shop, 'acceptOrder', {'id': later})
        ..recall(app.order(later).lines.first);
      await app.tab(Stage.packing);
      final card = find.byWidgetPredicate((w) => w is OrderCard && w.order.id == later);
      await app.reach(card);
      expect(find.descendant(of: card, matching: tag('Recalled item')), findsOne);
      expect(find.descendant(of: card, matching: _button('Swap batch')), findsOne);
    });

    testWidgets('can be found by number, name and phone', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      final field = find.byType(EditableText);
      final open = app.from(_gurpreet);
      for (final typed in [open.number, 'gurpreet', open.customer.phone.substring(3)]) {
        await tester.enterText(field, typed);
        await app.settle();
        expect(app.cards, contains(open.number), reason: typed);
        expect(find.byType(CapsuleTabs<Stage>), findsNothing);
      }
      await tester.enterText(field, 'nobody at all');
      await app.settle();
      expect(find.byType(OrderCard), findsNothing);
      expect(find.byType(EmptyState), findsOne);
      await tester.enterText(field, '');
      await app.settle();
      expect(app.cards, hasLength(2));
    });

    testWidgets('what is done can be narrowed to the counter', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      await app.tab(Stage.done);
      Iterable<Order> shown() =>
          find.byType(OrderCard).evaluate().map((e) => (e.widget as OrderCard).order);
      expect(find.text('Today'), findsWidgets);
      expect(shown().every((o) => !o.status.isOpen), isTrue);
      // The bar at the foot has a page of the same name.
      await tester.tap(find.text('Counter').first);
      await app.settle();
      expect(shown(), isNotEmpty);
      expect(shown().every((o) => o.isCounter), isTrue);
      await app.say('App');
      expect(shown().every((o) => !o.isCounter), isTrue);
    });

    testWidgets('an empty tab says what to do instead', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      for (final id in [_rohan, _pooja]) {
        app.as(_shop, 'cancelOrder', {'id': app.from(id).id, 'reason': 'Test'});
      }
      await app.settle();
      expect(find.text('No new orders'), findsOne);
      await app.say('Go to packing');
      expect(app.cards, [app.from(_lalitha).number, app.from(_meenakshi).number]);
    });
  });

  group('an order', () {
    Future<TestApp> open(
      WidgetTester tester,
      String customer, {
      void Function(Db db)? prepare,
      bool lessMotion = false,
      Role role = Role.shopkeeper,
    }) async {
      final app = await counter(tester, prepare: prepare, lessMotion: lessMotion, role: role);
      await app.push(Paths.shopOrder(app.from(customer).id));
      return app;
    }

    Finder row(String medicine) => find.descendant(
      of: find.byType(PackingList),
      matching: find.text(medicine, findRichText: true),
    );

    /// [words] in the row of [line], whichever of their spaces may not break.
    Finder says(OrderLine line, String words) => find.descendant(
      of: find.ancestor(of: row(line.name), matching: find.byType(Shaker)).first,
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.data?.replaceAll('\u00a0', ' ') == words,
      ),
    );
    Set<String> inBag(WidgetTester tester) =>
        tester.widget<PackingBag>(find.byType(PackingBag)).packed;

    testWidgets('tears no word on a small phone, however long a pack is called', (tester) async {
      const packs = [
        'Strip of 10 dispersible tablets',
        '1 machine with adult and child masks',
        'Bottle of 15 ml with dropper',
      ];
      for (final text in [1.0, 1.15, 1.3]) {
        final app = await startApp(
          tester,
          role: Role.shopkeeper,
          size: const Size(360, 780),
          text: text,
          lessMotion: true,
          prepare: (db) {
            final ids = [for (final p in db.all(Col.products).take(packs.length)) p.id];
            for (final o in db.all(Col.orders).where((o) => o.status.isOpen).toList()) {
              final line = o.lines.first.toJson();
              final lines = [
                for (final (i, pack) in packs.indexed)
                  OrderLine.fromJson({...line, 'productId': ids[i], 'pack': pack}),
              ];
              db.put(Col.orders, o.copyWith(lines: lines));
            }
          },
        );
        // Once with rings to tick, and once with prices.
        for (final customer in [_rohan, _lalitha]) {
          await app.push(Paths.shopOrder(app.from(customer).id));
          await app.reach(find.byType(PackingList));
          final called = find.textContaining(RegExp('tablets|masks|dropper'));
          expect(called, findsNWidgets(packs.length));
          expect(tornWords(tester, called), isEmpty, reason: 'letters $text times as large');
          app.router.pop();
          await app.settle();
        }
      }
    });

    testWidgets('is accepted, packed and given to a rider', (tester) async {
      final app = await open(tester, _rohan);
      final id = app.from(_rohan).id;
      // Who, how much and how it is paid is all that somebody needs for a yes.
      final top = find.byType(WaitingPanel);
      for (final words in ['New order', '${app.order(id).bill.total}', 'Cash on delivery']) {
        expect(
          find.descendant(of: top, matching: find.text(words)),
          findsOne,
          reason: words,
        );
      }
      expect(tester.widget<AppPage>(find.byType(AppPage)).title, app.order(id).customer.name);
      // The rider needs change from the till before they leave.
      await app.reach(find.text('Rider needs ${app.order(id).changeToBring} change'));

      await tester.tap(_button('Accept order'));
      await app.settle(2200);
      expect(find.byType(WaitingPanel), findsNothing);
      expect(_button('2 items left'), findsOne);

      final lines = app.order(id).lines;
      await app.press(row(lines.first.name));
      // Whoever starts packing has said yes for good.
      expect(app.order(id).status, OrderStatus.accepted);
      expect(find.text('Undo'), findsNothing);
      expect(inBag(tester), {lines.first.productId});
      expect(app.order(id).lines.first.packed, isTrue);
      expect(_button('1 item left'), findsOne);
      expect(find.byType(CodeBlister), findsNothing);

      await app.press(row(lines.last.name));
      await app.settle(2600);
      expect(app.order(id).allPacked, isTrue);
      // The bag is shut and the code is out, before the last step is confirmed.
      expect(tester.widget<CodeBlister>(find.byType(CodeBlister)).code, app.order(id).pickupCode);

      await tester.tap(_button('Mark as packed'));
      await app.settle(2400);
      // Nobody rides off for a bag that is opened again.
      expect(app.order(id).status, OrderStatus.accepted);
      await tester.tap(find.text('Undo'));
      await app.settle();
      await app.letItStand();
      expect(app.order(id).status, OrderStatus.accepted);

      await tester.tap(_button('Mark as packed'));
      await app.settle(2400);
      await tester.tap(_button('Assign rider'));
      await app.settle();
      await app.say('Santhosh Naik');
      await app.settle(2000);
      expect(app.order(id).status, OrderStatus.packed);
      expect(app.order(id).rider?.id, _rider);
      expect(_button('Waiting for Santhosh'), findsOne);
      expect(find.text('Pickup code'), findsOne);

      app.as(_rider, 'pickUp', {'id': id, 'code': app.order(id).pickupCode});
      await app.settle(2000);
      expect(find.byType(CodeBlister), findsNothing);
      expect(find.byType(LiveMap), findsOne);
      app
        ..as(_rider, 'arrive', {'id': id})
        ..as(_rider, 'deliver', {'id': id, 'code': app.order(id).deliveryCode, 'paidBy': 'cash'});
      await app.settle(2000);
      expect(find.text('Delivered'), findsWidgets);
      await app.reach(find.text('Paid by cash'));
    });

    testWidgets('the bag rides off in front of whoever packed it', (tester) async {
      for (final lessMotion in [false, true]) {
        final app = await open(tester, _meenakshi, lessMotion: lessMotion);
        final order = app.from(_meenakshi), felt = _catchHaptics();
        app
          ..as(_rider, 'setOnline', {'online': true})
          ..as(_shop, 'assignRider', {'id': order.id, 'riderId': _rider});
        await app.settle();
        app.as(_rider, 'pickUp', {'id': order.id, 'code': order.pickupCode});
        await app.settle(500);
        expect(find.byType(PackingBag), lessMotion ? findsNothing : findsOne);
        expect(find.text('Santhosh picked up the order'), lessMotion ? findsNothing : findsOne);
        felt.clear();
        await app.settle(400);
        expect(felt, lessMotion ? isEmpty : isNotEmpty, reason: 'the lid snaps shut');
        // The page goes on by itself.
        await app.settle(900);
        expect(find.byType(PackingBag), findsNothing);
        expect(find.byType(CodeBlister), findsNothing);
        expect(find.byType(LiveMap), findsOne);
        expect(find.byType(StepButton), findsNothing);
      }
    });

    testWidgets('a scan ticks its row, and tells a wrong pack apart', (tester) async {
      final app = await open(tester, _lalitha);
      String codeOf(String name, [String? maker]) => app.all
          .all(Col.products)
          .firstWhere((p) => p.name == name && (maker == null || p.maker == maker))
          .barcode!;
      final strips = app.from(_lalitha).lines[2], tablets = app.from(_lalitha).lines[0];
      expect([strips.packed, tablets.packed], [false, true]);

      await app.scan(codeOf(strips.name));
      expect(app.from(_lalitha).lines[2].packed, isTrue);
      expect(_button('1 item left'), findsOne);

      await app.scan(codeOf(strips.name));
      expect(find.text('${strips.name} is already in the bag'), findsOne);
      expect(app.from(_lalitha).lines[2].packed, isTrue);

      // The same medicine under the same name, from somebody else.
      final maker = app.all.get(Col.products, tablets.productId).maker;
      final twin = app.all
          .all(Col.products)
          .firstWhere((p) => p.name == tablets.name && p.id != tablets.productId);
      expect(twin.maker, isNot(maker));
      await app.scan(twin.barcode!);
      expect(find.text('This is ${twin.name} by ${twin.maker}'), findsOne);

      await app.scan(codeOf('ORS orange'));
      expect(find.text('ORS orange is not in this order'), findsOne);
      await app.scan('0000000000000');
      expect(find.text('Unknown barcode 0000000000000'), findsOne);
      expect(app.from(_lalitha).packedCount, 3);
    });

    testWidgets('says what tells a pack from others, and what comes from the fridge', (
      tester,
    ) async {
      final app = await counter(
        tester,
        prepare: (db) {
          final order = db.all(Col.orders).lastWhere((o) => o.customer.id == _lalitha);
          db.put(
            Col.orders,
            order.copyWith(
              lines: [
                order.lines[0].copyWith(maker: 'Kolvanta Pharma', cold: true),
                // From before orders had this.
                order.lines[1].copyWith(maker: ''),
                ...order.lines.skip(2),
              ],
            ),
          );
        },
      );
      await app.push(Paths.shopOrder(app.from(_lalitha).id));
      final [cold, old, only, ...] = app.from(_lalitha).lines;
      // Others make the same tablets under this name, so the name on the pack counts.
      expect(says(cold, 'Kolvanta Pharma'), findsOne);
      expect(says(old, app.all.get(Col.products, old.productId).maker), findsOne);
      // With one of its kind the maker says nothing, but the size does.
      expect(says(only, only.pack), findsOne);
      expect(_words(app.all.get(Col.products, only.productId).maker), findsNothing);
      expect(find.text('Keep cold'), findsOne);
      expect(find.bySemanticsLabel(RegExp('${cold.name}.*Keep cold')), findsOne);
    });

    testWidgets('each row says how many, and from which batch once it is packed', (tester) async {
      final app = await counter(tester);
      final id = app.ordered({'paracetamol-650': 3, 'ors-orange': 1});
      await app.push(Paths.shopOrder(id));
      final [many, one] = app.order(id).lines;
      for (final (line, words) in [(many, '3x'), (one, '1x')]) {
        expect(says(line, words), findsOne);
        // Before the yes it is about the money, and about nothing else.
        expect(says(line, '${line.total}'), findsOne);
        expect(says(line, line.batches.first.batchNo), findsNothing);
      }
      await tester.tap(_button('Accept order'));
      await app.settle(2200);
      for (final line in app.order(id).lines) {
        expect(says(line, line.batches.first.batchNo), findsOne);
        expect(says(line, '${line.total}'), findsNothing);
        final spoken = '^${line.qty} x ${line.name}, .*Batch ${line.batches.first.batchNo}';
        expect(find.bySemanticsLabel(RegExp('$spoken.*Not in the bag yet\$')), findsOne);
      }
    });

    testWidgets('recalled packs come out of the bag and are swapped', (tester) async {
      final app = await open(tester, _lalitha);
      final before = app.from(_lalitha).lines.first, old = before.batches.first.batchNo;
      expect(before.packed, isTrue);
      app.recall(before);
      await app.settle(1200);
      expect(find.text('Recalled batch'), findsOne);
      expect(_words('${before.name}, batch $old. The seal may be broken.'), findsOne);
      expect(
        find.bySemanticsLabel(RegExp('^2 x ${before.name}.*Batch $old is recalled')),
        findsOne,
      );
      expect(_button('3 items left'), findsOne, reason: 'it is out of the bag again');

      // A tap cannot put it back in.
      await app.press(find.byType(PackingList).first, settled: false);
      await app.press(find.text(before.name, findRichText: true));
      expect(_words('Batch $old of ${before.name} is recalled.'), findsOne);
      await app.settle(4000);

      await app.press(_button('Swap'));
      final after = app.from(_lalitha).lines.first;
      expect(after.hasRecalled, isFalse);
      expect(after.packed, isFalse, reason: 'the new packs are ticked off like all others');
      expect(find.text('Take batch ${after.batches.first.batchNo}'), findsOne);
      expect(find.text('Recalled batch'), findsNothing);
      await app.settle(6500);
      expect(_words(after.batches.first.batchNo), findsOne);
    });

    testWidgets('a closed bag is opened for recalled packs, and shut again', (tester) async {
      final app = await open(tester, _meenakshi);
      final order = app.from(_meenakshi), line = order.lines.first;
      expect(find.byType(CodeBlister), findsOne);
      app.recall(line);
      await app.settle(1500);
      expect(find.byType(CodeBlister), findsNothing, reason: 'nobody may collect it');
      expect(_button('Assign rider'), findsNothing);
      await app.press(_button('Swap batch'));
      expect(app.order(order.id).status, OrderStatus.packed);
      expect(app.order(order.id).hasRecalled, isFalse);
      await app.settle(2000);
      expect(find.byType(CodeBlister), findsOne);
      expect(_button('Assign rider'), findsOne);

      // Or it goes without them.
      app.recall(app.order(order.id).lines.first);
      await app.settle(1500);
      await app.press(_button('Remove'));
      await app.press(_button('Remove item'));
      expect(app.order(order.id).lines.length, order.lines.length - 1);
      await app.settle(2000);
      expect(find.byType(CodeBlister), findsOne);
    });

    testWidgets('a closed bag is opened again, with everything still in it', (tester) async {
      final app = await open(tester, _meenakshi);
      final id = app.from(_meenakshi).id;
      bool isHeldOpen() => tester.widget<PackingBag>(find.byType(PackingBag)).isHeldOpen;
      await app.say('Reopen bag');
      await app.settle(1600);
      expect(app.order(id).status, OrderStatus.accepted);
      expect(app.order(id).allPacked, isTrue);
      expect(isHeldOpen(), isTrue);
      expect(find.byType(CodeBlister), findsNothing, reason: 'nobody may collect it');
      expect(find.text('Reopen bag'), findsNothing);

      // It is closed as it is, or by itself after something was changed.
      await tester.tap(_button('Mark as packed'));
      await app.settle(2600);
      expect(isHeldOpen(), isFalse);
      expect(find.byType(CodeBlister), findsOne);
      await app.letItStand();
      expect(app.order(id).status, OrderStatus.packed);

      await app.say('Reopen bag');
      final first = app.order(id).lines.first;
      await app.press(row(first.name));
      expect(app.order(id).allPacked, isFalse);
      await app.press(row(first.name));
      await app.settle(2600);
      expect(find.byType(CodeBlister), findsOne);
    });

    testWidgets('one that a rider waits for is closed at once, and Undo opens it', (tester) async {
      final app = await open(tester, _lalitha);
      final id = app.from(_lalitha).id;
      app
        ..as(_rider, 'setOnline', {'online': true})
        ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider})
        ..as(_rider, 'atCounter');
      for (final l in app.order(id).lines.where((l) => !l.packed)) {
        await app.press(row(l.name));
      }
      await app.settle(2600);
      expect(find.text('Code for Santhosh'), findsOne);
      await tester.tap(_button('Mark as packed'));
      await app.settle(500);
      // The rider can type the code without waiting for "Undo" to go away.
      expect(app.order(id).status, OrderStatus.packed);
      await app.settle(900);
      await tester.tap(find.text('Undo'));
      await app.settle(1600);
      expect(app.order(id).status, OrderStatus.accepted);
      expect(app.order(id).allPacked, isTrue);
      expect(find.byType(CodeBlister), findsNothing);
      await tester.tap(_button('Mark as packed'));
      await app.settle(500);
      app.as(_rider, 'pickUp', {'id': id, 'code': app.order(id).pickupCode});
      await app.settle(2400);
      expect(app.order(id).status, OrderStatus.pickedUp);
      expect(find.byType(CodeBlister), findsNothing);
    });

    testWidgets('a tick can be taken back, also the last one', (tester) async {
      final app = await open(tester, _lalitha);
      final id = app.from(_lalitha).id;
      final lines = app.order(id).lines;
      for (final l in lines.where((l) => !l.packed)) {
        await app.press(row(l.name));
      }
      await app.settle(1600);
      expect(find.byType(CodeBlister), findsOne);
      await app.press(row(lines.first.name));
      await app.settle(1600);
      expect(app.order(id).allPacked, isFalse);
      expect(_button('1 item left'), findsOne);
      expect(find.byType(CodeBlister), findsNothing);
      expect(inBag(tester), isNot(contains(lines.first.productId)));
    });

    testWidgets('the button leads to the next item, until all are in', (tester) async {
      final app = await open(tester, _lalitha);
      final next = app.from(_lalitha).lines.firstWhere((l) => !l.packed);
      // Somebody has read on to the end of the page.
      await tester.fling(find.byType(CustomScrollView).last, const Offset(0, -500), 3000);
      await app.settle(2000);
      expect(tester.getCenter(row(next.name)).dy, isNegative);
      await tester.tap(_button('2 items left'));
      await app.settle();
      expect(tester.getCenter(row(next.name)).dy, inInclusiveRange(200, 700));
      expect(app.from(_lalitha).packedCount, 2);
    });

    testWidgets('a pack sets off from its own row', (tester) async {
      final app = await open(tester, _lalitha);
      final bag = tester.widget<PackingBag>(find.byType(PackingBag));
      for (final line in app.from(_lalitha).lines) {
        final picture = find.descendant(
          of: find.ancestor(of: row(line.name), matching: find.byType(Pressable)).first,
          matching: find.byType(MedicineArt),
        );
        expect(bag.spotOf(line.productId)!.center, tester.getCenter(picture), reason: line.name);
      }
    });

    testWidgets('a tick the shop refuses hops back out', (tester) async {
      final app = await open(tester, _lalitha);
      final order = app.from(_lalitha);
      final line = order.lines.firstWhere((l) => !l.packed);
      final server = await app.connect();
      server
        ..pause = const Duration(milliseconds: 300)
        ..faults['setLinePacked'] = [const AppFault('slow', 'The shop did not answer.')];
      await app.go(Paths.shopHome);
      await app.push(Paths.shopOrder(order.id));
      await app.press(row(line.name), settled: false);
      expect(inBag(tester), contains(line.productId));
      await app.settle();
      expect(inBag(tester), isNot(contains(line.productId)));
      expect(find.text('The shop did not answer.'), findsOne);
      expect(app.order(order.id).packedCount, 2);
    });

    testWidgets('ticks stay with their own order', (tester) async {
      final app = await counter(tester);
      app.as(_shop, 'acceptOrder', {'id': app.from(_rohan).id});
      await app.go(Paths.shopOrder(app.from(_rohan).id));
      await app.press(row('Crepe bandage'));
      expect(inBag(tester), {'bandage-roll'});
      await app.go(Paths.shopOrder(app.from(_lalitha).id));
      expect(inBag(tester), hasLength(2));
      expect(inBag(tester), isNot(contains('bandage-roll')));
    });

    testWidgets('an item that is not there comes off, and the new bill is told first', (
      tester,
    ) async {
      final app = await open(tester, _lalitha);
      final order = app.from(_lalitha);
      await app.say('Item not available');
      expect(tester.widget<CapsuleButton>(_button('Remove item')).onPressed, isNull);
      final line = order.lines[2];
      await tester.tap(find.text(line.name).last);
      await app.settle();
      final after = billWithout(order, line.productId, shop: app.backend.db.shop);
      final sum = find.descendant(of: find.byType(NewBill), matching: find.byType(RollingMoney));
      expect(tester.widget<RollingMoney>(sum).value, after.bill.total);
      expect(find.text('was ${order.bill.total}'), findsOne);
      // What is paid at the door is the new total, so nothing else has to be said.
      expect(find.descendant(of: find.byType(NewBill), matching: find.byType(Tag)), findsNothing);
      await tester.tap(_button('Remove item'));
      await app.settle();
      expect(app.order(order.id).lines, hasLength(order.lines.length - 1));
      expect(app.order(order.id).bill.total, after.bill.total);
      expect(find.text('${line.name} removed'), findsOne);
      expect(app.noticeTo(_lalitha).title, contains(line.name));
    });

    testWidgets('an item that comes off says what goes back, and what is left to pay', (
      tester,
    ) async {
      final app = await counter(tester);
      final wallet = Money(balanceOf(app.all, _ananya, LedgerKind.wallet));
      // More than there is in the wallet, and less than that.
      for (final large in [true, false]) {
        final many = app.all
            .all(Col.products)
            .firstWhere((p) => !p.needsRx && p.stockOn(app.now) > 1 && p.price > wallet == large);
        final id = app.ordered({many.id: 1, 'ors-orange': 1}, useWallet: true);
        final order = app.order(id), line = order.lines.last;
        expect(order.bill.walletUsed.isPositive, isTrue);
        await app.push(Paths.shopOrder(id));
        await app.say('Item not available');
        await tester.tap(find.text(line.name).last);
        await app.settle();
        final after = billWithout(order, line.productId, shop: app.backend.db.shop);
        final tags = find.descendant(of: find.byType(NewBill), matching: find.byType(Tag));
        expect(tester.widget<Tag>(tags).label, switch (large) {
          true => '${after.bill.payable} to pay on delivery',
          false => '${after.back} back to wallet',
        });
        Navigator.of(tester.element(tags)).pop();
        await app.settle();
        app.as(_ananya, 'cancelOrder', {'id': id, 'reason': 'Changed my mind'});
      }
    });

    testWidgets('what only goes over the counter comes off before anything else', (tester) async {
      final app = await counter(tester);

      /// The list a medicine is on can change while somebody waits for it.
      void onlyHere(String id, {required bool on}) => app.as(_shop, 'saveProduct', {
        ...app.backend.db.find(Col.products, id)!.toJson(),
        'schedule': on ? 'h1' : 'none',
      });
      final id = app.ordered({'ors-orange': 2, 'cough-syrup-100': 1});
      onlyHere('cough-syrup-100', on: true);
      await app.go(Paths.shopOrders);
      final card = find.byWidgetPredicate((w) => w is OrderCard && w.order.id == id);
      await app.reach(card);
      expect(find.descendant(of: card, matching: find.text('Counter sale only')), findsOne);
      await app.push(Paths.shopOrder(id));
      expect(find.text('Counter sale only'), findsOne);
      expect(find.text('Accept order'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('^1 x Herbal cough syrup.*Counter sale only\$')),
        findsOne,
      );
      await app.press(_button('Remove'));
      await tester.tap(_button('Remove item').last);
      await app.settle();
      expect(app.order(id).lines.single.productId, 'ors-orange');
      expect(find.text('Counter sale only'), findsNothing);
      await tester.tap(_button('Accept order'));
      await app.settle();
      await app.letItStand();
      expect(app.order(id).status, OrderStatus.accepted);

      // The bag of this one is half full already, and the syrup was the first in it.
      onlyHere('cough-syrup-100', on: false);
      final second = app.ordered({'cough-syrup-100': 1, 'ors-orange': 1});
      app
        ..as(_shop, 'acceptOrder', {'id': second})
        ..as(_shop, 'setLinePacked', {
          'id': second,
          'productId': 'cough-syrup-100',
          'packed': true,
        });
      onlyHere('cough-syrup-100', on: true);
      await app.push(Paths.shopOrder(second));
      expect(inBag(tester), isEmpty);
      await app.press(row('Herbal cough syrup'));
      expect(inBag(tester), isEmpty);
      // The others first, with the hands. Then the big button leads to what is left.
      await tester.tap(_button('2 items left'));
      await app.settle();
      await app.press(row('ORS orange'));
      await tester.tap(_button('Remove item'));
      await app.settle();
      await tester.tap(_button('Remove item').last);
      await app.settle(1600);
      await tester.tap(_button('Mark as packed'));
      await app.settle();
      await app.letItStand();
      expect(app.order(second).status, OrderStatus.packed);
    });

    testWidgets('the bill for the bag names what the register gets at the door', (tester) async {
      final app = await open(tester, _lalitha);
      final order = app.from(_lalitha), rx = app.all.get(Col.prescriptions, order.prescriptionId!);
      expect((order.patientName, order.checkedBy), ('', ''));
      final bill = PrintBill.paper(order, rx);
      expect((bill.patientName, bill.checkedBy), (rx.patientName, rx.reviewedBy));
      expect((bill.doctorName, bill.doctorAddress), (rx.doctorName, rx.doctorAddress));
      expect([bill.patientName, bill.doctorName, bill.doctorAddress], everyElement(isNotEmpty));
      // What was written down once stays as it was.
      expect(PrintBill.paper(order.copyWith(checkedBy: 'Meera Shah'), rx).checkedBy, 'Meera Shah');
      expect(PrintBill.paper(app.from(_rohan), null), same(app.from(_rohan)));
    });

    testWidgets('a recall on the road ends with the bag back, or with the customer', (
      tester,
    ) async {
      Future<(TestApp, Order)> road(String customer) async {
        final app = await counter(tester);
        final order = app.from(customer), line = order.lines.first;
        app
          ..as(_rider, 'setOnline', {'online': true})
          ..as(_shop, 'assignRider', {'id': order.id, 'riderId': _rider})
          ..as(_rider, 'pickUp', {'id': order.id, 'code': order.pickupCode});
        await app.push(Paths.shopOrder(order.id));
        expect(find.text('Recalled batch'), findsNothing);
        app.as(_shop, 'recallBatch', {
          'id': line.productId,
          'batchNo': line.batches.first.batchNo,
          'reason': 'The seal may be broken.',
        });
        await app.settle();
        expect(find.text('Recalled batch'), findsOne);
        expect(find.text('${line.name}. Santhosh was asked to bring the bag back.'), findsOne);
        return (app, order);
      }

      var (app, order) = await road(_meenakshi);
      await app.press(_button('Delivered'));
      // They are the last who can stop somebody from taking it.
      final next = 'Call Meenakshi and ask for the recalled ${order.lines.first.name} back.';
      expect(find.text(next), findsOne);
      if (order.payStatus == PayStatus.due) {
        await app.say('UPI');
      } else {
        await tester.tap(_button('Mark as delivered'));
      }
      await app.settle(2000);
      expect(app.order(order.id).status, OrderStatus.delivered);
      expect(find.text('Recalled batch'), findsNothing);

      (app, order) = await road(_meenakshi);
      await app.press(_button('Returning'));
      await app.say('A pack in it was recalled');
      await tester.tap(_button('Close delivery'));
      await app.settle(2000);
      expect(app.order(order.id).status, OrderStatus.returned);
      expect(app.order(order.id).comingBack, isTrue);
    });

    for (final way in ['a finger', 'a screen reader']) {
      testWidgets('holding an item with $way says that it is missing', (tester) async {
        final app = await open(tester, _lalitha);
        await app.reach(row('Amlodipine 5'));
        if (way == 'a finger') {
          await tester.longPress(row('Amlodipine 5'));
        } else {
          final line = tester.getSemantics(row('Amlodipine 5'));
          expect(line.getSemanticsData().hint, 'Hold if it is not available');
          tester.semantics.longPress(find.semantics.byPredicate((node) => node == line));
        }
        await app.settle();
        // The button on the page, and the title of the sheet.
        expect(find.text('Item not available'), findsNWidgets(2));
        expect(tester.widget<CapsuleButton>(_button('Remove item')).onPressed, isNotNull);
      });
    }

    group('something else for a missing item', () {
      /// An accepted order with a tablet that other makers have too. What the shop would offer
      /// first comes with it.
      Future<(TestApp, String, OrderLine, Product)> missing(
        WidgetTester tester,
        Map<String, int> items,
      ) async {
        final app = await counter(tester), id = app.ordered(items);
        app.as(_shop, 'acceptOrder', {'id': id});
        final wanted = app.all.get(Col.products, 'paracetamol-650');
        final twin = [
          ...app.all
              .all(Col.products)
              .where((p) => p.isSubstituteFor(wanted) && p.stockOn(app.now) > 0),
        ].reduce((a, b) => b.price < a.price ? b : a);
        await app.push(Paths.shopOrder(id));
        return (app, id, app.order(id).lineOf('paracetamol-650')!, twin);
      }

      testWidgets('the customer is asked, and what they take comes in its place', (tester) async {
        final (app, id, line, twin) = await missing(tester, {
          'paracetamol-650': 1,
          'ors-orange': 1,
        });
        await app.say('Item not available');
        expect(_button('Offer replacement'), findsNothing);
        await tester.tap(find.text(line.name).last);
        await app.settle();
        await tester.tap(_button('Offer replacement'));
        await app.settle();
        expect(find.text('For ${line.name}'), findsOne);
        // It has the same name, so it goes by who makes it.
        expect(twin.name, line.name);
        expect(find.text(twin.maker), findsOne);
        final more = offerPreview(app.order(id), line, twin, 1, shop: app.backend.db.shop).more;
        expect(
          find.text(
            more.isZero
                ? 'Same price'
                : '${more.isNegative ? -more : more} ${more.isNegative ? 'less' : 'more'}',
          ),
          findsOne,
        );
        // Two of them, after all one is not enough.
        await tester.tap(find.bySemanticsLabel(RegExp('^(One more|More|Add).*${twin.name}')).first);
        await app.settle();
        await tester.tap(_button('Ask Ananya'));
        await app.settle();
        final offer = app.order(id).offer!;
        expect((offer.insteadId, offer.qty), (twin.id, 2));
        expect(find.text('Sent. Ananya has 10 minutes to answer.'), findsOne);
        // Both sheets are gone, and only the button on the page is left.
        expect(find.text('Offer replacement'), findsNothing);
        expect(find.text('Item not available'), findsOne);
        final until = clockLabel(offer.until).replaceAll(' ', '\u00a0');
        expect(find.text('Offered ${twin.maker}, until $until'), findsOne);

        // All the rest can be packed, but the bag stays open.
        await app.press(row('ORS orange'));
        expect(inBag(tester), {'ors-orange'});
        expect(tester.widget<StepButton>(find.byType(StepButton)).onPressed, isNull);
        expect(find.text('Waiting for Ananya'), findsOne);
        await app.go(Paths.shopOrders);
        await app.tab(Stage.packing);
        await app.reach(find.text('Waiting for reply'));
        await app.push(Paths.shopOrder(id));

        app.as(_ananya, 'answerOffer', {'id': id, 'yes': true});
        await app.settle(1200);
        expect(app.order(id).lines.first.productId, twin.id);
        expect(_words('Offered '), findsNothing);
        expect(find.text('Waiting for Ananya'), findsNothing);
        expect(app.noticeTo(_shop).title, startsWith('Ananya Rao takes'));
        await app.press(row(twin.name));
        await app.settle(1600);
        expect(inBag(tester), {'ors-orange', twin.id});
        await tester.tap(_button('Mark as packed'));
        await app.letItStand();
        expect(app.order(id).status, OrderStatus.packed);
      });

      testWidgets('finding it after all ends the question', (tester) async {
        final (app, id, line, twin) = await missing(tester, {
          'paracetamol-650': 1,
          'ors-orange': 1,
        });
        app.as(_shop, 'offerInstead', {
          'id': id,
          'productId': line.productId,
          'insteadId': twin.id,
          'qty': 1,
        });
        await app.settle();
        // One question at a time.
        await app.say('Item not available');
        await tester.tap(find.text('ORS orange').last);
        await app.settle();
        expect(find.text('Waiting for Ananya to answer about ${line.name}'), findsOne);
        Navigator.of(tester.element(find.text('Item not available').last)).pop();
        await app.settle();
        await app.press(row(line.name));
        await app.settle();
        expect(app.order(id).offer, isNull);
        expect(inBag(tester), {line.productId});
        expect(_words('Offered '), findsNothing);
      });

      testWidgets('an only item can be swapped as well, for anything on the shelf', (tester) async {
        final (app, id, line, twin) = await missing(tester, {'paracetamol-650': 1});
        await app.say('Item not available');
        expect(_button('Cancel order'), findsOne);
        await tester.tap(_button('Offer replacement'));
        await app.settle();
        await tester.tap(find.text('Search products'));
        await app.settle();
        await tester.enterText(find.byType(EditableText).last, 'amoxicillin');
        await app.settle();
        final rx = app.all
            .all(Col.products)
            .firstWhere((p) => p.needsRx && p.salt.contains('Amox'));
        await tester.tap(find.text(rx.name).last);
        await app.settle();
        // Why not stands there, and there is nothing to press.
        expect(find.text('${rx.name} needs a prescription. Choose one that does not.'), findsOne);
        expect(tester.widget<CapsuleButton>(_button('Ask Ananya')).onPressed, isNull);
        // Two makers give it the same name.
        await tester.tap(_words(twin.maker).last);
        await app.settle();
        await tester.tap(_button('Ask Ananya'));
        await app.settle();
        expect(app.order(id).offer?.insteadId, twin.id);
        expect(find.text('Waiting for Ananya'), findsOne);
        app.as(_ananya, 'answerOffer', {'id': id, 'yes': false});
        await app.settle(1200);
        expect(app.order(id).lines.single.productId, line.productId);
        expect(find.text('1 item left'), findsOne);
      });

      testWidgets('for a prescription the doctor chooses', (tester) async {
        final app = await open(tester, _lalitha);
        await app.reach(row('Amlodipine 5'));
        await tester.longPress(row('Amlodipine 5'));
        await app.settle();
        expect(_words('is for the doctor to choose'), findsOne);
        expect(_button('Offer replacement'), findsNothing);
      });

      testWidgets('keeps its pictures with the largest letters on a small phone', (tester) async {
        for (final text in [0.92, 1.0, 1.3]) {
          final app = await startApp(
            tester,
            role: Role.shopkeeper,
            size: const Size(360, 780),
            text: text,
            lessMotion: true,
          );
          final id = app.ordered({'paracetamol-650': 2, 'ors-orange': 1});
          app.as(_shop, 'acceptOrder', {'id': id});
          await app.push(Paths.shopOrder(id));
          final context = tester.element(find.byType(PackingList));
          offerAnother(context, app.order(id), app.order(id).lines.first).ignore();
          await app.settle();
          final steppers = find.byType(QuantityStepper), many = steppers.evaluate().length;
          expect(many, greaterThan(1));
          for (var i = 0; i < many; i++) {
            final row = find.ancestor(of: steppers.at(i), matching: find.byType(Row)).first;
            final picture = find.descendant(of: row, matching: find.byType(MedicineArt));
            expect(picture, findsOne, reason: 'letters $text times as large');
            // One after the other in one line: the picture, the words, the button.
            final art = tester.getRect(picture), stepper = tester.getRect(steppers.at(i));
            expect(art.right, lessThan(stepper.left));
            expect((art.center.dy - stepper.center.dy).abs(), lessThan(1));
          }
        }
      });
    });

    testWidgets('without its only item it can only be cancelled', (tester) async {
      final app = await counter(tester);
      final id = app.ordered({'ors-orange': 6});
      await app.push(Paths.shopOrder(id));
      await app.say('Item not available');
      expect(find.text('ORS orange is the only item in this order.'), findsOne);
      await tester.tap(_button('Cancel order'));
      await app.settle();
      await app.say('Out of stock');
      await tester.tap(_button('Cancel order').last);
      await app.settle(2000);
      expect(app.order(id).status, OrderStatus.cancelled);
      expect(app.order(id).cancelReason, 'Out of stock');
      expect(find.text('Cancelled'), findsWidgets);
    });

    testWidgets('can carry a note to the customer', (tester) async {
      final app = await open(tester, _rohan);
      await app.say('Add note');
      expect(find.text('Note for Rohan'), findsOne);
      await tester.enterText(find.byType(EditableText).last, 'The bandage comes in a new box.');
      await tester.tap(_button('Send'));
      await app.settle();
      expect(app.from(_rohan).shopNote, 'The bandage comes in a new box.');
      expect(find.text('The bandage comes in a new box.'), findsOne);
      // An empty one takes it away again.
      await app.say('Edit note');
      await tester.enterText(find.byType(EditableText).last, '');
      await tester.tap(_button('Save'));
      await app.settle();
      expect(app.from(_rohan).shopNote, isEmpty);
    });

    testWidgets('is offered to riders, or given to one who has room', (tester) async {
      final app = await counter(tester);
      final id = app.from(_meenakshi).id;
      // Santhosh gets as many as he can carry.
      app.as(_rider, 'setOnline', {'online': true});
      for (var i = 0; i < 3; i++) {
        final other = app.ordered({'ors-orange': 6});
        app
          ..pack(other)
          ..as(_shop, 'assignRider', {'id': other, 'riderId': _rider});
      }
      await app.push(Paths.shopOrder(id));
      await tester.tap(_button('Assign rider'));
      await app.settle();
      expect(find.text('Sent to 3 riders, or choose one'), findsOne);
      expect(_words(RegExp('^3 orders, .*full\$')), findsOne);
      await tester.tap(find.text('Santhosh Naik'));
      await app.settle();
      expect(app.order(id).rider, isNull);
      await tester.tap(find.text('Kiran Gowda'));
      await app.settle();
      expect(app.order(id).rider?.name, 'Kiran Gowda');
      // It can still go to somebody else.
      await app.press(find.text('Kiran Gowda'));
      expect(find.text('Change rider'), findsOne);
      final ticked = find.ancestor(
        of: find.byIcon(Icons.check_circle_rounded),
        matching: find.byType(PanelRow),
      );
      expect(tester.widget<PanelRow>(ticked).title, 'Kiran Gowda');
      await tester.tap(find.text('Faizan Ahmed').last);
      await app.settle();
      expect(app.order(id).rider?.name, 'Faizan Ahmed');
    });

    testWidgets('can be marked as paid', (tester) async {
      final app = await open(tester, _rohan);
      await app.say('Mark as paid');
      expect(find.text('${app.from(_rohan).bill.payable} paid by'), findsOne);
      await app.say('UPI');
      expect(app.from(_rohan).payStatus, PayStatus.paid);
      await app.reach(find.text('Paid by UPI'));
      expect(find.text('Mark as paid'), findsNothing);
    });

    testWidgets('can be cancelled with a reason, and the money goes back', (tester) async {
      final app = await counter(tester);
      final id = app.ordered({'ors-orange': 6, 'paracetamol-650': 2}, useWallet: true);
      final used = app.order(id).bill.walletUsed;
      expect(used.isPositive, isTrue);
      await app.push(Paths.shopOrder(id));
      await app.say('Cancel order');
      expect(find.text('What has been paid goes back to the wallet straight away.'), findsOne);
      await app.say('Address too far');
      await tester.tap(_button('Cancel order'));
      await app.settle(2000);
      expect(app.order(id).status, OrderStatus.cancelled);
      expect(app.order(id).refunded, used);
      expect(find.text('$used is back in the wallet'), findsOne);
      expect(_button('Accept order'), findsNothing);
    });

    testWidgets('one on the road can be closed when the rider is out of reach', (tester) async {
      final app = await open(tester, _gurpreet);
      final order = app.from(_gurpreet);
      final owed = balanceOf(app.all, order.rider!.id, LedgerKind.earning);
      await app.say('Close delivery');
      // Nobody has paid, so nothing is said about money that goes back.
      expect(find.text('Faizan brings the bag back and is still paid.'), findsOne);
      await app.say('Rider cannot be reached');
      await tester.tap(_button('Close delivery'));
      await app.settle(2000);
      expect(app.order(order.id).status, OrderStatus.returned);
      expect(balanceOf(app.all, order.rider!.id, LedgerKind.earning), greaterThan(owed));
      // The packs count again once somebody has unpacked the bag.
      expect(find.byType(BagComesBack), findsOne);
      expect(find.byType(OverPanel), findsNothing);
      app.as(_shop, 'bagIsBack', {'id': order.id, 'waste': const <String>[]});
      await app.settle(2000);
      expect(find.widgetWithText(OverPanel, 'Returned'), findsOne);
      expect(find.text('Rider cannot be reached'), findsWidgets);
    });

    testWidgets('closing one that is paid names what goes back', (tester) async {
      final app = await counter(tester);
      final id = app.ordered({'ors-orange': 6}, useWallet: true);
      app.sendOff(id);
      final paid = app.order(id).payStatus == PayStatus.paid
          ? app.order(id).bill.total
          : app.order(id).bill.walletUsed;
      await app.push(Paths.shopOrder(id));
      await app.say('Close delivery');
      expect(_words('Ananya gets $paid back in the wallet'), findsOne);
      await app.say('Customer not at home');
      await tester.tap(_button('Close delivery'));
      await app.settle(2000);
      expect(app.order(id).refunded, paid);
    });

    testWidgets('one for later says when it leaves and who hears of it', (tester) async {
      final app = await counter(tester);
      final day = dayOf(app.now);
      final slot = DeliverySlot(
        kind: SlotKind.scheduled,
        start: day.add(const Duration(hours: 16)),
        end: day.add(const Duration(hours: 18)),
      );
      final id = app.ordered({'ors-orange': 6}, slot: slot);
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.settle();
      // It is no work for now, so it does not count among what waits.
      expect(
        tester.widget<WorkTile>(find.widgetWithText(WorkTile, 'To pack')).count,
        1,
        reason: 'only the one that is being packed already',
      );
      await app.push(Paths.shopOrder(id));
      expect(
        tester.widget<AppPage>(find.byType(AppPage)).subtitle,
        '${app.order(id).number}, today, 4 pm to 6 pm',
      );
      await app.reach(find.text('Requested once packed'));
      expect(_words(RegExp('^Pack by 4 pm, ')), findsOne);
    });

    testWidgets('a new prescription on it stands out and leads to the check', (tester) async {
      final app = await open(tester, _pooja);
      final id = app.from(_pooja).id;
      expect(_button('Review prescription'), findsOne);
      app.as(_shop, 'reviewPrescription', {
        'id': app.order(id).prescriptionId,
        'approve': false,
        'note': 'The date is missing.',
      });
      await app.settle();
      expect(find.text('Prescription rejected'), findsOne);
      expect(_words('The date is missing.'), findsWidgets);
      expect(tester.widget<CapsuleButton>(_button('Waiting for Pooja')).onPressed, isNull);

      final second = app.as(_pooja, 'addPrescription', {
        'patientName': 'Pooja Patil',
        'photos': ['sample:2'],
        'doctorName': 'Dr. Anita Paul',
        'note': '',
      });
      app.as(_pooja, 'swapPrescription', {'id': id, 'prescriptionId': asJson(second).str('id')});
      await app.settle();
      await app.say('New prescription');
      expect(app.path, Paths.shopPrescription(app.order(id).prescriptionId!));
      await tester.tap(_button('Approve order'));
      await app.settle(2600);
      // Back at the order, which can be packed now.
      expect(app.path, Paths.shopOrder(id));
      expect(_button('2 items left'), findsOne);
      await app.letItStand();
      expect(app.order(id).status, OrderStatus.accepted);
    });

    testWidgets('warns about an allergy before anything is packed', (tester) async {
      await open(
        tester,
        _lalitha,
        prepare: (db) {
          final her = db.get(Col.users, _lalitha);
          db.put(
            Col.users,
            her.copyWith(
              patients: [
                for (final (i, p) in her.patients.indexed)
                  i == 0 ? p.copyWith(allergies: ['Amlodipine']) : p,
              ],
            ),
          );
        },
      );
      expect(_words('is allergic to amlodipine'), findsOne);
      final caution = tester.getTopLeft(_words('is allergic to amlodipine')).dy;
      expect(caution, lessThan(tester.getTopLeft(find.byType(PackingList)).dy));
    });

    testWidgets('reaches the customer by phone and chat', (tester) async {
      final app = await open(tester, _rohan);
      final called = <Uri>[];
      final before = Launch.opener;
      Launch.opener = (uri, _) async {
        called.add(uri);
        return true;
      };
      addTearDown(() => Launch.opener = before);
      await tester.tap(_round('Message Rohan'));
      await app.settle();
      expect(app.path, startsWith('/chat/'));
      await tester.tap(_round('Back'));
      await app.settle();
      await tester.tap(_round('Call Rohan'));
      await app.settle();
      // Numbers of the demo ring nobody, so the app says so and does not dial.
      expect(called, isEmpty);
    });

    testWidgets('prints and shares its invoice once it is accepted', (tester) async {
      final app = await open(tester, _lalitha);
      final sent = <MethodCall>[];
      const channel = MethodChannel('net.nfet.printing');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent.add(call);
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      for (final row in ['Print invoice', 'Share invoice']) {
        final before = sent.length;
        await app.reach(find.text(row));
        // The PDF is drawn on another isolate, which needs real time.
        await tester.runAsync(() async {
          await tester.tap(find.text(row));
          for (var i = 0; i < 100 && sent.length == before; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        });
        await app.settle();
      }
      expect(sent.map((c) => c.method), ['printPdf', 'sharePdf']);
      final number = app.from(_lalitha).number;
      expect(sent.map((c) => (c.arguments as Map)['name']), everyElement(contains(number)));
      await app.go(Paths.shopOrder(app.from(_rohan).id));
      expect(find.text('Share invoice'), findsNothing);
    });

    testWidgets('that is gone says so and leads on', (tester) async {
      final app = await counter(tester, path: Paths.shopOrder('gone'));
      expect(find.text('Order not found'), findsOne);
      await app.say('View orders');
      expect(app.path, Paths.shopOrders);
    });

    testWidgets('an admin sees it without the prescription', (tester) async {
      final app = await open(tester, _pooja, role: Role.admin);
      expect(find.text('Only a shopkeeper can approve it.'), findsOne);
      expect(find.text('Review prescription'), findsNothing);
      // The shop's rules still have the last word.
      await tester.tap(_button('Accept order'));
      await app.settle(2000);
      expect(app.from(_pooja).status, OrderStatus.placed);
      expect(find.text('A shopkeeper has to check the prescription first.'), findsOne);
    });
  });

  group('a rider at the counter', () {
    /// Santhosh has two bags to collect, a closed one and one that is still open.
    Future<TestApp> shop(
      WidgetTester tester, {
      String path = Paths.shopStock,
      bool lessMotion = false,
      Role role = Role.shopkeeper,
    }) async {
      final app = await counter(tester, path: path, lessMotion: lessMotion, role: role);
      app.as(_rider, 'setOnline', {'online': true});
      for (final customer in [_meenakshi, _lalitha]) {
        app.as(_shop, 'assignRider', {'id': app.from(customer).id, 'riderId': _rider});
      }
      await app.settle();
      return app;
    }

    Finder capsule() => find.descendant(
      of: find.byType(RidersHere),
      matching: find.bySemanticsLabel(RegExp('^Santhosh is here for ')),
    );
    double top(WidgetTester tester) => tester.getTopLeft(find.byType(Overlay).first).dy;

    testWidgets('drops in on every page with the code, and covers nothing', (tester) async {
      final app = await shop(tester);
      final bag = app.from(_meenakshi);
      expect(capsule(), findsNothing);
      expect(top(tester), 0);
      app.as(_rider, 'atCounter');
      await app.settle();
      expect(capsule(), findsOne);
      expect(find.bySemanticsLabel(RegExp('The code is ')), findsOne);
      for (final digit in bag.pickupCode!.split('')) {
        expect(find.descendant(of: capsule(), matching: find.text(digit)), findsWidgets);
      }
      final height = top(tester);
      expect(height, greaterThanOrEqualTo(tester.getBottomLeft(capsule()).dy));
      expect(find.text('View'), findsNothing, reason: 'the capsule is the news');

      // It stays from page to page, and only the page of that order goes without.
      await app.go(Paths.shopMore);
      expect(top(tester), height);
      await tester.tap(capsule());
      await app.settle();
      expect(app.path, Paths.shopOrder(bag.id));
      expect(capsule(), findsNothing);
      expect(top(tester), 0);
      await tester.tap(_round('Back'));
      await app.settle();
      expect(capsule(), findsOne);
    });

    testWidgets('leaves when they have the bag, and asks for the next one', (tester) async {
      for (final lessMotion in [false, true]) {
        final app = await shop(tester, lessMotion: lessMotion);
        final bag = app.from(_meenakshi), open = app.from(_lalitha);
        app.as(_rider, 'atCounter');
        await app.settle();
        app.as(_rider, 'pickUp', {'id': bag.id, 'code': bag.pickupCode});
        await app.settle(3000);
        expect(find.bySemanticsLabel(RegExp('here for ${open.number}. It is not')), findsOne);
        expect(find.text('Pack'), findsOne);

        // The code comes as soon as somebody has closed that bag.
        app.pack(open.id);
        await app.settle();
        expect(find.text('Pack'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('for ${open.number}. The code is')), findsOne);
        app.as(_rider, 'pickUp', {'id': open.id, 'code': app.order(open.id).pickupCode});
        await app.settle(3000);
        expect(capsule(), findsNothing);
        expect(top(tester), 0);
      }
    });

    testWidgets('pushed up they stay away, and Today still knows', (tester) async {
      final app = await shop(tester, path: Paths.shopHome);
      app.as(_rider, 'atCounter');
      await app.settle();
      final line = find.descendant(
        of: find.byType(NeedsYou),
        matching: find.text(isHere('Santhosh')),
      );
      expect(capsule(), findsOne);
      expect(line, findsNothing, reason: 'nobody has to read it twice');
      await tester.fling(capsule(), const Offset(0, -60), 900);
      await app.settle();
      expect(capsule(), findsNothing);
      expect(top(tester), 0);
      expect(line, findsOne);
      await app.go(Paths.shopMore);
      expect(capsule(), findsNothing);
    });

    testWidgets('the page does not move under a finger or a keyboard', (tester) async {
      final app = await shop(tester);
      final finger = await tester.startGesture(const Offset(200, 700));
      app.as(_rider, 'atCounter');
      await app.settle();
      expect(capsule(), findsNothing);
      await finger.up();
      await app.settle(400);
      expect(capsule(), findsNothing);
      await app.settle();
      expect(capsule(), findsOne);

      // With the keyboard open a small screen has no room for both.
      tester.view.viewInsets = const FakeViewPadding(bottom: 420);
      await app.settle();
      expect(capsule(), findsNothing);
      expect(top(tester), 0);
      tester.view.viewInsets = FakeViewPadding.zero;
      await app.settle();
      expect(capsule(), findsOne);
    });

    testWidgets('is nothing for an owner who has somebody at the counter', (tester) async {
      final app = await shop(tester, path: Paths.adminHome, role: Role.admin);
      app.as(_rider, 'atCounter');
      await app.settle();
      expect(capsule(), findsNothing);
      app.as(app.me.id, 'setUserStatus', {'id': _shop, 'status': 'blocked'});
      await app.settle();
      expect(capsule(), findsOne);
    });
  });

  group('a rider on the road', () {
    /// The bag that is under way when the day starts.
    Order away(TestApp app) =>
        app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.pickedUp);

    /// Their phone tells where they are, [far] along the road, from 0 to 1.
    void ride(TestApp app, double far) {
      final order = away(app), spot = pointAlong(order.path, far);
      app.as(order.rider!.id, 'moveRider', {'at': spot.at.toJson(), 'heading': spot.heading});
    }

    for (final path in [Paths.shopHome, DrawerScreen.path, Paths.shopMore, Paths.shopOrders]) {
      testWidgets('leaves $path alone while they only move', (tester) async {
        final app = await counter(tester, path: path);
        if (path == Paths.shopOrders) await app.tab(Stage.road);
        await app.settle(3000);
        Future<int> built({required bool riding}) async {
          var many = 0;
          debugOnRebuildDirtyWidget = (_, _) => many++;
          for (var i = 0; i < 10; i++) {
            if (riding) ride(app, 0.2 + i / 100);
            await tester.pump(const Duration(milliseconds: 100));
          }
          debugOnRebuildDirtyWidget = null;
          return many;
        }

        final still = await built(riding: false), more = await built(riding: true) - still;
        // Counts what little the app itself looks at, for each of ten reports.
        expect(more / 10, lessThan(15));
      });
    }

    testWidgets('is as far on their card as on the map', (tester) async {
      final app = await counter(tester, path: Paths.shopOrders);
      await app.tab(Stage.road);
      final name = away(app).rider!.name.split(' ').first;
      for (final way in [0.2, 0.5]) {
        ride(app, way);
        await app.settle(300);
        final left = away(app).eta!.difference(app.now) + const Duration(seconds: 30);
        expect(find.text('$name will be there in ${spanLabel(left)}'), findsOne);
      }
      ride(app, 1);
      // They park, and nothing more comes from their phone.
      await app.settle(61000);
      expect(find.text('$name is nearly there'), findsOne);
      await app.go(Paths.shopRiders);
      Finder far() => find.text(distanceLabel(app.all.shop.at.kmTo(away(app).riderAt!)));
      expect(find.text('Nearly there'), findsOne);
      expect(far(), findsOne);
      ride(app, 0.3);
      await app.settle(300);
      expect(find.text('Nearly there'), findsNothing);
      expect(far(), findsOne);
    });
  });

  group('a sale over the counter', () {
    String sale(TestApp app) => Order.fromJson(
      asJson(
        app.as(_shop, 'counterSale', {
          'items': [
            {'productId': 'ors-orange', 'qty': 2},
          ],
          'method': 'cash',
        }),
      ),
    ).id;

    testWidgets('can be undone for a day', (tester) async {
      final app = await counter(tester);
      final before = app.all.get(Col.products, 'ors-orange').stockOn(app.now);
      final id = sale(app);
      expect(app.all.get(Col.products, 'ors-orange').stockOn(app.now), before - 2);
      await app.push(Paths.shopOrder(id));
      expect(find.text(walkInCustomer), findsOne);
      final sold = midSentence(dayTimeLabel(app.now, app.now));
      expect(find.text('${app.order(id).number}, $sold'), findsOne);
      await app.say('Undo sale');
      final total = app.order(id).bill.total;
      expect(find.text('Return $total to the customer.'), findsOne);
      await app.say('Wrong item');
      await tester.tap(_button('Undo sale'));
      await app.settle(2000);
      expect(app.order(id).status, OrderStatus.cancelled);
      expect(app.all.get(Col.products, 'ors-orange').stockOn(app.now), before);
      expect(find.text('Sale undone'), findsOne);
      expect(find.text('$total went back in cash'), findsOne);
      expect(find.text('Undo sale'), findsNothing);
    });

    testWidgets('money goes back for an order by phone too, when nobody has an account', (
      tester,
    ) async {
      final app = await counter(tester);
      final home = app.all.get(Col.addresses, 'adr_home').toJson(), now = app.now;
      final sold = app.as(_shop, 'phoneOrder', {
        'items': [const CartItem(productId: 'paracetamol-650', qty: 2).toJson()],
        'payMethod': PayMethod.cash.name,
        'slot': DeliverySlot(kind: SlotKind.express, start: now, end: now).toJson(),
        'address': {...home, 'recipient': 'Joseph Mathew', 'phone': '55501 23456'},
        'packed': true,
      });
      final id = Order.fromJson(asJson(sold)).id;
      app
        ..as(_rider, 'setOnline', {'online': true})
        ..as(_shop, 'assignRider', {'id': id, 'riderId': _rider})
        ..as(_rider, 'pickUp', {'id': id, 'code': app.order(id).pickupCode});
      await app.push(Paths.shopOrder(id));
      expect(find.text('Refund'), findsNothing, reason: 'nobody has paid yet');
      app
        ..as(_rider, 'arrive', {'id': id})
        ..as(_rider, 'deliver', {'id': id, 'code': app.order(id).deliveryCode});
      await app.settle(5000);
      expect(app.order(id).status, OrderStatus.delivered);
      await app.reach(find.text('Refund'));
      await app.say('Refund');
      expect(find.text('Cash'), findsWidgets);
    });

    testWidgets('what went back for it stands below the receipt, at any age', (tester) async {
      final app = await counter(
        tester,
        prepare: (db) => db.put(Col.orders, _oldSale(db).copyWith(refunds: const [])),
      );
      final old = _oldSale(app.backend.db);
      await app.push(Paths.shopOrder(old.id));
      expect(find.text('Undo sale'), findsNothing);
      await app.reach(find.text('Refund'));
      final item = old.itemsLeft.first;
      app.as(_shop, 'refundOrder', {
        'id': old.id,
        'amount': 1000,
        'how': 'upi',
        'reason': 'Bought one too many',
        'items': [CartItem(productId: item.productId, qty: 1).toJson()],
        'restock': true,
      });
      await app.settle();
      final name = old.lineOf(item.productId)!.name;
      expect(find.text('₹10 refunded by UPI'), findsOne);
      expect(_words(RegExp('^Bought one too many: .*$name')), findsOne);
      expect(_words('back in stock'), findsOne);
      // All of it is gone, and nothing more can go.
      app.as(_shop, 'refundOrder', {
        'id': old.id,
        'amount': app.order(old.id).refundLeft.minor,
        'how': 'cash',
        'reason': 'All of it',
      });
      await app.settle();
      expect(find.text('Refund'), findsNothing);
    });

    testWidgets('the offer ends when the shop stops taking it back', (tester) async {
      final ids = <String>[];
      const minute = Duration(minutes: 1);
      final app = await counter(
        tester,
        prepare: (db) {
          final start = DateTime(2026, 6, 18, 11, 20);
          final sales = db.all(Col.orders).where((o) => o.isCounter && !o.status.isFailed);
          for (final (i, o) in sales.take(2).toList().indexed) {
            final at = start.subtract(i == 0 ? undoSaleFor - minute : undoSaleFor + minute);
            db.put(Col.orders, o.copyWith(createdAt: at));
            ids.add(o.id);
          }
        },
      );
      final [inTime, late] = ids;
      await app.push(Paths.shopOrder(late));
      expect(find.text('Undo sale'), findsNothing);
      expect(
        () => app.as(_shop, 'cancelOrder', {'id': late, 'reason': 'Late'}),
        throwsA(isA<AppFault>()),
      );
      await app.go(Paths.shopHome);
      await app.push(Paths.shopOrder(inTime));
      expect(find.text('Undo sale'), findsOne);
      app.as(_shop, 'cancelOrder', {'id': inTime, 'reason': 'In time'});
      expect(app.order(inTime).status, OrderStatus.cancelled);
    });
  });

  group('prescriptions', () {
    /// The chips and fields of a sheet are on top of the page.
    Future<void> refuse(TestApp app, String reason, {bool typed = false}) async {
      final tester = app.tester;
      await tester.tap(_button('Reject').first);
      await app.settle();
      if (typed) {
        await tester.enterText(find.byType(EditableText).last, reason);
      } else {
        await tester.tap(find.text(reason));
      }
      await app.settle(400);
      await tester.tap(_button('Reject').last);
      await app.settle(2600);
    }

    testWidgets('are checked one after another, the longest wait first', (tester) async {
      final app = await counter(tester, path: Paths.shopMore);
      await app.say('Prescriptions');
      expect(app.path, Paths.shopPrescriptions);
      final karthik = app.rxFor('Karthik Rao'), pooja = app.rxFor('Pooja Patil');
      expect(
        tester.getTopLeft(find.text('Karthik Rao')).dy,
        lessThan(tester.getTopLeft(find.text('Pooja Patil')).dy),
      );
      expect(find.byType(PackStack), findsOne, reason: 'only one of them holds an order up');
      expect(find.text('Thomas Mathew'), findsNothing, reason: 'behind the other tab');

      await tester.tap(_button('Review').first);
      await app.settle();
      expect(app.path, Paths.shopPrescription(karthik.id));
      final doctor = find.byType(EditableText);
      await app.reach(doctor);
      expect(tester.widget<EditableText>(doctor).controller.text, 'Dr. Anita Paul');
      await tester.enterText(doctor, 'Dr. Anita Paul, Domlur');

      // What is on the paper goes into the customer's basket.
      await app.press(_button('Add'));
      await tester.enterText(find.byType(EditableText).last, 'azithromycin');
      await app.settle();
      await tester.tap(find.byType(QuantityStepper).first);
      await app.settle();
      await tester.tap(_button('Save'));
      await app.settle();
      expect(find.text('Azithromycin 500'), findsOne);

      await app.say('1 month');
      await app.say('Add note');
      await tester.enterText(find.byType(EditableText).last, 'One tablet a day.');
      await tester.tap(_button('Save'));
      await app.settle();
      await tester.tap(_button('Approve'));
      await app.settle(2600);

      // The next one slid in by itself, and starts afresh.
      expect(find.text('Pooja Patil'), findsWidgets);
      expect(find.text('Karthik Rao'), findsNothing);
      await refuse(app, 'Date missing');
      final turned = app.all.get(Col.prescriptions, pooja.id);
      expect((turned.status, turned.reviewNote), (RxStatus.rejected, 'Date missing'));
      expect(turned.suggested, isEmpty);
      expect(app.path, Paths.shopPrescriptions);
      expect(find.text('All reviewed'), findsOne);
      expect(find.text('No new prescriptions'), findsOne);

      final checked = app.all.get(Col.prescriptions, karthik.id);
      expect(checked.status, RxStatus.approved);
      expect(checked.doctorName, 'Dr. Anita Paul, Domlur');
      expect(checked.reviewedBy, 'Ravi Shenoy');
      expect(checked.reviewNote, 'One tablet a day.');
      expect(checked.suggested.map((i) => (i.productId, i.qty)), [('azithromycin-500', 1)]);
      final days = checked.validUntil!.difference(checked.reviewedAt!).inHours / 24;
      expect(days, closeTo(30, 1));
    });

    testWidgets('a yes to the paper takes the order that waits for it along', (tester) async {
      final app = await counter(tester, path: Paths.shopPrescriptions);
      final order = app.from(_pooja), id = order.prescriptionId!;
      app.as(_shop, 'reviewPrescription', {'id': app.rxFor('Karthik Rao').id, 'approve': true});
      await app.settle();
      await app.say('Pooja Patil');
      expect(app.path, Paths.shopPrescription(id));
      expect(_button('Approve'), findsNothing);
      await tester.tap(_button('Approve order'));
      await app.settle(400);
      // The page stands still under the stamp.
      expect(_button('Approve order'), findsOne);
      expect(find.text('Medicines'), findsOne);
      await app.settle(2000);
      expect(app.path, Paths.shopPrescriptions);
      expect(find.text('Order accepted'), findsOne);
      expect(find.text('No new prescriptions'), findsOne);
      expect(app.rxFor('Pooja Patil').status, RxStatus.pending);
      await app.letItStand();
      final paper = app.rxFor('Pooja Patil');
      expect(paper.status, RxStatus.approved);
      expect(app.order(order.id).status, OrderStatus.accepted);
      // Without another word it was good for this order.
      expect((paper.onceOnly, paper.usedOn), (true, order.number));
    });

    testWidgets('what is new on a checked one is looked for before it is sold', (tester) async {
      final app = await counter(tester);
      final paper = app.rxFor('Lakshmi Rao');
      String ordered(String product) => app.ordered({product: 1}, prescriptionId: paper.id);
      await app.push(Paths.shopOrder(ordered('metformin-500')));
      expect(_button('Accept order'), findsOne, reason: 'the pharmacist knows this one');

      final found = ordered('pantoprazole-40');
      await app.push(Paths.shopOrder(found));
      await tester.tap(_button('Review prescription'));
      await app.settle();
      expect(app.path, Paths.shopPrescription(paper.id));
      expect(find.widgetWithText(Tag, 'New'), findsOne);
      await tester.tap(_button('Approve'));
      await app.settle(2600);
      await app.letItStand();
      expect(app.order(found).status, OrderStatus.accepted);
      final after = app.rxFor('Lakshmi Rao');
      expect(after.covers, unorderedEquals([...paper.covers, 'pantoprazole-40']));
      expect(after.validUntil, paper.validUntil, reason: 'a second look makes it no younger');

      // It waits in the queue like all others.
      for (final patient in ['Karthik Rao', 'Pooja Patil']) {
        app.as(_shop, 'reviewPrescription', {'id': app.rxFor(patient).id, 'approve': true});
      }
      final missing = ordered('azithromycin-500');
      await app.push(Paths.shopPrescriptions);
      await app.say('Lakshmi Rao');
      expect(find.byType(EditableText), findsNothing, reason: 'all the rest was read before');
      await tester.tap(_button('Not found'));
      await app.settle(300);
      expect(find.widgetWithText(RxStamp, 'Not found'), findsOne);
      expect(find.widgetWithText(RxStamp, 'Rejected'), findsNothing, reason: 'the rest is good');
      await app.settle(1200);
      expect(app.path, Paths.shopPrescriptions);
      expect(find.text('Lakshmi Rao'), findsNothing);
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(find.text('Lakshmi Rao'), findsOne);
      await app.letItStand();
      expect(app.rxFor('Lakshmi Rao').lacks, isEmpty);

      await app.say('Lakshmi Rao');
      await tester.tap(_button('Not found'));
      await app.settle(1700);
      await app.letItStand();
      expect(app.rxFor('Lakshmi Rao').status, RxStatus.approved);
      expect(app.rxFor('Lakshmi Rao').lacks, ['azithromycin-500']);
      expect(app.noticeTo(_ananya).title, contains('prescription'));
      await app.push(Paths.shopOrder(missing));
      expect(find.text('New prescription needed'), findsOne);
      expect(_words('Azithromycin 500 is not on the last one.'), findsOne);
      expect(tester.widget<StepButton>(find.byType(StepButton)).onPressed, isNull);
    });

    testWidgets('each medicine is on the paper or not, and the rest goes on without it', (
      tester,
    ) async {
      final app = await counter(tester);
      final paper = app.rxFor('Karthik Rao');
      final id = app.ordered({
        'azithromycin-500': 1,
        'pantoprazole-40': 1,
        'ors-orange': 2,
      }, prescriptionId: paper.id);
      await app.push(Paths.shopPrescription(paper.id));
      expect(_words('ORS'), findsNothing, reason: 'nobody has to look for that');
      Finder answer(String medicine, String words) =>
          find.byWidgetPredicate((w) => w is Pressable && w.label == '$medicine, $words');
      bool isFound(String medicine) {
        final yes = tester.widget<Pressable>(answer(medicine, 'found')).selected!;
        final no = tester.widget<Pressable>(answer(medicine, 'not found')).selected!;
        expect(yes, isNot(no));
        return yes;
      }

      Future<void> mark(String medicine, String words) => app.press(answer(medicine, words));
      expect(isFound('Azithromycin 500'), isTrue);
      expect(isFound('Pantoprazole 40'), isTrue);

      // With nothing on it there is nothing to approve, and the reason is there already.
      await mark('Azithromycin 500', 'not found');
      await mark('Pantoprazole 40', 'not found');
      expect(isFound('Azithromycin 500'), isFalse);
      expect(tester.widget<CapsuleButton>(_button('Approve')).onPressed, isNull);
      await tester.tap(_button('Reject').first);
      await app.settle();
      expect(find.text('Azithromycin 500 and Pantoprazole 40 not found'), findsOne);
      await tester.binding.handlePopRoute();
      await app.settle();

      await mark('Azithromycin 500', 'found');
      await app.reach(find.text('This order'));
      await tester.tap(_button('Approve 1 of 2'));
      await app.settle(2600);
      await app.letItStand();
      final after = app.rxFor('Karthik Rao'), order = app.order(id);
      expect(after.status, RxStatus.approved);
      expect(after.covers, ['azithromycin-500']);
      expect(after.lacks, ['pantoprazole-40']);
      expect((after.onceOnly, after.usedOn), (true, order.number));
      expect(order.status, OrderStatus.placed);

      // Without the other one the order can go.
      await app.push(Paths.shopOrder(id));
      expect(find.text('New prescription needed'), findsOne);
      await app.press(_button('Remove item'));
      await app.press(_button('Remove item').last);
      expect(app.order(id).lines, hasLength(2));
      expect(find.text('New prescription needed'), findsNothing);
      await tester.tap(_button('Accept order'));
      await app.settle();
      await app.letItStand();
      expect(app.order(id).status, OrderStatus.accepted);
    });

    testWidgets('undoing a yes brings the paper back as it was filled in', (tester) async {
      final app = await counter(tester, path: Paths.shopPrescriptions);
      await tester.tap(_button('Review').first);
      await app.settle();
      await app.reach(find.byType(EditableText));
      await tester.enterText(find.byType(EditableText), 'Dr. Anita Paul, Domlur');
      await app.say('1 month');
      await tester.tap(_button('Approve'));
      await app.settle(1700);
      expect(find.text('Pooja Patil'), findsWidgets);
      expect(find.text('Prescription approved'), findsOne);
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(find.text('Karthik Rao'), findsWidgets);
      expect(find.text('Pooja Patil'), findsNothing);
      await app.reach(find.byType(EditableText));
      final doctor = tester.widget<EditableText>(find.byType(EditableText));
      expect(doctor.controller.text, 'Dr. Anita Paul, Domlur');
      await app.letItStand();
      expect(app.rxFor('Karthik Rao').status, RxStatus.pending);

      // The same paper goes through now, with the month that was chosen.
      await tester.tap(_button('Approve'));
      await app.settle(1700);
      await app.letItStand();
      final rx = app.rxFor('Karthik Rao');
      expect((rx.status, rx.doctorName), (RxStatus.approved, 'Dr. Anita Paul, Domlur'));
      expect(rx.validUntil!.difference(rx.reviewedAt!).inDays, closeTo(30, 1));
    });

    testWidgets('a thumb that is still going does not decide about the next one', (tester) async {
      final app = await counter(tester, path: Paths.shopPrescriptions);
      await tester.tap(_button('Review').first);
      await app.settle();
      await tester.tap(_button('Approve'));
      await app.settle(RxStamp.stay.inMilliseconds + Motion.slow.inMilliseconds + 200);
      expect(_button('Approve order'), findsOne);
      final thumb = tester.getCenter(_button('Approve order'));
      await tester.tapAt(thumb);
      await app.settle(200);
      expect(find.byType(RxStamp), findsNothing);
      // What was read can be answered.
      await app.settle(500);
      await tester.tapAt(thumb);
      await app.settle(200);
      expect(find.byType(RxStamp), findsOne);
      await app.settle(2000);
    });

    testWidgets('one that is not accepted needs a reason', (tester) async {
      final app = await counter(tester);
      final rx = app.rxFor('Karthik Rao');
      await app.push(Paths.shopPrescription(rx.id));
      await tester.tap(_button('Reject').first);
      await app.settle();
      expect(tester.widget<CapsuleButton>(_button('Reject').last).onPressed, isNull);
      await tester.tapAt(const Offset(195, 60));
      await app.settle();
      expect(app.rxFor('Karthik Rao').status, RxStatus.pending);
      await refuse(app, 'Page two is not in the picture.', typed: true);
      expect(app.rxFor('Karthik Rao').reviewNote, 'Page two is not in the picture.');
      expect(app.noticeTo(_ananya).body, contains('Page two is not in the picture.'));
    });

    testWidgets('the order that waits for one is shown to compare it with', (tester) async {
      final app = await counter(tester);
      await app.push(Paths.shopPrescription(app.rxFor('Pooja Patil').id));
      await app.reach(find.text('Medicines'));
      expect(find.text('Azithromycin 500'), findsOne);
      expect(find.text('Suggested basket'), findsNothing);
      for (final small in [app.from(_pooja).number, 'Add directions', 'Found', 'Not found']) {
        final target = find.ancestor(of: find.text(small), matching: find.byType(Pressable));
        expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48), reason: small);
      }
      await app.say(app.from(_pooja).number);
      expect(app.path, Paths.shopOrder(app.from(_pooja).id));
    });

    testWidgets('a decision can be changed, and keeps what was not touched', (tester) async {
      final app = await counter(tester);
      final id = app.rxFor('Karthik Rao').id;
      app.as(_shop, 'reviewPrescription', {
        'id': id,
        'approve': true,
        'note': 'One tablet a day.',
        'validDays': 180,
        'suggested': [
          {'productId': 'azithromycin-500', 'qty': 1},
        ],
      });
      await app.push(Paths.shopPrescription(id));
      expect(_button('Approve'), findsNothing);
      await app.say('Change decision');
      await app.reach(find.byType(EditableText));
      await tester.enterText(find.byType(EditableText), 'Dr. A. Paul');
      await tester.tap(_button('Approve'));
      await app.settle(2600);
      expect(find.text('Dr. A. Paul'), findsOne);
      await app.letItStand();
      final rx = app.all.get(Col.prescriptions, id);
      expect((rx.doctorName, rx.reviewNote), ('Dr. A. Paul', 'One tablet a day.'));
      expect(rx.suggested, hasLength(1));
      expect(rx.validUntil!.difference(rx.reviewedAt!).inDays, closeTo(180, 1));
      // It is still this page, and tells the new state.
      expect(_button('Approve'), findsNothing);
      expect(find.text('Dr. A. Paul'), findsOne);
    });

    testWidgets('changing what a colleague just decided starts from their decision', (
      tester,
    ) async {
      final app = await counter(tester);
      final id = app.rxFor('Karthik Rao').id;
      await app.push(Paths.shopPrescription(id));
      expect(_button('Approve'), findsOne);
      app.as(_shop, 'reviewPrescription', {
        'id': id,
        'approve': true,
        'doctorName': 'Dr. A. Paul',
        'note': 'One tablet a day.',
        'validDays': 180,
        'suggested': [
          {'productId': 'azithromycin-500', 'qty': 1},
        ],
      });
      await app.settle();
      await app.say('Change decision');
      await app.reach(find.text('Azithromycin 500'));
      await app.say('1 month');
      await tester.tap(_button('Approve'));
      await app.settle(2600);
      await app.letItStand();
      final rx = app.all.get(Col.prescriptions, id);
      expect((rx.doctorName, rx.reviewNote), ('Dr. A. Paul', 'One tablet a day.'));
      expect(rx.suggested.map((i) => (i.productId, i.qty)), [('azithromycin-500', 1)]);
      expect(rx.validUntil!.difference(rx.reviewedAt!).inDays, closeTo(30, 1));
    });

    testWidgets('what an approval said is gone once it is taken back', (tester) async {
      final app = await counter(tester);
      final id = app.rxFor('Karthik Rao').id;
      app.as(_shop, 'reviewPrescription', {
        'id': id,
        'approve': true,
        'note': 'One tablet a day.',
        'validDays': 180,
      });
      await app.push(Paths.shopPrescription(id));
      await app.say('Change decision');
      await refuse(app, 'Date missing');
      await app.say('Change decision');
      await tester.tap(_button('Approve'));
      await app.settle(2600);
      await app.letItStand();
      final rx = app.all.get(Col.prescriptions, id);
      expect((rx.status, rx.reviewNote), (RxStatus.approved, ''));
      expect(rx.validUntil!.difference(rx.reviewedAt!).inDays, closeTo(90, 1));
    });

    testWidgets('a link can be faster than the prescription it leads to', (tester) async {
      late final Prescription rx;
      final app = await counter(
        tester,
        prepare: (db) {
          rx = db.all(Col.prescriptions).lastWhere((rx) => rx.patientName == 'Karthik Rao');
          db.remove(Col.prescriptions, rx.id);
        },
      );
      await app.push(Paths.shopPrescription(rx.id));
      expect(find.text('Prescription not found'), findsOne);

      for (final db in [app.all, app.backend.db]) {
        db.put(Col.prescriptions, rx);
      }
      app.as(_shop, 'reviewPrescription', {'id': app.rxFor('Pooja Patil').id, 'approve': true});
      await app.settle();
      await app.reach(find.byType(EditableText));
      final doctor = tester.widget<EditableText>(find.byType(EditableText));
      expect(doctor.controller.text, 'Dr. Anita Paul');
      expect(_button('Approve'), findsOne);
    });

    testWidgets('one that an accepted order needs cannot be turned down', (tester) async {
      final app = await counter(tester);
      final order = app.from(_pooja), id = order.prescriptionId!;
      app
        ..as(_shop, 'reviewPrescription', {'id': id, 'approve': true})
        ..as(_shop, 'acceptOrder', {'id': order.id});
      await app.push(Paths.shopPrescription(id));
      await app.say('Change decision');
      await refuse(app, 'Date missing');
      expect(_words('Cancel ${order.number} first.'), findsOne);
      expect(app.all.get(Col.prescriptions, id).status, RxStatus.approved);
      // The page is ready for another try.
      expect(_button('Approve'), findsOne);
    });

    testWidgets('somebody else can be faster, or the customer takes it back', (tester) async {
      final app = await counter(tester);
      final karthik = app.rxFor('Karthik Rao').id;
      await app.push(Paths.shopPrescription(karthik));
      app.as(_shop, 'reviewPrescription', {'id': karthik, 'approve': true});
      await app.settle();
      expect(find.text('Approved'), findsOne);
      await tester.tap(_button('Review next'));
      await app.settle();
      expect(find.text('Pooja Patil'), findsWidgets);
      app.as(_pooja, 'cancelOrder', {'id': app.from(_pooja).id, 'reason': 'Test'});
      app.as(_pooja, 'deletePrescription', {'id': app.rxFor('Pooja Patil').id});
      await app.settle();
      expect(find.text('Prescription not found'), findsOne);
      await app.say('All prescriptions');
      expect(app.path, Paths.shopPrescriptions);
    });

    testWidgets('that were checked can be searched', (tester) async {
      final app = await counter(tester, path: Paths.shopPrescriptions);
      await app.say('Reviewed');
      final field = find.byType(EditableText);
      await app.reach(field);
      await tester.enterText(field, 'vihaan');
      await app.settle();
      expect(find.text('Vihaan Rao'), findsOne);
      expect(find.text('Lakshmi Rao'), findsNothing);
      await tester.enterText(field, 'nobody at all');
      await app.settle();
      expect(find.text('No results'), findsOne);
      await tester.enterText(field, '');
      await app.settle();
      await app.say('Rejected');
      expect(find.text('Vihaan Rao'), findsOne);
      expect(find.text('Lakshmi Rao'), findsNothing);
    });

    testWidgets('stay away from admins, who get the register', (tester) async {
      final app = await counter(tester, role: Role.admin, path: Paths.adminHome);
      for (final path in [
        Paths.shopPrescriptions,
        Paths.shopPrescription(app.rxFor('Karthik Rao').id),
      ]) {
        await app.push(path);
        expect(find.text('Only for shopkeepers'), findsOne);
        expect(find.text('Karthik Rao'), findsNothing);
      }
      await app.say('Open register');
      expect(find.text('Prescription register'), findsWidgets);
      expect(_button('Share register'), findsOne);
    });
  });

  group('the prescription register', () {
    Future<TestApp> register(WidgetTester tester, {void Function(Db db)? prepare}) async {
      final app = await counter(tester, path: Paths.shopMore, prepare: prepare);
      await app.say('Prescription register');
      return app;
    }

    List<RxSale> soldIn(TestApp app, int year, int month) => rxRegister(
      app.all.all(Col.orders),
      from: DateTime(year, month),
      to: DateTime(year, month + 1, 0),
    );

    testWidgets('goes month by month', (tester) async {
      final app = await register(tester);
      final june = soldIn(app, 2026, 6), may = soldIn(app, 2026, 5);
      expect(find.text('Jun 2026'), findsOne);
      expect(find.text('${june.length} entries'), findsOne);
      expect(find.text(june.first.line.name), findsWidgets);
      expect(find.text(june.first.patient), findsWidgets);
      expect(_round('Jul 2026'), findsNothing);
      await tester.tap(_round('May 2026'));
      await app.settle();
      expect(find.text('${may.length} entries'), findsOne);
      await tester.tap(_round('Apr 2026'));
      await app.settle();
      await tester.tap(_round('Mar 2026'));
      await app.settle();
      expect(find.text('Nothing sold in Mar 2026'), findsOne);
      expect(tester.widget<CapsuleButton>(_button('Share register')).onPressed, isNull);
      // Straight back to a month.
      await app.say('Mar 2026');
      await app.say('May');
      expect(find.text('${may.length} entries'), findsOne);
    });

    testWidgets('a line opens its order', (tester) async {
      final app = await register(tester);
      final first = soldIn(app, 2026, 6).first;
      await app.say(first.line.name);
      expect(app.path, Paths.shopOrder(first.order.id));
      expect(_words(first.order.number), findsWidgets);
    });

    testWidgets('grows when another one is handed over', (tester) async {
      final app = await register(tester);
      final before = soldIn(app, 2026, 6).length;
      app.as(_shop, 'counterSale', {
        'items': [
          {'productId': 'amlodipine-5', 'qty': 1},
        ],
        'method': 'cash',
        'rxChecked': true,
        'customerName': 'Mrs. Pinto',
      });
      await app.settle();
      expect(find.text('${before + 1} entries'), findsOne);
      // Nobody wrote down who signed it, and that shows.
      expect(find.text('No doctor name'), findsOne);
    });

    testWidgets('has Schedule H1 as a list of its own', (tester) async {
      final app = await register(tester);
      app.as(_shop, 'counterSale', {
        'items': [
          {'productId': 'cefixime-200', 'qty': 2},
          {'productId': 'amlodipine-5', 'qty': 1},
        ],
        'method': 'cash',
        'rxChecked': true,
        'customerName': 'Mrs. Pinto',
        'doctorName': 'Dr. Anil Rao',
        'doctorAddress': '14 Lake Road, Indiranagar',
      });
      await app.settle();
      final all = soldIn(app, 2026, 6);
      final strict = [...all.where((s) => s.line.schedule == Schedule.h1)];
      expect(strict.length, allOf(greaterThan(0), lessThan(all.length)));
      expect(find.text('Dr. Anil Rao'), findsNWidgets(2));
      await app.say('Schedule H1');
      expect(find.text(count(strict.length, 'entry', 'entries')), findsOne);
      expect(find.text('Amlodipine 5'), findsNothing);
      final shared = _catchShares();
      await tester.tap(_button('Share register'));
      await app.settle();
      expect(shared.single.fileNameOverrides, ['Schedule H1 register Jun 2026.csv']);
      final text = utf8.decode(await shared.single.files!.single.readAsBytes());
      expect(const LineSplitter().convert(text), hasLength(strict.length + 1));
      await app.say('All');
      expect(find.text('${all.length} entries'), findsOne);
    });

    testWidgets('is shared as a table', (tester) async {
      final app = await register(tester);
      final shared = _catchShares();
      await tester.tap(_button('Share register'));
      await app.settle();
      expect(shared.single.fileNameOverrides, ['Prescription register Jun 2026.csv']);
      final text = utf8.decode(await shared.single.files!.single.readAsBytes());
      final rows = const LineSplitter().convert(text);
      expect(rows.first, contains('Date,Bill,Patient,Phone,Address,Doctor,'));
      expect(rows, hasLength(soldIn(app, 2026, 6).length + 1));
    });

    testWidgets('says when it cannot be loaded, and tries again', (tester) async {
      final app = await counter(tester);
      final server = await app.connect();
      server.faults['pastOrders'] = [const AppFault.offline()];
      await app.go(Paths.shopMore);
      await app.say('Prescription register');
      expect(find.text('No connection'), findsOne);
      expect(tester.widget<CapsuleButton>(_button('Share register')).onPressed, isNull);
      await tester.tap(_button('Try again'));
      await app.settle();
      expect(find.text('No connection'), findsNothing);
      expect(find.text('${soldIn(app, 2026, 6).length} entries'), findsOne);
    });

    testWidgets('has the bills that phones no longer carry', (tester) async {
      late final Order old;
      final app = await register(
        tester,
        prepare: (db) {
          final one = db
              .all(Col.orders)
              .firstWhere((o) => o.isCounter && o.needsRx && o.status == OrderStatus.delivered);
          final at = DateTime(2025, 11, 12, 17, 5);
          db.put(
            Col.orders,
            old = one.copyWith(
              createdAt: at,
              updatedAt: at,
              events: [for (final e in one.events) e.copyWith(at: at)],
            ),
          );
        },
      );
      expect(app.backend.db.find(Col.orders, old.id), isNull);
      await app.say('Jun 2026');
      // This year has not got there yet, so the first one is last year's.
      await app.press(find.text('Nov').first);
      expect(find.text('Nov 2025'), findsOne);
      await app.say(old.lines.firstWhere((l) => l.needsRx).name);
      expect(find.text(old.number), findsOne);
      expect(_words('Sold on'), findsOne);
      expect(find.text('Print invoice'), findsOne);
    });
  });

  group('riders and cash', () {
    /// A button on the card of a rider.
    Finder onCard(String rider, String label) => find.descendant(
      of: find.ancestor(of: find.text(rider), matching: find.byType(Panel)).first,
      matching: _button(label),
    );

    /// Opens the way for one [side] of the money from the card of a rider.
    Future<void> settle(TestApp app, String rider, String side) async {
      await app.press(onCard(rider, 'Settle up'));
      await app.press(find.text(side));
    }

    testWidgets('cash is taken in, all of it or a part', (tester) async {
      final app = await counter(tester, path: Paths.shopRiders);
      Money held() => Money(balanceOf(app.all, 'usr_faizan', LedgerKind.cash));
      final all = held();
      expect(all.isPositive, isTrue);
      await settle(app, 'Faizan Ahmed', 'Cash only');
      final field = find.byType(EditableText);
      final typed = tester.widget<EditableText>(field).controller.text;
      expect(Money.of(num.parse(typed.replaceAll(',', ''))), all);
      expect(_button('Collect $all'), findsOne);
      expect(find.text('Pay by'), findsNothing, reason: 'Nobody is paid.');

      // Nobody can hand in more than they have.
      await tester.enterText(field, '9999');
      await app.settle(400);
      await tester.tap(_button('Collect ₹9,999'));
      await app.settle();
      expect(find.text('Faizan has only $all'), findsOne);
      expect(held(), all);

      const part = 100;
      await tester.enterText(field, '$part');
      await app.settle(400);
      expect(find.text('${all - Money.of(part)} left'), findsOne);
      await tester.tap(_button('Collect ₹$part'));
      await app.settle(2000);
      expect(held(), all - Money.of(part));
      expect(find.text('₹$part collected'), findsOne);
      expect(find.byType(MoneyField), findsNothing);

      await settle(app, 'Faizan Ahmed', 'Cash only');
      await tester.tap(_button('Collect ${held()}'));
      await app.settle(2000);
      expect(held(), Money.zero);

      // Only the pay is left, so there is nothing to choose any more.
      final owed = Money(balanceOf(app.all, 'usr_faizan', LedgerKind.earning));
      await app.press(onCard('Faizan Ahmed', 'Settle up'));
      expect(find.text('Cash only'), findsNothing);
      await app.press(_button('Pay $owed'));
      await app.settle(2000);
      expect(onCard('Faizan Ahmed', 'Settle up'), findsNothing);
      expect(onCard('Faizan Ahmed', 'Payments'), findsOne);
    });

    testWidgets('riders are paid what the shop owes, in cash or by UPI', (tester) async {
      final app = await counter(tester, path: Paths.shopRiders);
      final owed = Money(balanceOf(app.all, 'usr_kiran', LedgerKind.earning));
      await settle(app, 'Kiran Gowda', 'Pay only');
      await app.press(find.bySemanticsLabel('UPI'));
      await tester.tap(_button('Pay $owed'));
      await app.settle(2000);
      expect(balanceOf(app.all, 'usr_kiran', LedgerKind.earning), 0);
      expect(find.text('$owed paid'), findsOne);

      await app.press(onCard('Kiran Gowda', 'Payments'));
      await tester.tap(find.bySemanticsLabel('Pay'));
      await app.settle();
      // The latest payment is the first, and those of other weeks were by UPI as well.
      expect(find.text('Paid by UPI'), findsWidgets);
      expect(find.text('-$owed'), findsOne);
    });

    testWidgets('an answer that got lost is asked for again in the same words', (tester) async {
      final app = await counter(tester);
      final server = await app.connect();
      await app.go(Paths.shopRiders);
      server.faults['settleCash'] = [const AppFault.offline()];
      final all = Money(balanceOf(app.all, 'usr_faizan', LedgerKind.cash));
      await settle(app, 'Faizan Ahmed', 'Cash only');
      await tester.tap(_button('Collect $all'));
      await app.settle(2000);
      // The sheet waits for another try.
      expect(find.byType(MoneyField), findsOne);
      await tester.tap(_button('Collect $all'));
      await app.settle(2000);
      expect(find.byType(MoneyField), findsNothing);
      final sent = [...server.asked.where((c) => c.$1 == 'settleCash')];
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
      expect(balanceOf(app.all, 'usr_faizan', LedgerKind.cash), 0);
    });

    testWidgets('a rider at the counter is seen on their card', (tester) async {
      final app = await counter(tester, path: Paths.shopRiders);
      expect(find.text('On the way'), findsNWidgets(2));
      expect(find.text('Available'), findsOne);
      app
        ..as(_shop, 'assignRider', {'id': app.from(_lalitha).id, 'riderId': _rider})
        ..as(_rider, 'atCounter');
      await app.settle();
      // The card is longer now, and the news about the rider stands above the page.
      await tester.scrollUntilVisible(
        find.text('At the counter'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Available'), findsNothing);
    });

    testWidgets('shows what they carry and what went before', (tester) async {
      final app = await counter(tester, path: Paths.shopRiders);
      final order = app.from(_gurpreet);
      await app.press(find.bySemanticsLabel(RegExp('^Order for Gurpreet')));
      expect(app.path, Paths.shopOrder(order.id));
      await tester.tap(_round('Back'));
      await app.settle();
      await app.press(onCard('Faizan Ahmed', 'Payments'));
      final ledger = find.byType(LedgerPanel);
      Iterable<LedgerEntry> entries() => tester.widget<LedgerPanel>(ledger).entries;
      expect(entries(), isNotEmpty);
      expect(entries().every((e) => e.kind == LedgerKind.cash), isTrue);
      await tester.tap(find.bySemanticsLabel('Pay'));
      await app.settle();
      expect(entries(), isNotEmpty);
      expect(entries().every((e) => e.kind == LedgerKind.earning), isTrue);
      expect(entries().every((e) => e.userId == 'usr_faizan'), isTrue);
    });

    testWidgets('a pharmacy without riders says so', (tester) async {
      await counter(
        tester,
        path: Paths.shopRiders,
        prepare: (db) {
          for (final o in db.all(Col.orders).where((o) => o.status.isOpen).toList()) {
            db.remove(Col.orders, o.id);
          }
          for (final u in db.all(Col.users).where((u) => u.role == Role.rider).toList()) {
            db.remove(Col.users, u.id);
          }
        },
      );
      expect(find.text('No riders yet'), findsOne);
    });
  });

  group('more', () {
    testWidgets('leads everywhere', (tester) async {
      final app = await counter(tester, path: Paths.shopMore);
      for (final (title, path) in [
        ('Ravi Shenoy', Paths.profile),
        ('Prescriptions', Paths.shopPrescriptions),
        ('Prescription register', Paths.rxRegister),
        ('Riders', Paths.shopRiders),
        ('Cash drawer', DrawerScreen.path),
        ('Reports', Paths.shopReports),
        ('Categories', Paths.shopCategories),
        ('Notifications', Paths.notices),
        ('Settings', Paths.settings),
      ]) {
        await app.go(Paths.shopMore);
        await app.say(title);
        expect(app.path, path, reason: title);
      }
    });

    testWidgets('signs out', (tester) async {
      final app = await counter(tester, path: Paths.shopMore);
      await app.say('Sign out');
      await app.settle(3000);
      expect(app.backend.session.value, isNull);
      expect(app.path, Paths.signIn);
    });
  });

  group('worked out', () {
    /// A demo pharmacy without the app around it.
    ({Engine engine, DateTime now}) world() {
      final now = DateTime(2026, 6, 18, 11, 20);
      final demo = buildDemoWorld(now);
      return (engine: Engine(db: demo.db, vault: demo.vault, clock: () => now), now: now);
    }

    test('what to ask about, in words that tell two packs of one name apart', () {
      Product para(String id, String maker) => Product(
        id: id,
        name: 'Paracetamol 650',
        salt: 'Paracetamol',
        maker: maker,
        categoryId: 'fever',
        form: DosageForm.tablet,
        pack: 'Strip of 15 tablets',
        mrp: Money.of(30),
        price: Money.of(28),
        createdAt: DateTime(2026),
      );
      final both = [para('a', 'Cipla'), para('b', 'Micro Labs')];
      expect(
        cautionsFor(both).single.text,
        'Paracetamol 650 by Cipla and Paracetamol 650 by Micro Labs are in this basket. '
        'Ask whether both are meant.',
      );
      const asha = Patient(id: 'p', name: 'Asha Rao', relation: 'Self', allergies: ['Crocin']);
      final crocin = para('c', 'GSK').copyWith(name: 'Crocin 650');
      expect(cautionsFor([both.first], family: [asha]), isEmpty);
      final known = cautionsFor([both.first], family: [asha], catalogue: [...both, crocin]);
      expect(known.single.title, 'Asha is allergic to crocin');
      expect(known.single.text, 'Paracetamol 650 is in this basket. Ask who will take it.');
    });

    test('who should bring an order', () {
      final (:engine, now: _) = world();
      final db = engine.db;
      final order = db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
      final riders = [
        for (final u in db.all(Col.users).where((u) => u.role == Role.rider && u.isActive)) u,
      ];
      RiderBook book(AppUser u, {int jobs = 0}) =>
          (rider: u, cash: Money.zero, owed: Money.zero, carrying: List.filled(jobs, order));
      final busy = book(riders.first, jobs: 2), free = book(riders.last);
      expect(ridersFor(order, [busy, free], db.shop.at).first.rider.id, riders.last.id);
      // Somebody who said no is asked again only after the others.
      final passed = order.copyWith(declinedBy: [riders.last.id]);
      expect(ridersFor(passed, [busy, free], db.shop.at).first.rider.id, riders.first.id);
    });

    test('a morning is compared with a morning', () {
      final (:engine, :now) = world();
      final orders = engine.db.all(Col.orders).toList();
      final (:today, :before) = todayAgainstLastWeek(orders, now);
      final then = [
        for (final o in orders)
          if (dayOf(o.createdAt) == DateTime(2026, 6, 11) && o.isSale) o,
      ];
      expect(before.orders, then.where((o) => o.createdAt.isBefore(now.copyWith(day: 11))).length);
      expect(before.orders, lessThan(then.length));
      expect(today.orders, greaterThan(0));
      // Too few to say anything about a day.
      expect(changes(const Sales(Money(10000), 1), today).total, isNull);
      final change = changes(const Sales(Money(100000), 10), const Sales(Money(150000), 12));
      expect((change.total, change.orders), (0.5, 0.2));
      expect(change.basket, closeTo(0.25, 0.001));
    });

    test('an hour before a later slot it is time to pack', () {
      final (:engine, :now) = world();
      final order = engine.db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.accepted);
      Waiting at(DateTime when, Order o) => waitingAt(
        when,
        orders: [o],
        prescriptions: const [],
        riders: const [],
        find: (id) => engine.db.find(Col.products, id),
      );
      final later = order.copyWith(
        slot: () => DeliverySlot(
          kind: SlotKind.scheduled,
          start: now.add(const Duration(hours: 3)),
          end: now.add(const Duration(hours: 5)),
        ),
      );
      expect(at(now, order).pack, hasLength(1));
      expect(at(now, later).pack, isEmpty);
      expect(at(now.add(const Duration(hours: 2)), later).pack, hasLength(1));
    });
  });
}
