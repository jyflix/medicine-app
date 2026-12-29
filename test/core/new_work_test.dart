import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/new_work.dart';
import 'package:pharmacy/app/router.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/counter/widgets/order_card.dart';
import 'package:pharmacy/features/ride/widgets/offer_card.dart';
import 'package:pharmacy/features/staff/ring_row.dart';
import 'package:pharmacy/features/stock/counter_screen.dart';
import 'package:pharmacy/features/stock/send_home_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _shop = 'usr_ravi', _ananya = 'usr_ananya';

extension on TestApp {
  Order order(String id) => all.get(Col.orders, id);

  /// A customer orders something that needs no prescription. Returns the order's id.
  String ordered() {
    final now = container.read(clockProvider)();
    final product = all.all(Col.products).firstWhere((p) => !p.needsRx && p.active && p.stock > 20);
    final draft = OrderDraft(
      items: [CartItem(productId: product.id, qty: 1)],
      addressId: 'adr_home',
      slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
      payMethod: PayMethod.cash,
    );
    return Order.fromJson(asJson(as(_ananya, 'placeOrder', draft.toJson()))).id;
  }

  void phoneIs({required bool inUse}) {
    final steps = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    for (final s in inUse ? [...steps.reversed.skip(1), AppLifecycleState.resumed] : steps) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  /// Lets time go by without anybody touching the phone.
  Future<void> wait(Duration time) async {
    for (var s = 0; s < time.inSeconds; s++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }
}

void main() {
  final card = find.byType(OrderCard).hitTestable();

  group('the bell', () {
    testWidgets('rings for a new order until somebody touches the phone', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      app.ordered();
      await app.settle(600);
      expect(app.bell.rings, 1);
      await app.wait(const Duration(seconds: 41));
      expect(app.bell.rings, 3);
      await tester.tapAt(const Offset(200, 600));
      await app.wait(const Duration(seconds: 41));
      expect(app.bell.rings, 3);
    });

    testWidgets('gives up when nobody comes for five minutes', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      app.ordered();
      await app.wait(const Duration(minutes: 7));
      expect(app.bell.rings, 16);
    });

    testWidgets('is quiet once somebody else has said yes', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final id = app.ordered();
      await app.settle(600);
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.wait(const Duration(seconds: 41));
      expect(app.bell.rings, 1);
      expect(card, findsNothing);
    });

    testWidgets('leaves customers alone', (tester) async {
      final app = await startApp(tester, role: Role.customer);
      final id = app.ordered();
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.wait(const Duration(seconds: 41));
      expect(app.bell.rings, 0);
      app.phoneIs(inUse: false);
      app.as(_shop, 'cancelOrder', {'id': id, 'reason': 'Out of stock'});
      await app.settle(200);
      expect(app.alerts.shown, isNotEmpty);
      expect(app.alerts.rung, isEmpty);
      app.phoneIs(inUse: true);
    });

    testWidgets('can be switched off', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      expect(app.bell.awake, isTrue);
      app.container.read(settingsProvider.notifier).change((s) => s.copyWith(ringForWork: false));
      app.ordered();
      await app.settle(900);
      expect(app.bell.awake, isFalse);
      expect(app.bell.rings, 0);
      expect(card, findsOneWidget, reason: 'It is still there to be seen');
      app.phoneIs(inUse: false);
      app.ordered();
      await app.settle(200);
      expect(app.alerts.shown, hasLength(1));
      expect(app.alerts.rung, isEmpty);
      app.phoneIs(inUse: true);
    });

    testWidgets('is the phone\'s own while the app is out of sight', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      app.phoneIs(inUse: false);
      final id = app.ordered();
      await app.wait(const Duration(seconds: 41));
      expect(app.bell.rings, 0);
      final about = app.alerts.rung.map((n) => n.route);
      expect(about, List.filled(3, Paths.shopOrder(id)));
      app.phoneIs(inUse: true);
      await app.wait(const Duration(seconds: 41));
      expect(app.alerts.rung, hasLength(3), reason: 'Somebody has the phone in their hand');
      expect(app.bell.rings, 0);

      app.as(_shop, 'acceptOrder', {'id': id});
      await app.settle(200);
      expect(app.alerts.settled, contains(app.alerts.rung.first.id));
    });

    testWidgets('calls a rider when an offer comes, and once more before it goes', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderTrips);
      final id = app.ordered();
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.wait(const Duration(seconds: 39));
      expect(app.bell.rings, 1);
      await app.wait(const Duration(seconds: 3));
      expect(app.bell.rings, 2);
      await app.wait(const Duration(seconds: 60));
      expect(app.bell.rings, 2);
    });

    testWidgets('calls a rider to a job that the shop gave them', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderTrips);
      final id = app.ordered();
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.wait(const Duration(seconds: 61));
      await tester.tapAt(const Offset(200, 600));
      final before = app.bell.rings;
      app.as(_shop, 'assignRider', {'id': id, 'riderId': app.me.id});
      await app.settle(600);
      expect(app.bell.rings, before + 1);
      expect(find.textContaining('The shop gave you'), findsOneWidget);
    });
  });

  group('the phone stays awake', () {
    testWidgets('in an open shop, until it closes', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        now: DateTime(2026, 6, 18, 21, 58),
        prepare: (db) {
          final shop = db.get(Col.settings, 'shop');
          db.put(Col.settings, shop.copyWith(opensAt: 8 * 60, closesAt: 22 * 60));
        },
      );
      expect(app.bell.awake, isTrue);
      await app.wait(const Duration(minutes: 3));
      expect(app.bell.awake, isFalse);
    });

    testWidgets('for a rider who is online, and for nobody who signed out', (tester) async {
      final app = await startApp(tester, role: Role.rider);
      expect(app.bell.awake, isTrue);
      await app.backend.signOut();
      await app.settle();
      expect(app.bell.awake, isFalse);
    });

    testWidgets('but not for a customer', (tester) async {
      final app = await startApp(tester, role: Role.customer);
      expect(app.bell.awake, isFalse);
    });
  });

  group('the card', () {
    testWidgets('drops in on every tab, and its button says yes', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final id = app.ordered();
      await app.settle(900);
      expect(find.text('View'), findsNothing, reason: 'The card says it all');
      expect(card, findsOneWidget);
      expect(tester.getTopLeft(card).dy, lessThan(80));
      await app.wait(const Duration(seconds: 30));
      expect(card, findsOneWidget, reason: 'It stays');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Accept'));
      await app.settle();
      expect(card, findsNothing);
      await app.wait(const Duration(seconds: 7));
      expect(app.order(id).status, OrderStatus.accepted);
    });

    testWidgets('comes back when the yes is taken back', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final id = app.ordered();
      await app.settle(900);
      await tester.tap(find.widgetWithText(CapsuleButton, 'Accept'));
      await app.settle(900);
      await tester.tap(find.text('Undo'));
      await app.settle(900);
      expect(card, findsOneWidget);
      expect(app.order(id).status, OrderStatus.placed);
    });

    testWidgets('goes away when it is pushed up, and only then', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      app.ordered();
      await app.settle(900);
      await tester.drag(card, const Offset(0, -30));
      await app.settle(900);
      expect(card, findsOneWidget, reason: 'That was not far enough');
      await tester.drag(card, const Offset(0, -120));
      await app.settle(900);
      expect(card, findsNothing);
      expect(
        app.container.read(unreadNoticesProvider),
        greaterThan(0),
        reason: 'The order still waits',
      );
      await app.go(Paths.shopCounter);
      expect(card, findsNothing);
    });

    testWidgets('has the others behind it, and leads to all of them', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final first = app.ordered();
      await app.settle(900);
      app.ordered();
      await app.settle(900);
      expect(tester.widget<OrderCard>(card).order.id, first, reason: 'It waits longer');
      await tester.tap(find.text('1 more waiting'));
      await app.settle();
      expect(app.path, Paths.shopOrders);
      await app.go(Paths.shopStock);
      expect(card, findsNothing, reason: 'Whoever was in the list has seen them');
    });

    testWidgets('takes no tap that was meant for the page', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final spot = tester.getCenter(find.bySemanticsLabel('Add a product'));
      app.ordered();
      await app.settle(300);
      expect(tester.getRect(find.byType(OrderCard)).contains(spot), isTrue);
      await tester.tapAt(spot);
      await app.settle(900);
      expect(app.path, Paths.newProduct);
    });

    testWidgets('takes a double tap for one yes', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final first = app.ordered();
      await app.settle(900);
      final second = app.ordered();
      await app.settle(900);
      final yes = tester.getCenter(find.widgetWithText(CapsuleButton, 'Accept'));
      await tester.tapAt(yes);
      await app.settle(200);
      await tester.tapAt(yes);
      await app.wait(const Duration(seconds: 7));
      expect(app.order(first).status, OrderStatus.accepted);
      expect(app.order(second).status, OrderStatus.placed);
      await tester.tap(find.widgetWithText(CapsuleButton, 'Accept'));
      await app.wait(const Duration(seconds: 7));
      expect(app.order(second).status, OrderStatus.accepted);
    });

    testWidgets('has its yes sent before somebody signs out', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final id = app.ordered();
      await app.settle(900);
      await tester.tap(find.widgetWithText(CapsuleButton, 'Accept'));
      await app.settle(900);
      expect(app.order(id).status, OrderStatus.placed, reason: 'It can still be taken back');
      await app.go(Paths.shopMore);
      final out = find.text('Sign out');
      await tester.scrollUntilVisible(out, 200, scrollable: find.byType(Scrollable).last);
      // Not only in sight, but above the bar with the tabs.
      Scrollable.ensureVisible(tester.element(out), alignment: 0.5).ignore();
      await app.settle(300);
      await tester.tap(out);
      await app.settle(2500);
      expect(app.path, Paths.signIn);
      expect(app.order(id).status, OrderStatus.accepted);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('stays out of the list of orders', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopOrders);
      final before = card.evaluate().length, id = app.ordered();
      await app.settle(900);
      expect(app.bell.rings, 1);
      expect(find.text('View'), findsNothing);
      expect(find.byType(OrderCard), findsNWidgets(before + 1));
      expect(
        find.byWidgetPredicate((w) => w is OrderCard && w.order.id == id),
        findsOneWidget,
        reason: 'Only the one in the list',
      );
    });

    testWidgets('waits while another page is open or somebody types', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      await app.push(Paths.settings);
      app.ordered();
      await app.settle(900);
      expect(card, findsNothing);
      expect(find.text('View'), findsOneWidget);
      app.router.pop();
      await app.settle(900);
      expect(card, findsOneWidget);

      tester.view.viewInsets = FakeViewPadding(bottom: 300 * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await app.settle(900);
      expect(card, findsNothing);
      tester.view.resetViewInsets();
      await app.settle(900);
      expect(card, findsOneWidget);
    });

    testWidgets('makes room for a message', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      app
        ..ordered()
        ..ordered();
      await app.settle(900);
      final top = tester.getTopLeft(card).dy;
      await tester.tap(find.widgetWithText(CapsuleButton, 'Accept'));
      await app.settle(900);
      expect(card, findsOneWidget, reason: 'The next one is there at once');
      final message = tester.getRect(find.textContaining('accepted'));
      expect(tester.getTopLeft(card).dy, greaterThan(message.bottom));
      await app.wait(const Duration(seconds: 8));
      expect(tester.getTopLeft(card).dy, moreOrLessEquals(top, epsilon: 1));
    });

    testWidgets('lies below a rider who stands at the counter', (tester) async {
      const rider = 'usr_santhosh';
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
      final bag = app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
      app
        ..as(rider, 'setOnline', {'online': true})
        ..as(_shop, 'assignRider', {'id': bag.id, 'riderId': rider})
        ..as(rider, 'atCounter')
        ..ordered();
      await app.settle(1500);
      final here = find.bySemanticsLabel(RegExp('is here for ${bag.number}'));
      expect(tester.getTopLeft(card).dy, greaterThan(tester.getBottomLeft(here).dy));
      expect(app.bell.rings, 1);
      await tester.tap(here);
      await app.settle();
      expect(app.path, Paths.shopOrder(bag.id));
      expect(here, findsNothing, reason: 'His page tells it');
      await app.wait(const Duration(seconds: 41));
      expect(app.bell.rings, 1, reason: 'Somebody has touched the phone');
    });

    testWidgets('shows a prescription that came without an order', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopOrders);
      final photo = app.all.all(Col.prescriptions).firstWhere((rx) => rx.photos.isNotEmpty).photos;
      app.as(_ananya, 'addPrescription', {'patientName': 'Kavya', 'photos': photo});
      await app.settle(900);
      expect(app.bell.rings, 1);
      expect(find.text('Kavya'), findsOneWidget);
      await tester.tap(find.text('New prescription'));
      await app.settle();
      expect(app.path, startsWith(Paths.shopPrescription('')));
    });

    testWidgets('of an offer is taken where it lands', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderTrips);
      await app.settle(2000);
      final offer = find.byType(OfferCard).hitTestable();
      expect(offer, findsNothing, reason: 'Those from before are in the list');
      final id = app.ordered();
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.settle(900);
      expect(offer, findsOneWidget);
      expect(find.text('View'), findsNothing);
      final track = tester.getRect(find.byType(SwipeToConfirm).hitTestable());
      await tester.dragFrom(track.centerLeft + const Offset(36, 0), Offset(track.width, 0));
      await app.settle(2500);
      expect(app.order(id).rider?.id, app.me.id);
      expect(offer, findsNothing);
    });
  });

  testWidgets('its button stays large enough on a phone on its side, also with large letters', (
    tester,
  ) async {
    final app = await startApp(
      tester,
      role: Role.shopkeeper,
      path: Paths.shopStock,
      size: const Size(640, 320),
      text: 2,
    );
    app.ordered();
    await app.settle(1800);
    final accept = find.descendant(of: card, matching: find.byType(CapsuleButton));
    expect(tester.getRect(accept).height, greaterThan(44));
  });

  group('over a tab', () {
    /// Words on the screen that a finger could reach, so that nothing lies over them.
    Finder says(String words) => find.textContaining(words).hitTestable();

    testWidgets('a page of its own gets the words, every time the bell rings', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter);
      openSendHome(tester.element(find.byType(CounterScreen)));
      await app.settle();
      final id = app.ordered();
      await app.settle(900);
      expect(app.bell.rings, 1);
      expect(card, findsNothing);
      expect(says(app.order(id).number), findsOneWidget);
      await app.wait(const Duration(seconds: 10));
      expect(says(app.order(id).number), findsNothing, reason: 'It does not stay in the way');
      await app.wait(const Duration(seconds: 11));
      expect(app.bell.rings, 2);
      expect(says(app.order(id).number), findsOneWidget);
      await tester.tap(says('View'));
      await app.settle();
      expect(app.path, Paths.shopOrder(id));
    });

    for (final path in [Paths.riderEarnings, Paths.riderHome]) {
      testWidgets('a sheet on $path gets the words of an offer', (tester) async {
        final app = await startApp(tester, role: Role.rider, path: path);
        showAppSheet<void>(rootKey.currentContext!, builder: (_) => const Text('A sheet')).ignore();
        await app.settle(900);
        final id = app.ordered();
        app.as(_shop, 'acceptOrder', {'id': id});
        await app.settle(900);
        expect(app.bell.rings, 1);
        expect(find.byType(OfferCard).hitTestable(), findsNothing);
        await tester.tap(says('View'));
        await app.settle();
        expect(find.text('A sheet'), findsNothing);
        expect(app.path, Paths.riderHome);
        expect(find.byType(OfferCard).hitTestable(), findsWidgets);
      });
    }

    testWidgets('a rider who waits for offers is called twice as well', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
      final id = app.ordered();
      app.as(_shop, 'acceptOrder', {'id': id});
      await app.wait(const Duration(seconds: 42));
      expect(app.bell.rings, 2);
      expect(find.text('View'), findsNothing, reason: 'The list says it');
    });
  });

  group('the switch', () {
    Future<void> showRow(TestApp app) async {
      final pages = app.router.routerDelegate.navigatorKey.currentState!;
      pages
          .push(
            MaterialPageRoute<void>(
              builder: (_) => Consumer(
                builder: (_, ref, _) => AppPage(
                  title: 'More',
                  children: [
                    PanelGroup(children: [if (RingRow.isUseful(ref)) const RingRow()]),
                  ],
                ),
              ),
            ),
          )
          .ignore();
      await app.settle();
    }

    testWidgets('rings when it goes on, and whenever somebody tries it', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper);
      await showRow(app);
      await tester.tap(find.text('Test sound'));
      await app.settle();
      expect(app.bell.rings, 1);
      await tester.tap(find.text('New order alerts'));
      await app.settle();
      expect(app.container.read(settingsProvider).ringForWork, isFalse);
      expect(find.text('Test sound'), findsNothing);
      expect(app.bell.rings, 1);
      await tester.tap(find.text('New order alerts'));
      await app.settle();
      expect(app.bell.rings, 2);
      expect(find.textContaining('Your phone is silent'), findsNothing);
    });

    testWidgets('says so when the phone is silent', (tester) async {
      final app = await startApp(
        tester,
        role: Role.rider,
        dark: true,
        text: 2,
        size: const Size(320, 640),
      );
      app.bell.heard = false;
      await showRow(app);
      expect(find.text('New order alerts'), findsOneWidget);
      await tester.tap(find.text('Test sound'));
      await app.settle(700);
      expect(find.textContaining('Your phone is silent'), findsOneWidget);
    });

    testWidgets('is for the owner only while nobody else stands at the counter', (tester) async {
      final app = await startApp(tester, role: Role.admin);
      await showRow(app);
      expect(find.byType(RingRow), findsNothing);
      expect(app.bell.awake, isFalse);
      app.as(app.me.id, 'setUserStatus', {'id': _shop, 'status': 'blocked'});
      for (final u
          in app.all.all(Col.users).where((u) => u.role == Role.shopkeeper && u.isActive)) {
        app.as(app.me.id, 'setUserStatus', {'id': u.id, 'status': 'blocked'});
      }
      await app.settle();
      expect(find.byType(RingRow), findsOneWidget);
      expect(app.bell.awake, isTrue);
      app.ordered();
      await app.settle(600);
      expect(app.bell.rings, 1);
    });
  });

  test('the phone is asked over its channel, and may have none', () async {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    final asked = <(String, Object?)>[];
    const bell = PhoneBell();
    expect(await bell.ring(), isFalse);
    await bell.stayAwake(true);
    messenger.setMockMethodCallHandler(PhoneBell.channel, (call) async {
      asked.add((call.method, call.arguments));
      return call.method == 'ring' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(PhoneBell.channel, null));
    expect(await bell.ring(), isTrue);
    await bell.stayAwake(false);
    expect(asked, [('ring', null), ('stayAwake', false)]);
    messenger.setMockMethodCallHandler(
      PhoneBell.channel,
      (call) => throw PlatformException(code: 'broken'),
    );
    expect(await bell.ring(), isFalse);
  });

  test('five minutes are a few rings', () {
    expect(WorkBell.patience.inSeconds ~/ WorkBell.pause.inSeconds, 15);
  });
}
