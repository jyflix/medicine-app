import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/router.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/common/leave_guard.dart';
import 'package:pharmacy/features/ride/rider_home_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

void main() {
  /// Lets the shop answer in the customer's newest support ticket, so a notice arrives.
  Notice answer(TestApp app, String words, {String? to}) {
    final me = to ?? app.me.id;
    final ticket = app.as(me, 'openTicket', {
      'topic': 'Something else',
      'subject': 'A question',
      'text': 'Are you open on Sunday?',
    });
    final id = app.all.all(Col.threads).lastWhere((t) => t.customerId == me).id;
    expect(ticket, isNotNull);
    app.as(app.person(Role.support).id, 'sendMessage', {'id': id, 'text': words});
    return app.all.all(Col.notices).lastWhere((n) => n.userId == me && n.kind == NoticeKind.chat);
  }

  void phoneIs(WidgetTester tester, {required bool inUse}) {
    final steps = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    for (final s in inUse ? [...steps.reversed.skip(1), AppLifecycleState.resumed] : steps) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  testWidgets('news drops in as a toast, and tapping it goes there', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    final notice = answer(app, 'Yes, from eight.');
    await app.settle(600);
    expect(app.alerts.shown, isEmpty);
    await tester.tap(find.text('View'));
    await app.settle();
    expect(app.path, notice.route);
    expect(app.all.get(Col.notices, notice.id).read, isTrue);
  });

  testWidgets('news leaves when the page it is about comes up', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    final notice = answer(app, 'Yes, from eight.');
    await app.settle(600);
    expect(find.text('View'), findsOneWidget);
    await app.push(Paths.settings);
    expect(find.text('View'), findsOneWidget, reason: 'This page is about something else');
    expect(app.all.get(Col.notices, notice.id).read, isFalse);
    await app.push(notice.route);
    await app.settle(600);
    expect(find.text('View'), findsNothing);
    expect(app.all.get(Col.notices, notice.id).read, isTrue);
  });

  group('the next person is not told', () {
    /// The customer, about to tap "Switch to Shopkeeper".
    Future<(TestApp, Finder)> leaving(WidgetTester tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.customerAccount);
      final button = find.bySemanticsLabel('Switch to Shopkeeper');
      await tester.ensureVisible(button);
      await app.settle();
      return (app, button);
    }

    testWidgets('news that was still waiting for its turn', (tester) async {
      final (app, button) = await leaving(tester);
      answer(app, 'Yes, from eight.');
      await app.settle(600);
      answer(app, 'And until ten.');
      await app.settle(600);
      expect(find.text('View'), findsOneWidget);
      await tester.tap(button);
      await app.settle(3000);
      expect(app.me.role, Role.shopkeeper);
      expect(find.text('View'), findsNothing);
    });

    for (final ms in const [0, 100, 200, 300, 400]) {
      testWidgets('news that came $ms ms after they left', (tester) async {
        final (app, button) = await leaving(tester);
        final customer = app.me.id;
        await tester.tap(button);
        for (var t = 0; t < ms; t += 20) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        answer(app, 'Yes, from eight.', to: customer);
        await app.settle(1500);
        expect(app.me.role, Role.shopkeeper);
        expect(find.text('View'), findsNothing);
      });
    }
  });

  testWidgets('what comes in about the page on show is read at once', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    final first = answer(app, 'Yes, from eight.');
    await app.push(first.route);
    await app.settle(600);
    final id = first.route.split('/').last;
    app.as(app.person(Role.support).id, 'sendMessage', {'id': id, 'text': 'Until ten.'});
    await app.settle(600);
    final about = app.all.all(Col.notices).where((n) => n.route == first.route);
    expect(about, isNotEmpty);
    expect(about.where((n) => !n.read), isEmpty);
    expect(find.text('View'), findsNothing);
  });

  testWidgets('a message to everybody is only read in the notifications', (tester) async {
    final app = await startApp(tester, role: Role.rider);
    app.as(app.person(Role.admin).id, 'broadcast', {
      'title': 'Rain until six',
      'body': 'Ride safely.',
      'roles': [Role.rider.name],
      'route': Paths.riderEarnings,
    });
    await app.go(Paths.riderEarnings);
    await app.settle(600);
    final notice = app.all.all(Col.notices).lastWhere((n) => n.title == 'Rain until six');
    expect(notice.read, isFalse);
  });

  testWidgets('news about a tab goes to the tab, also from a page on top of it', (tester) async {
    final app = await startApp(tester, role: Role.rider);
    await app.go(Paths.settings);
    expect(app.path, Paths.settings);
    app.as(app.person(Role.admin).id, 'broadcast', {
      'title': 'Rain until six',
      'body': 'Ride safely.',
      'roles': [Role.rider.name],
      'route': Paths.riderEarnings,
    });
    await app.settle(600);
    await tester.tap(find.text('View'));
    await app.settle();
    expect(app.path, Paths.riderEarnings);
    expect(tester.takeException(), isNull);
    // The tabs work, so nothing was stacked on top of them.
    final router = app.container.read(routerProvider);
    expect(router.canPop(), isFalse);
    router.go(Paths.riderHome);
    await app.settle();
    expect(app.path, Paths.riderHome);
    expect(find.byType(RiderHomeScreen), findsOneWidget);
  });

  group('news that leads to a tab', () {
    /// Lets the shop tell every rider something about their earnings.
    Future<TestApp> told(WidgetTester tester, {required WidgetBuilder over}) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderAccount);
      showAppSheet<void>(rootKey.currentContext!, title: 'A sheet', builder: over).ignore();
      await app.settle(900);
      app.as(app.person(Role.admin).id, 'broadcast', {
        'title': 'Rain until six',
        'body': 'Ride safely.',
        'roles': [Role.rider.name],
        'route': Paths.riderEarnings,
      });
      await app.settle(900);
      return app;
    }

    testWidgets('closes a sheet that lies over it', (tester) async {
      final app = await told(tester, over: (_) => const Text('Nothing to lose'));
      await tester.tap(find.text('View'));
      await app.settle();
      expect(app.path, Paths.riderEarnings);
      expect(find.text('Nothing to lose'), findsNothing);
    });

    testWidgets('lets a form with unsaved changes ask first', (tester) async {
      final app = await told(
        tester,
        over: (_) => LeaveGuard(fields: const [], dirty: () => true, child: const Text('A form')),
      );
      await tester.tap(find.text('View'));
      await app.settle();
      expect(app.path, Paths.riderAccount);
      await tester.tap(find.text('Keep editing'));
      await app.settle();
      expect(find.text('A form'), findsOneWidget);
      expect(app.path, Paths.riderAccount);

      app.alerts.onOpen!(Paths.riderEarnings);
      await app.settle();
      await tester.tap(find.text('Leave'));
      await app.settle();
      expect(find.text('A form'), findsNothing);
      expect(app.path, Paths.riderEarnings);
    });
  });

  group('news of an order', () {
    /// An order of the customer that the shop has not said yes to.
    String placed(TestApp app) {
      final now = app.container.read(clockProvider)();
      final product = app.all
          .all(Col.products)
          .firstWhere((p) => !p.needsRx && p.active && p.stock > 20);
      final draft = OrderDraft(
        items: [CartItem(productId: product.id, qty: 1)],
        addressId: 'adr_home',
        slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
        payMethod: PayMethod.cash,
      );
      return Order.fromJson(asJson(app.as(app.me.id, 'placeOrder', draft.toJson()))).id;
    }

    testWidgets('feels the way the order goes', (tester) async {
      final felt = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final app = await startApp(tester, role: Role.customer, path: Paths.customerAccount);
      final id = placed(app), shop = app.person(Role.shopkeeper).id;
      felt.clear();
      app.as(shop, 'acceptOrder', {'id': id});
      await app.settle(600);
      expect(felt, ['HapticFeedbackType.mediumImpact']);
      expect(find.text('View'), findsOneWidget);
      felt.clear();
      app.as(shop, 'cancelOrder', {'id': id, 'reason': 'Out of stock'});
      await app.settle(600);
      expect(felt, ['HapticFeedbackType.errorNotification']);
    });

    testWidgets('needs no toast above the list of orders', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.customerOrders);
      final id = placed(app);
      app.as(app.person(Role.shopkeeper).id, 'acceptOrder', {'id': id});
      await app.settle(600);
      expect(find.text('View'), findsNothing);
      expect(
        app.all.all(Col.notices).any((n) => n.route == Paths.customerOrder(id) && !n.read),
        isTrue,
      );
    });
  });

  testWidgets('each answer in a conversation is news, read or not', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    phoneIs(tester, inUse: false);
    final first = answer(app, 'Yes, from eight.');
    await tester.pump(const Duration(seconds: 1));
    final id = first.route.split('/').last;
    app.as(app.person(Role.support).id, 'sendMessage', {'id': id, 'text': 'Until ten.'});
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      [
        for (final n in app.alerts.shown)
          if (n.route == first.route) n.body,
      ],
      ['Yes, from eight.', 'Until ten.'],
    );
    phoneIs(tester, inUse: true);
  });

  testWidgets('out of sight, the phone tells it instead', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    phoneIs(tester, inUse: false);
    final notice = answer(app, 'Yes, from eight.');
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.alerts.shown.map((n) => n.id), contains(notice.id));
    phoneIs(tester, inUse: true);
    await app.settle(600);
    expect(find.text('View'), findsNothing);

    app.alerts.onOpen!(notice.route);
    await app.settle();
    expect(app.path, notice.route);
  });

  testWidgets('the phone holds the reminders of whoever is signed in', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    expect(app.alerts.planned, isNotEmpty);
    expect(app.alerts.planned.first.title, startsWith('Time for '));

    app.container.read(settingsProvider.notifier).change((s) => s.copyWith(privateAlerts: true));
    await app.settle(200);
    expect(app.alerts.planned.first.title, startsWith('Time for your medicine'));

    await app.backend.signOut();
    await app.settle(200);
    expect(app.alerts.planned, isEmpty);
  });
}
