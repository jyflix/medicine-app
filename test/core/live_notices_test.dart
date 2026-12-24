import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/app/router.dart';
import 'package:pillion/core/state/settings.dart';
import 'package:pillion/features/ride/rider_home_screen.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

void main() {
  /// Lets the shop answer in the customer's newest support ticket, so a notice arrives.
  Notice answer(TestApp app, String words) {
    final me = app.me.id;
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
