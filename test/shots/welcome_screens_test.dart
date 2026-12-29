import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/common/tick_mark.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

const _small = Size(320, 640);
const _tablet = Size(834, 1112);

/// The app of one pharmacy, as it comes from a store.
final _own = Edition(
  forStore: true,
  server: 'https://shop.example.com',
  serverName: 'Asha Medicals',
  supportPage: 'https://example.com/help',
);

/// Every screen before the shop itself, and the ones about you and your phone.
void main() {
  setUpAll(loadFonts);

  Future<void> scrollToEnd(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -4000));
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The sign-in page of the pharmacy that the app belongs to, or that person's home there who works
  /// or buys in it as [role].
  Future<TestApp> atTheirOwn(
    WidgetTester tester, {
    Role? role,
    bool dark = false,
    double text = 1,
    Size size = phone,
  }) async {
    final app = await startApp(
      tester,
      path: Paths.signIn,
      dark: dark,
      text: text,
      size: size,
      edition: _own,
    );
    app.container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(server: _own.server, serverName: _own.serverName));
    await app.connectTo(PharmacyServer.new, role);
    return app;
  }

  /// Fills in the page for a new account, all but the tick at its end, and tries to send it.
  Future<void> forgetTheTick(WidgetTester tester, TestApp app) async {
    await app.go(Paths.signUp);
    for (final (i, words) in ['Meera Pillai', '55501 12345', 'three blue boats'].indexed) {
      await tester.enterText(find.byType(EditableText).at(i), words);
    }
    await app.settle();
    await tester.tap(find.widgetWithText(CapsuleButton, 'Create account'));
    await app.settle();
  }

  /// Signs up as a rider and waits for the admin.
  Future<TestApp> waiting(
    WidgetTester tester, {
    bool dark = false,
    double text = 1,
    Size size = phone,
  }) async {
    final app = await startApp(tester, dark: dark, text: text, size: size);
    await app.backend.signUp(
      const SignUp(
        name: 'Imran Sheikh',
        phone: '55500 00099',
        password: 'three blue boats',
        role: Role.rider,
        plate: 'KA 05 MX 4821',
        licenceNo: 'KA0520190012345',
      ),
    );
    await app.settle();
    return app;
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';

    testWidgets('the tour, $look', (tester) async {
      final app = await startApp(tester, welcomed: false, dark: dark);
      await shot(tester, 'welcome_tour_0_$look');
      for (final page in [1, 2]) {
        await tester.tap(find.text('Next').last);
        await app.settle(2600);
        await shot(tester, 'welcome_tour_${page}_$look');
      }
    });

    testWidgets('the roles of the demo, $look', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, dark: dark);
      await app.settle();
      await shot(tester, 'welcome_roles_$look');
      for (final role in Role.values) {
        await app.go(Paths.signInAs(role));
        await shot(tester, 'welcome_role_${role.name}_$look');
        await app.go(Paths.signIn);
      }
      await app.go(Paths.signInAs(Role.rider));
      await tester.enterText(find.byType(EditableText), '98765');
      await tester.tap(find.text('Continue'));
      await app.settle();
      await shot(tester, 'welcome_role_wrong_$look');
    });

    testWidgets('an account that was deleted, $look', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, dark: dark);
      app.as(app.person(Role.support).id, 'deleteAccount', {'password': demoPassword});
      await tester.tap(find.text('Support'));
      await app.settle();
      await shot(tester, 'welcome_role_deleted_$look');
    });

    testWidgets('signing up, $look', (tester) async {
      final app = await startApp(tester, path: Paths.signUp, dark: dark);
      await shot(tester, 'welcome_sign_up_$look');
      await tester.tap(find.text('Rider').last, warnIfMissed: false);
      await app.settle();
      await shot(tester, 'welcome_sign_up_rider_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_sign_up_rider_end_$look');
    });

    testWidgets('waiting and blocked, $look', (tester) async {
      final app = await waiting(tester, dark: dark);
      await shot(tester, 'welcome_waiting_$look');
      app.as(app.person(Role.admin).id, 'setUserStatus', {'id': app.me.id, 'status': 'blocked'});
      await app.settle();
      await shot(tester, 'welcome_blocked_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_blocked_end_$look');
    });

    testWidgets('a new account without the tick, $look', (tester) async {
      final app = await startApp(tester, dark: dark);
      await forgetTheTick(tester, app);
      await shot(tester, 'welcome_sign_up_no_tick_$look');
      await tester.tap(find.byType(TickMark));
      await app.settle();
      await shot(tester, 'welcome_sign_up_tick_$look');
    });

    testWidgets('the app of one pharmacy, $look', (tester) async {
      final app = await atTheirOwn(tester, dark: dark);
      await shot(tester, 'welcome_own_$look');
      await tester.enterText(find.byType(EditableText).first, '55500 00001');
      await tester.enterText(find.byType(EditableText).last, 'something else');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Sign in'));
      await app.settle(2400);
      await shot(tester, 'welcome_own_wrong_$look');
    });

    testWidgets('leaving a pharmacy that somebody connected by hand, $look', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, dark: dark);
      app.container
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(server: _own.server, serverName: _own.serverName));
      await app.connectTo(PharmacyServer.new);
      await tester.tap(find.text('Try the demo'));
      await app.settle();
      await shot(tester, 'welcome_leave_$look');
    });

    testWidgets('its demo, $look', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, dark: dark, edition: _own);
      await shot(tester, 'welcome_own_demo_$look');
      await app.backend.signIn(demoLogins[Role.customer]!, demoPassword);
      await app.go(Paths.settings);
      await scrollToEnd(tester);
      await shot(tester, 'welcome_own_demo_settings_$look');
      await app.go(Paths.customerAccount);
      await scrollToEnd(tester);
      await shot(tester, 'welcome_own_demo_account_$look');
    });

    // On a phone as long as the pages, so that all of them can be read.
    testWidgets('the privacy policy and the terms, $look', (tester) async {
      const long = Size(390, 6400);
      final app = await atTheirOwn(tester, role: Role.customer, dark: dark, size: long);
      await app.go(Paths.privacy);
      await shot(tester, 'welcome_privacy_$look');
      await app.go(Paths.terms);
      await shot(tester, 'welcome_terms_$look');
      final demo = await startApp(tester, path: Paths.privacy, dark: dark, size: long);
      await shot(tester, 'welcome_privacy_demo_$look');
      await demo.go(Paths.terms);
      await shot(tester, 'welcome_terms_demo_$look');
    });

    testWidgets('a blocked customer, $look', (tester) async {
      final app = await startApp(tester, role: Role.customer, dark: dark);
      app.as(app.person(Role.admin).id, 'setUserStatus', {'id': app.me.id, 'status': 'blocked'});
      await app.settle();
      await shot(tester, 'welcome_blocked_customer_$look');
    });

    testWidgets('settings, $look', (tester) async {
      await startApp(tester, role: Role.customer, path: Paths.settings, dark: dark);
      await shot(tester, 'welcome_settings_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_settings_end_$look');
    });

    testWidgets('your details, $look', (tester) async {
      await startApp(tester, role: Role.customer, path: Paths.profile, dark: dark);
      await shot(tester, 'welcome_profile_$look');
    });

    testWidgets('a rider’s details, $look', (tester) async {
      await startApp(tester, role: Role.rider, path: Paths.profile, dark: dark);
      await shot(tester, 'welcome_profile_rider_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_profile_rider_end_$look');
    });

    testWidgets('password and about, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.password, dark: dark);
      await shot(tester, 'welcome_password_$look');
      await app.go(Paths.about);
      await shot(tester, 'welcome_about_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_about_end_$look');
    });
  }

  for (final (name, size, text) in [
    ('small', _small, 1.0),
    ('large', phone, 2.0),
    ('small_large', _small, 2.0),
    ('tablet', _tablet, 1.0),
  ]) {
    testWidgets('$name: before signing in', (tester) async {
      final app = await startApp(tester, welcomed: false, size: size, text: text);
      await shot(tester, 'welcome_tour_$name');
      await tester.tap(find.text('Next').last);
      await app.settle(2600);
      await shot(tester, 'welcome_tour_1_$name');
      await app.go(Paths.signIn);
      await shot(tester, 'welcome_roles_$name');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_roles_end_$name');
      await app.go(Paths.signInAs(Role.shopkeeper));
      await shot(tester, 'welcome_role_$name');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_role_end_$name');
      await app.go(Paths.signUp);
      await shot(tester, 'welcome_sign_up_$name');
      await forgetTheTick(tester, app);
      await shot(tester, 'welcome_sign_up_no_tick_$name');
      await app.go(Paths.privacy);
      await shot(tester, 'welcome_privacy_$name');
      await app.go(Paths.terms);
      await shot(tester, 'welcome_terms_$name');
    });

    testWidgets('$name: the app of one pharmacy, and its demo', (tester) async {
      await atTheirOwn(tester, size: size, text: text);
      await shot(tester, 'welcome_own_$name');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_own_end_$name');
      await startApp(tester, path: Paths.signIn, size: size, text: text, edition: _own);
      await shot(tester, 'welcome_own_demo_$name');
    });

    testWidgets('$name: waiting', (tester) async {
      final app = await waiting(tester, size: size, text: text);
      await shot(tester, 'welcome_waiting_$name');
      app.as(app.person(Role.admin).id, 'setUserStatus', {'id': app.me.id, 'status': 'blocked'});
      await app.settle();
      await scrollToEnd(tester);
      await shot(tester, 'welcome_blocked_end_$name');
    });

    testWidgets('$name: about you and your phone', (tester) async {
      final app = await startApp(tester, role: Role.customer, size: size, text: text);
      for (final (path, page) in [
        (Paths.settings, 'settings'),
        (Paths.profile, 'profile'),
        (Paths.password, 'password'),
        (Paths.about, 'about'),
      ]) {
        await app.go(path);
        await shot(tester, 'welcome_${page}_$name');
      }
    });
  }

  testWidgets('going through the tour', (tester) async {
    await startApp(tester, welcomed: false);
    await tester.tap(find.text('Next').last);
    await filmstrip(tester, 'welcome_tour_next', [0, 150, 300, 450, 600, 750, 900, 1100]);
  });

  testWidgets('a capsule flies to the page of its role and becomes the doors', (tester) async {
    final app = await startApp(tester, path: Paths.signIn);
    await app.settle();
    await tester.tap(find.text('Rider'));
    await filmstrip(tester, 'welcome_flight', [0, 60, 120, 180, 240, 300, 360, 480, 700, 1000]);
    await tester.enterText(find.byType(EditableText), '98765 43210');
    await app.settle(300);
    await tester.tap(find.text('Continue'));
    await filmstrip(tester, 'welcome_doors', [
      ...[0, 120, 240, 380, 460, 540, 600, 660, 760, 900],
      ...[1100, 1300, 1500, 1600, 1700, 1800, 2000],
    ]);
  });

  testWidgets('the night peels open', (tester) async {
    await startApp(tester, role: Role.customer, path: Paths.settings);
    await tester.tap(find.text('Dark'));
    // Taking the picture of the old look needs real time.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await filmstrip(tester, 'welcome_peel', [0, 100, 200, 300, 400, 500, 640, 900]);
  });

  testWidgets('pulling the capsule apart', (tester) async {
    await startApp(tester, role: Role.customer, path: Paths.about);
    final middle = tester.getCenter(find.bySemanticsLabel('The $appName capsule'));
    final finger = await tester.startGesture(middle + const Offset(45, -45));
    await tester.pump(const Duration(milliseconds: 20));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(9, -3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await shot(tester, 'welcome_about_pulled');
    await finger.up();
    await filmstrip(tester, 'welcome_about_snap', [0, 60, 120, 180, 260, 360, 500, 800]);
  });
}
