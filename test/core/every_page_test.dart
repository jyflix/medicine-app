import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/features/admin/admin_paths.dart';
import 'package:pharmacy/features/common/on_paper.dart';
import 'package:pharmacy/features/counter/drawer_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Opens every page of every role and expects no errors: no overflow, no missing record, no
/// broken layout, and a clock and buttons of the phone that can be told from what is behind them.
/// Each role is one test, so `--plain-name rider` checks just that one.
void main() {
  const gone = 'no-such-id';

  /// What everybody can read, signed in or not.
  const toRead = [Paths.privacy, Paths.terms];

  /// One order in each state that the signed-in person can see, newest first.
  List<String> orders(TestApp app) {
    final seen = <(OrderStatus, OrderChannel)>{};
    final all = app.backend.db.all(Col.orders).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [
      for (final o in all)
        if (seen.add((o.status, o.channel))) o.id,
    ];
  }

  List<String> pages(TestApp app, Role role) {
    final db = app.backend.db;
    final me = app.me.id;
    String first<T extends Entity>(Col<T> col, [bool Function(T)? test]) =>
        db.all(col).firstWhere(test ?? (_) => true).id;
    Iterable<String> rx(bool Function(Prescription) test) {
      final seen = <RxStatus>{};
      return [
        for (final p in db.all(Col.prescriptions))
          if (test(p) && seen.add(p.status)) p.id,
      ];
    }

    final threads = [
      for (final t in db.all(Col.threads))
        if (t.members.contains(me)) t.id,
    ];
    final everyone = [
      Paths.notices,
      Paths.profile,
      Paths.password,
      Paths.settings,
      Paths.about,
      ...toRead,
      for (final id in [...threads.take(2), gone]) Paths.chat(id),
    ];
    List<String> shop() => [
      for (final id in [...rx((_) => true), gone]) Paths.shopPrescription(id),
      for (final id in [first(Col.products), gone]) ...[
        Paths.shopProduct(id),
        Paths.editProduct(id),
      ],
      Paths.newProduct,
      Paths.shopPrescriptions,
      Paths.shopCategories,
      Paths.shopRiders,
      Paths.shopReports,
      DrawerScreen.path,
      Paths.rxRegister,
    ];
    return switch (role) {
      Role.customer => [
        Paths.customerHome,
        Paths.customerOrders,
        Paths.customerCare,
        Paths.customerAccount,
        Paths.search,
        '${Paths.search}?q=paracetmol',
        '${Paths.search}?q=zzzzzz',
        Paths.favourites,
        Paths.offers,
        Paths.cart,
        Paths.checkout,
        for (final id in [first(Col.categories), gone]) Paths.category(id),
        for (final id in [first(Col.products), gone]) Paths.product(id),
        for (final id in [...orders(app), gone]) Paths.customerOrder(id),
        for (final id in [orders(app).first, gone]) Paths.orderPlaced(id),
        Paths.customerPrescriptions,
        Paths.newPrescription,
        for (final id in [...rx((p) => p.userId == me), gone]) ...[
          Paths.customerPrescription(id),
          startRemindersPath(id),
        ],
        Paths.reminders,
        Paths.newReminder,
        for (final id in [first(Col.reminders, (r) => r.userId == me), gone]) Paths.reminder(id),
        Paths.newRefill,
        for (final id in [first(Col.refills, (r) => r.userId == me), gone]) Paths.refill(id),
        Paths.customerWallet,
        Paths.addresses,
        Paths.newAddress,
        for (final id in [first(Col.addresses, (a) => a.userId == me), gone]) Paths.address(id),
        Paths.family,
        Paths.invite,
        Paths.help,
        ...everyone,
      ],
      Role.shopkeeper => [
        Paths.shopHome,
        Paths.shopOrders,
        Paths.shopCounter,
        Paths.shopStock,
        Paths.shopMore,
        for (final id in [...orders(app), gone]) Paths.shopOrder(id),
        ...shop(),
        ...everyone,
      ],
      Role.rider => [
        Paths.riderHome,
        Paths.riderTrips,
        Paths.riderEarnings,
        Paths.riderAccount,
        for (final id in [...orders(app), gone]) Paths.riderJob(id),
        ...everyone,
      ],
      Role.admin => [
        Paths.adminHome,
        Paths.adminOrders,
        Paths.adminPeople,
        Paths.adminMore,
        for (final id in [...orders(app), gone]) Paths.adminOrder(id),
        for (final r in Role.values) Paths.adminPerson(app.person(r).id),
        for (final u in db.all(Col.users).where((u) => !u.isActive)) Paths.adminPerson(u.id),
        Paths.adminPerson(gone),
        Paths.newStaff,
        Paths.adminCoupons,
        Paths.newCoupon,
        for (final id in [first(Col.coupons), gone]) Paths.coupon(id),
        Paths.adminPromos,
        Paths.adminSettings,
        Paths.adminBroadcast,
        Paths.adminReviews,
        Paths.adminAudit,
        AdminPaths.tickets,
        AdminPaths.wallets,
        AdminPaths.closedNews(DateTime(2026, 6, 26)),
        // Admins use the shop's own screens too.
        '${Paths.adminMore}/counter',
        '${Paths.adminMore}/stock',
        Paths.shopOrder(orders(app).first),
        ...shop(),
        ...everyone,
      ],
      Role.support => [
        Paths.supportHome,
        Paths.supportOrders,
        Paths.supportPeople,
        Paths.supportAccount,
        for (final t in db.all(Col.threads).where((t) => t.kind == ThreadKind.support))
          Paths.supportTicket(t.id),
        Paths.supportTicket(gone),
        for (final id in [...orders(app), gone]) Paths.supportOrder(id),
        for (final id in [app.person(Role.customer).id, gone]) Paths.supportPerson(id),
        ...everyone,
      ],
    };
  }

  /// Goes a little further down the page, so that all of it passes the clock and the buttons.
  /// False at its end.
  Future<bool> down(TestApp app) async {
    for (final element in find.byType(Scrollable).hitTestable().evaluate()) {
      final list = (element as StatefulElement).state as ScrollableState;
      if (list.widget.axis != Axis.vertical || element.size!.height < 300) continue;
      final at = list.position.pixels, end = list.position.maxScrollExtent;
      if (at >= end) return false;
      list.position.jumpTo(math.min(at + 137, end));
      await app.settle(300);
      return true;
    }
    return false;
  }

  /// Visits [paths] and returns what went wrong, one line for each page.
  Future<List<String>> visit(
    WidgetTester tester,
    TestApp app,
    Iterable<String> paths, {
    bool buttons = false,
  }) async {
    final faults = <String>[];
    var here = '';
    final before = FlutterError.onError;
    FlutterError.onError = (details) =>
        faults.add('$here: ${details.exceptionAsString().split('\n').take(2).join(' ')}');
    try {
      for (final path in paths) {
        here = path;
        app.router.go(path);
        await app.settle(500);
        if (app.path != path) faults.add('$path: ended up at ${app.path}');
        var step = 0;
        do {
          here = '$path, $step steps down';
          final hidden = (await hiddenClock(tester) * 100).round();
          if (hidden > 10) faults.add("$here: hides $hidden% of the phone's clock");
          if (!buttons) break;
          final busy = (await busyButtons(tester) * 100).round();
          if (busy > 0) faults.add("$here: $busy% of what is behind the phone's buttons is busy");
        } while (step++ < 6 && await down(app));
      }
    } finally {
      FlutterError.onError = before;
    }
    return faults.toSet().toList();
  }

  const looks = [
    (name: 'phone', size: phone, dark: false, text: 1.0, still: false, buttons: false),
    (
      name: 'small phone, large text, dark',
      size: Size(320, 640),
      dark: true,
      text: 2.0,
      still: true,
      buttons: true,
    ),
    (name: 'tablet', size: Size(834, 1112), dark: false, text: 1.0, still: true, buttons: true),
    (
      name: 'phone held sideways',
      size: Size(844, 390),
      dark: false,
      text: 1.0,
      still: true,
      buttons: false,
    ),
  ];

  for (final look in looks) {
    for (final role in Role.values) {
      testWidgets('${role.name}: every page on a ${look.name}', (tester) async {
        final app = await startApp(
          tester,
          role: role,
          size: look.size,
          dark: look.dark,
          text: look.text,
          lessMotion: look.still,
          buttons: look.buttons,
        );
        final faults = await visit(tester, app, pages(app, role), buttons: look.buttons);
        expect(faults, isEmpty, reason: faults.join('\n'));
      });
    }

    testWidgets('signed out: every page on a ${look.name}', (tester) async {
      final app = await startApp(
        tester,
        size: look.size,
        dark: look.dark,
        text: look.text,
        lessMotion: look.still,
        buttons: look.buttons,
        welcomed: false,
      );
      final faults = await visit(tester, app, [
        Paths.welcome,
        Paths.signIn,
        for (final role in Role.values) Paths.signInAs(role),
        Paths.signUp,
        ...toRead,
      ], buttons: look.buttons);
      expect(faults, isEmpty, reason: faults.join('\n'));
    });
  }

  // Signing out empties the store at once, while the last page is still leaving the screen.
  for (final role in Role.values) {
    testWidgets('${role.name}: can sign out from every page', (tester) async {
      final app = await startApp(tester, role: role);
      final faults = <String>{};
      var here = '';
      final before = FlutterError.onError;
      FlutterError.onError = (details) =>
          faults.add('$here: ${details.exceptionAsString().split('\n').take(2).join(' ')}');
      try {
        for (final path in pages(app, role)) {
          here = path;
          app.router.go(path);
          await app.settle(250);
          await app.backend.signOut();
          // Long enough for it to be gone: nobody signs in again faster than that.
          await app.settle(900);
          final next = toRead.contains(path) ? path : Paths.signIn;
          if (app.path != next) faults.add('$path: ended up at ${app.path}');
          await app.backend.signIn(demoLogins[role]!, demoPassword);
        }
      } finally {
        FlutterError.onError = before;
      }
      expect(faults, isEmpty, reason: faults.join('\n'));
    });
  }

  for (final role in Role.values) {
    testWidgets('${role.name}: everything can be tapped and is named', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await startApp(tester, role: role, lessMotion: true);
      final faults = <String>[];
      for (final path in pages(app, role)) {
        app.router.go(path);
        await app.settle(400);
        for (final (what, guideline) in [
          ('too small to tap', androidTapTargetGuideline),
          ('has no name', labeledTapTargetGuideline),
        ]) {
          final result = await guideline.evaluate(tester);
          if (!result.passed) {
            faults.add('$path: something $what: ${result.reason?.split('\n').first}');
          }
        }
        // A text field without a node of its own takes in the whole form around it.
        for (final field in find.byType(EditableText).evaluate()) {
          final where = find.byWidget(field.widget);
          final node = tester.getSemantics(where);
          final (seen, heard) = (tester.getSize(where), node.rect.size);
          // One that has scrolled away has no node, and the page answers for it.
          final isField = node.getSemanticsData().flagsCollection.isTextField;
          if (isField && heard.height > seen.height + 140) {
            faults.add('$path: a field of $seen is $heard for a screen reader');
          }
        }
      }
      semantics.dispose();
      expect(faults, isEmpty, reason: faults.join('\n'));
    });
  }
}
