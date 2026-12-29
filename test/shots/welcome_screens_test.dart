import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/edition.dart';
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

  /// Lets a real connection on this machine do its work.
  Future<void> online(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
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
    // The third box is for the email address, which nobody has to give.
    for (final (i, words) in [(0, 'Meera Pillai'), (1, '55501 12345'), (3, 'three blue boats')]) {
      await tester.enterText(find.byType(EditableText).at(i), words);
    }
    await app.settle();
    await tester.tap(find.text('Create account'));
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

    testWidgets('signing in and up, $look', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, dark: dark);
      await app.settle();
      await shot(tester, 'welcome_sign_in_$look');
      await tester.tap(find.textContaining('Sign in with'));
      await app.settle();
      await shot(tester, 'welcome_sign_in_form_$look');
      await app.push(Paths.signUp);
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

    testWidgets('an app from a store, $look', (tester) async {
      await startApp(tester, path: Paths.signIn, dark: dark, edition: Edition(forStore: true));
      await shot(tester, 'welcome_store_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_store_end_$look');
    });

    testWidgets('the app of one pharmacy, $look', (tester) async {
      final app = await atTheirOwn(tester, dark: dark);
      await shot(tester, 'welcome_own_$look');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_own_end_$look');
      await tester.tap(find.text('Asha Medicals').last);
      await app.settle();
      await shot(tester, 'welcome_own_connected_$look');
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

    testWidgets('a real pharmacy, $look', (tester) async {
      HttpOverrides.global = null;
      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) {
          request.response
            ..persistentConnection = false
            ..headers.contentType = ContentType.json
            ..write('{"app": "medicine-app", "protocol": 1, "name": "Asha Medicals"}')
            ..close();
        });
      });
      addTearDown(() => server.close(force: true));
      final app = await startApp(tester, path: Paths.signIn, dark: dark);
      await scrollToEnd(tester);
      await tester.tap(find.text('Connect to your pharmacy'));
      await app.settle();
      await shot(tester, 'welcome_connect_$look');
      await tester.enterText(find.byType(EditableText).last, '127.0.0.1:${server.port}');
      await tester.tap(find.text('Find the pharmacy'));
      await online(tester);
      await app.settle();
      await shot(tester, 'welcome_connect_found_$look');
      await tester.tap(find.text('Connect to Asha Medicals'));
      await app.settle(600);
      await online(tester);
      await app.settle(2600);
      await shot(tester, 'welcome_sign_in_pharmacy_$look');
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
      await shot(tester, 'welcome_sign_in_$name');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_sign_in_end_$name');
      await app.go(Paths.signUp);
      await shot(tester, 'welcome_sign_up_$name');
      await forgetTheTick(tester, app);
      await shot(tester, 'welcome_sign_up_no_tick_$name');
      await app.go(Paths.privacy);
      await shot(tester, 'welcome_privacy_$name');
      await app.go(Paths.terms);
      await shot(tester, 'welcome_terms_$name');
    });

    testWidgets('$name: the app of one pharmacy, and one from a store', (tester) async {
      final app = await atTheirOwn(tester, size: size, text: text);
      await shot(tester, 'welcome_own_$name');
      await scrollToEnd(tester);
      await shot(tester, 'welcome_own_end_$name');
      final shop = find.text('Asha Medicals').last;
      await tester.ensureVisible(shop);
      await tester.pump();
      await tester.tap(shop);
      await app.settle();
      final other = find.text('Connect to another pharmacy');
      await tester.ensureVisible(other);
      await app.settle();
      await shot(tester, 'welcome_own_connected_$name');
      expect(tester.renderObject<RenderParagraph>(other).didExceedMaxLines, isFalse);
      await startApp(
        tester,
        path: Paths.signIn,
        size: size,
        text: text,
        edition: Edition(forStore: true),
      );
      await shot(tester, 'welcome_store_$name');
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

  testWidgets('a capsule wakes up and becomes the doors', (tester) async {
    final app = await startApp(tester, path: Paths.signIn);
    await app.settle();
    await tester.tap(find.text('Rider'));
    await filmstrip(tester, 'welcome_doors', [
      0,
      120,
      240,
      340,
      400,
      440,
      480,
      520,
      560,
      600,
      660,
      760,
      1100,
      1340,
      1420,
      1500,
      1580,
      1700,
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
