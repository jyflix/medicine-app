import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/reveal.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/common/tick_mark.dart';
import 'package:pharmacy/features/welcome/widgets/role_door.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

extension on TestApp {
  /// Goes over from the demo to a pharmacy's own server, signed out unless there is a [role].
  Future<LocalBackend> connect([Role? role]) async {
    container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(server: 'https://shop.example.com', serverName: 'Asha Medicals'));
    return (await connectTo(PharmacyServer.new, role)).inner;
  }
}

/// Everything before the shop itself: the tour, signing in and up, waiting for approval and
/// moving to a real pharmacy. And everything about you and your phone.
void main() {
  const ananya = 'usr_ananya';

  AppSettings settings(TestApp app) => app.container.read(settingsProvider);

  /// The box to type in under [label].
  Finder field(String label) => find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(AppField)).first,
    matching: find.byType(EditableText),
  );

  Future<void> type(WidgetTester tester, String label, String words) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), words);
    await tester.pump();
  }

  Future<void> tap(TestApp app, Finder what, [int ms = 1200]) async {
    final tester = app.tester;
    if (what.evaluate().isEmpty) {
      // Further down the page than anything has been built yet.
      final page = find.byType(CustomScrollView).last;
      await tester.dragUntilVisible(what, page, const Offset(0, -200));
    }
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await app.settle(ms);
  }

  /// Lets work on a real thread or a real connection of this machine come through.
  Future<void> outside(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  /// The links that would have left the app from now on.
  List<String> leaving() {
    final links = <String>[], before = Launch.opener;
    Launch.opener = (uri, _) async {
      links.add('$uri');
      return true;
    };
    addTearDown(() => Launch.opener = before);
    return links;
  }

  group('the tour', () {
    testWidgets('goes from page to page and ends at signing in', (tester) async {
      final app = await startApp(tester, welcomed: false);
      expect(app.path, Paths.welcome);
      expect(find.text('Next'), findsOneWidget);
      await tap(app, find.text('Next'), 2000);
      expect(find.textContaining('Order from the pharmacy'), findsOneWidget);
      await tap(app, find.text('Next'), 2000);
      expect(find.text('Never miss a dose'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      await tap(app, find.text('Get started'));
      expect(app.path, Paths.signIn);
      expect(settings(app).welcomed, isTrue);
    });

    testWidgets('is not shown again at the next start', (tester) async {
      final app = await startApp(tester);
      expect(app.path, Paths.signIn);
      app.router.go('/a/page/that/does/not/exist');
      await app.settle();
      expect(app.path, Paths.signIn);
    });

    testWidgets('can be skipped', (tester) async {
      final app = await startApp(tester, welcomed: false);
      await tap(app, find.text('Skip'));
      expect(app.path, Paths.signIn);
      expect(settings(app).welcomed, isTrue);
    });

    testWidgets('follows the finger, and quick taps do not run past the end', (tester) async {
      final app = await startApp(tester, welcomed: false);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
      await app.settle(2000);
      expect(find.textContaining('Order from the pharmacy'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 60));
      }
      await app.settle(2400);
      expect(app.path, Paths.welcome);
      expect(find.text('Get started'), findsOneWidget);
    });
  });

  group('looking around the demo', () {
    final homes = {
      Role.customer: ('Customer', Paths.customerHome),
      Role.shopkeeper: ('Shopkeeper', Paths.shopHome),
      Role.rider: ('Rider', Paths.riderHome),
      Role.admin: ('Admin', Paths.adminHome),
      Role.support: ('Support', Paths.supportHome),
    };
    homes.forEach((role, home) {
      testWidgets('steps in as ${home.$1.toLowerCase()}', (tester) async {
        final app = await startApp(tester, path: Paths.signIn);
        await tap(app, find.text(home.$1), 2600);
        expect(app.path, home.$2);
        expect(app.me.id, app.person(role).id);
      });
    });

    testWidgets('opens one door at a time', (tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      await tester.tap(find.text('Shopkeeper'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Rider'), warnIfMissed: false);
      await tester.tap(find.text('Shopkeeper'));
      await app.settle(2600);
      expect(app.path, Paths.shopHome);
    });

    testWidgets('steps in at once with less motion', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, lessMotion: true);
      await tester.tap(find.text('Admin'));
      await app.settle(200);
      expect(app.path, Paths.adminHome);
    });

    testWidgets('opens an account whose password or number was changed', (tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      app
        ..as(ananya, 'changePassword', {'current': demoPassword, 'next': 'three blue boats'})
        ..as(ananya, 'updateProfile', {'phone': '55500 01234'});
      await tap(app, find.text('Customer'), 2600);
      expect(app.path, Paths.customerHome);
    });

    testWidgets('can start again when an account was closed', (tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      const farah = 'usr_farah';
      app.as(farah, 'deleteAccount', {'password': demoPassword});
      await tap(app, find.text('Support'));
      expect(app.path, Paths.signIn);
      expect(find.text('This account was closed'), findsOneWidget);
      await tester.tap(find.text('Start again'));
      await app.settle(800);
      await outside(tester, () => app.all.find(Col.users, farah) != null);
      final doors = tester.state<RevealHostState>(find.byType(RevealHost));
      await outside(tester, () => !doors.busy);
      await tap(app, find.text('Support'), 2600);
      expect(app.path, Paths.supportHome);
    });

    testWidgets('says who can help when an admin blocked the account', (tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      app.as('usr_nandini', 'setUserStatus', {'id': 'usr_farah', 'status': 'blocked'});
      await tap(app, find.text('Support'), 400);
      expect(app.path, Paths.signIn);
      expect(find.textContaining('An admin blocked the demo support'), findsOneWidget);
    });
  });

  group('the first thing on offer', () {
    const connect = 'Connect to your pharmacy', back = 'Go back to Asha Medicals';
    const leave = 'Look around without an account';
    const shop = 'https://shop.example.com';

    Future<void> toTheEnd(TestApp app) async {
      final end = find.text('Terms of use');
      await app.tester.dragUntilVisible(
        end,
        find.byType(CustomScrollView).last,
        const Offset(0, -200),
      );
      await app.settle(600);
    }

    for (final (built, forStore, server, first) in const [
      ('without any settings', false, '', null),
      ('for a store', true, '', connect),
      ('for a pharmacy', false, shop, back),
      ('for a pharmacy and a store', true, shop, back),
    ]) {
      final edition = Edition(forStore: forStore, server: server, serverName: 'Asha Medicals');

      testWidgets('in the demo of an app that was built $built', (tester) async {
        final app = await startApp(tester, path: Paths.signIn, edition: edition);
        expect(find.byType(RoleDoor), findsWidgets);
        if (first == null) {
          expect(find.byType(CapsuleButton), findsNothing);
        } else {
          final button = find.widgetWithText(CapsuleButton, first);
          final doors = find.byType(RoleDoor).first;
          expect(tester.getBottomLeft(button).dy, lessThan(tester.getTopLeft(doors).dy));
        }
        await toTheEnd(app);
        // Said once. Nobody mistakes the account here for one at a pharmacy.
        final quiet = first == null ? findsOneWidget : findsNothing;
        final warned = first == null ? findsNothing : findsOneWidget;
        expect(find.widgetWithText(PanelRow, connect), quiet);
        expect(find.text('For the demo on this phone only'), warned);
        expect(find.text(leave), findsNothing);
      });

      testWidgets('at the pharmacy in an app that was built $built', (tester) async {
        final app = await startApp(tester, path: Paths.signIn, edition: edition);
        await app.connect();
        expect(find.byType(RoleDoor), findsNothing);
        expect(find.widgetWithText(CapsuleButton, 'Sign in'), findsOneWidget);
        await toTheEnd(app);
        final belongs = server.isNotEmpty;
        expect(find.text(leave), belongs ? findsOneWidget : findsNothing);
        expect(
          find.text(
            belongs ? 'Change the pharmacy' : 'Change the pharmacy, or go back to the demo',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('comes after the tour, which leads to the pharmacy of the app', (tester) async {
      final app = await startApp(
        tester,
        welcomed: false,
        edition: Edition(server: shop, serverName: 'Asha Medicals'),
      );
      await app.connect();
      expect(app.path, Paths.welcome);
      await tap(app, find.text('Skip'));
      expect(app.path, Paths.signIn);
      expect(find.byType(RoleDoor), findsNothing);
      expect(field('Phone number or email'), findsOneWidget);
    });

    testWidgets('is a connection, in an app from a store', (tester) async {
      final app = await startApp(tester, path: Paths.signIn, edition: Edition(forStore: true));
      await tap(app, find.widgetWithText(CapsuleButton, connect));
      expect(find.text('Find the pharmacy'), findsOneWidget);
      // An address on the shop's own Wi-Fi hardly ever has https, and nothing else would do.
      expect(find.textContaining('192.168'), findsNothing);
      await type(tester, 'Address', 'my pharmacy');
      await tap(app, find.text('Find the pharmacy'));
      expect(
        find.text('That does not look like an address. Try something like shop.example.com.'),
        findsOneWidget,
      );
    });

    testWidgets('leads from the pharmacy to the demo, and from everywhere in it back', (
      tester,
    ) async {
      final app = await startApp(
        tester,
        path: Paths.signIn,
        lessMotion: true,
        edition: Edition(server: shop, serverName: 'Asha Medicals'),
      );

      Future<void> move(Finder what, {required bool toDemo}) async {
        await tap(app, what, 100);
        await outside(tester, () => settings(app).server.isEmpty == toDemo);
        await app.settle(2400);
        expect(app.container.read(backendProvider).isDemo, toDemo);
      }

      Future<void> goBack(Finder what) async {
        await move(what, toDemo: false);
        expect(app.path, Paths.signIn);
        expect(find.byType(RoleDoor), findsNothing);
        expect(settings(app).server, shop);
        expect(settings(app).serverName, 'Asha Medicals');
      }

      await goBack(find.widgetWithText(CapsuleButton, back));
      await move(find.text(leave), toDemo: true);
      expect(find.byType(RoleDoor), findsWidgets);
      await tap(app, find.text('Customer'), 2600);
      await app.go(Paths.settings);
      await goBack(find.widgetWithText(PanelRow, back));
      // The sheet behind the name of the pharmacy says what the demo is.
      await tap(app, find.text('Asha Medicals'));
      expect(find.textContaining('a made-up pharmacy on this phone'), findsOneWidget);
      await move(find.text('Go to the demo'), toDemo: true);
      expect(app.path, Paths.customerHome, reason: 'the demo is the way they left it');
      await app.go(Paths.customerAccount);
      await goBack(find.widgetWithText(CapsuleButton, back));
      // The harness only knows the demo it started with.
      await tester.pumpWidget(const SizedBox());
      app.container.read(backendProvider).dispose().ignore();
    });
  });

  group('signing in', () {
    Future<TestApp> open(WidgetTester tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      await tap(app, find.textContaining('Sign in with'));
      return app;
    }

    testWidgets('works with a phone number', (tester) async {
      final app = await open(tester);
      await type(tester, 'Phone number or email', '5550000002');
      await type(tester, 'Password', demoPassword);
      await tap(app, find.text('Sign in'), 2400);
      expect(app.path, Paths.shopHome);
      expect(app.me.role, Role.shopkeeper);
    });

    testWidgets('works with an email address, from the keyboard', (tester) async {
      final app = await open(tester);
      await type(tester, 'Phone number or email', app.person(Role.customer).email!);
      await type(tester, 'Password', demoPassword);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await app.settle(2400);
      expect(app.path, Paths.customerHome);
    });

    testWidgets('a wrong password opens the doors again and says so under it', (tester) async {
      final app = await open(tester);
      const wrong = 'That phone number or password is not right.';
      await type(tester, 'Phone number or email', '5550000001');
      await type(tester, 'Password', 'something else');
      await tap(app, find.text('Sign in'), 2400);
      expect(app.path, Paths.signIn);
      expect(find.text(wrong), findsOneWidget);
      // Either box may have been the wrong one, so changing either takes the words back.
      await type(tester, 'Phone number or email', '5550000002');
      await app.settle(600);
      expect(find.text(wrong), findsNothing);
      await type(tester, 'Password', demoPassword);
      await tap(app, find.text('Sign in'), 2400);
      expect(app.path, Paths.shopHome);
    });

    testWidgets('asks for what is missing', (tester) async {
      final app = await open(tester);
      await tap(app, find.text('Sign in'));
      expect(find.text('Type your phone number or email.'), findsOneWidget);
      expect(find.text('Type your password.'), findsOneWidget);
      await type(tester, 'Phone number or email', '12345');
      await tap(app, find.text('Sign in'));
      expect(find.text('Please enter a valid phone number.'), findsOneWidget);
    });

    testWidgets('tells a blocked person what to do', (tester) async {
      final app = await open(tester);
      app.as('usr_nandini', 'setUserStatus', {'id': ananya, 'status': 'blocked'});
      await type(tester, 'Phone number or email', '5550000001');
      await type(tester, 'Password', demoPassword);
      await tap(app, find.text('Sign in'), 1600);
      expect(app.path, Paths.signIn);
      expect(find.text('This account is blocked. Please contact the pharmacy.'), findsOneWidget);
    });
  });

  group('signing up', () {
    Future<TestApp> open(WidgetTester tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      await tap(app, find.text('Create an account'));
      expect(app.path, Paths.signUp);
      return app;
    }

    /// Picks a tab. Its words lie under the capsule that slides between them.
    Future<void> choose(TestApp app, String kind) async {
      await app.tester.tap(find.text(kind).last, warnIfMissed: false);
      await app.settle();
    }

    Future<void> fill(
      WidgetTester tester, {
      String name = 'Meera Pillai',
      String phone = '55501 12345',
      String password = 'three blue boats',
    }) async {
      await type(tester, 'Full name', name);
      await type(tester, 'Mobile number', phone);
      await type(tester, 'Choose a password', password);
    }

    /// Says yes to the terms of use and the privacy policy.
    Future<void> accept(TestApp app) => tap(app, find.byType(TickMark), 300);

    /// The words that ask for this, as far as they can be seen.
    final asksToAccept = find.text('Please accept both to go on.').hitTestable();

    for (final (kind, button, next) in const [
      ('Customer', 'Create account', Paths.customerHome),
      ('Shop staff', 'Apply as shop staff', Paths.waiting),
      ('Rider', 'Apply as a rider', Paths.waiting),
    ]) {
      testWidgets('takes no ${kind.toLowerCase()} who has not accepted the terms', (tester) async {
        final app = await open(tester);
        final people = app.all.all(Col.users).length;
        await choose(app, kind);
        if (kind == 'Rider') await tap(app, find.text('Bicycle'));
        await fill(tester);
        await app.settle(300);
        expect(asksToAccept, findsNothing);
        await tap(app, find.text(button));
        expect(asksToAccept, findsOneWidget);
        expect(app.path, Paths.signUp);
        expect(app.all.all(Col.users), hasLength(people));
        await accept(app);
        expect(asksToAccept, findsNothing);
        // Whoever changes their mind is asked again.
        await accept(app);
        await tap(app, find.text(button));
        expect(app.path, Paths.signUp);
        await accept(app);
        await tap(app, find.text(button), 2400);
        expect(app.path, next);
        expect(app.all.all(Col.users), hasLength(people + 1));
      });
    }

    testWidgets('says where to accept the terms on a small phone with large letters', (
      tester,
    ) async {
      final app = await startApp(tester, path: Paths.signUp, size: const Size(320, 640), text: 2);
      await fill(tester);
      await app.settle(300);
      await tap(app, find.text('Create account'));
      expect(asksToAccept, findsOneWidget);
      expect(find.byType(TickMark).hitTestable(), findsOneWidget);
    });

    testWidgets('never accepts the terms for them', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await open(tester);
      final tick = find.bySemanticsLabel('I accept the terms of use and the privacy policy');
      CheckedState now() => tester.getSemantics(tick).getSemanticsData().flagsCollection.isChecked;
      await tester.ensureVisible(find.byType(TickMark));
      await app.settle(300);
      expect(now(), CheckedState.isFalse);
      await accept(app);
      expect(now(), CheckedState.isTrue);
      await tap(app, find.bySemanticsLabel('Back'));
      await tap(app, find.text('Create an account'));
      await tester.ensureVisible(find.byType(TickMark));
      await app.settle(300);
      expect(now(), CheckedState.isFalse, reason: 'another account, another yes');
      semantics.dispose();
    });

    testWidgets('lets them read both from the words beside the tick', (tester) async {
      final app = await open(tester);
      await type(tester, 'Full name', 'Meera Pillai');
      await app.settle(300);
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -2000));
      await app.settle();
      for (final (words, page) in const [
        ('terms of use', Paths.terms),
        ('privacy policy', Paths.privacy),
      ]) {
        await tester.tapOnText(find.textRange.ofSubstring(words));
        await app.settle();
        expect(app.path, page);
        await tap(app, find.bySemanticsLabel('Back'));
        expect(app.path, Paths.signUp);
      }
      // Reading is not a yes, and what was typed is still there.
      expect(tester.widget<TickMark>(find.byType(TickMark)).on, isFalse);
      expect(find.text('Meera Pillai'), findsOneWidget);
    });

    testWidgets('lets a customer in at once, with the invite counted', (tester) async {
      final app = await open(tester);
      final code = app.person(Role.customer).referralCode;
      await fill(tester);
      await type(tester, 'Email, if you like', 'meera@example.com');
      await type(tester, 'Invite code, if you have one', code.toLowerCase());
      await accept(app);
      await tap(app, find.text('Create account'), 2400);
      expect(app.path, Paths.customerHome);
      expect(app.me.name, 'Meera Pillai');
      expect(app.me.email, 'meera@example.com');
      expect(app.all.find(Col.users, app.me.id)!.referredBy, ananya);
    });

    testWidgets('puts every refusal under the box it is about', (tester) async {
      final app = await open(tester);
      await tap(app, find.text('Create account'));
      expect(find.text('Please enter a full name.'), findsOneWidget);
      expect(find.text('Please enter a valid phone number.'), findsOneWidget);
      expect(find.text('Use at least 6 characters.'), findsOneWidget);

      await accept(app);
      await fill(tester, phone: '55500 00001', password: '123456');
      await type(tester, 'Email, if you like', 'not an address');
      await tap(app, find.text('Create account'));
      expect(find.textContaining('too easy to guess'), findsOneWidget);
      expect(find.text('Please enter a valid email address.'), findsOneWidget);

      await type(tester, 'Choose a password', 'three blue boats');
      await type(tester, 'Email, if you like', 'ananya@example.com');
      await type(tester, 'Invite code, if you have one', 'NOPE');
      await tap(app, find.text('Create account'), 2000);
      expect(
        find.text('That invite code does not exist. Check it or leave it out.'),
        findsOneWidget,
      );
      await type(tester, 'Invite code, if you have one', '');
      await tap(app, find.text('Create account'), 2000);
      expect(find.text('There is already an account with this phone number.'), findsOneWidget);
      await type(tester, 'Mobile number', '55501 12345');
      await tap(app, find.text('Create account'), 2000);
      expect(find.text('There is already an account with this email address.'), findsOneWidget);
      expect(app.path, Paths.signUp);
    });

    testWidgets('asks riders what they ride, and has them wait', (tester) async {
      final app = await open(tester);
      expect(find.text('Number plate'), findsNothing);
      await choose(app, 'Rider');
      expect(find.text('Invite code, if you have one'), findsNothing);
      expect(find.textContaining('once an admin of the pharmacy has approved you'), findsOneWidget);
      await fill(tester);
      await tap(app, find.text('Apply as a rider'));
      expect(find.text('Please enter the number plate.'), findsOneWidget);
      await tap(app, find.text('Motorbike'));
      await type(tester, 'Number plate', 'ka 05 mx 4821');
      await type(tester, 'Driving licence number', 'ka05 2019 0012345');
      await accept(app);
      await tap(app, find.text('Apply as a rider'), 2400);
      expect(app.path, Paths.waiting);
      expect(app.me.status, UserStatus.pending);
      expect(app.me.rider!.vehicle, VehicleType.motorbike);
      expect(app.me.rider!.plate, 'KA 05 MX 4821');
      expect(app.me.rider!.licenceNo, 'KA05 2019 0012345');
    });

    testWidgets('a bicycle needs no papers', (tester) async {
      final app = await open(tester);
      await choose(app, 'Rider');
      await fill(tester);
      await type(tester, 'Number plate', 'KA 05');
      await tap(app, find.text('Bicycle'));
      expect(find.text('Number plate'), findsNothing);
      await accept(app);
      await tap(app, find.text('Apply as a rider'), 2400);
      expect(app.path, Paths.waiting);
      expect(app.me.rider!.vehicle, VehicleType.bicycle);
      expect(app.me.rider!.plate, isEmpty);
    });

    testWidgets('has shop staff wait too', (tester) async {
      final app = await open(tester);
      await choose(app, 'Shop staff');
      await fill(tester);
      await accept(app);
      await tap(app, find.text('Apply as shop staff'), 2400);
      expect(app.path, Paths.waiting);
      expect(app.me.role, Role.shopkeeper);
      expect(find.text('You signed up as shop staff'), findsOneWidget);
    });
  });

  group('waiting', () {
    Future<TestApp> rider(WidgetTester tester) async {
      final app = await startApp(tester);
      await app.backend.signUp(
        const SignUp(
          name: 'Imran Sheikh',
          phone: '55501 54321',
          password: 'three blue boats',
          role: Role.rider,
          vehicle: VehicleType.bicycle,
        ),
      );
      await app.settle();
      expect(app.path, Paths.waiting);
      return app;
    }

    testWidgets('moves on by itself once an admin approves', (tester) async {
      final app = await rider(tester);
      expect(find.text('You signed up as a rider'), findsOneWidget);
      app.as('usr_nandini', 'setUserStatus', {'id': app.me.id, 'status': 'active'});
      await app.settle();
      expect(app.path, Paths.riderHome);
      expect(find.text('You are approved'), findsOneWidget);
    });

    testWidgets('lets the demo’s admin step in', (tester) async {
      final app = await rider(tester);
      await tap(app, find.text('Step in as the admin'), 2600);
      expect(app.path, Paths.adminHome);
    });

    testWidgets('tells blocked people how to reach the pharmacy', (tester) async {
      final app = await rider(tester);
      final id = app.me.id;
      app.as('usr_nandini', 'setUserStatus', {'id': id, 'status': 'blocked'});
      await app.settle();
      expect(app.path, Paths.waiting);
      expect(find.text('Account blocked'), findsOneWidget);
      expect(find.textContaining('This page moves on by itself'), findsOneWidget);
      expect(find.textContaining('medicine reminders'), findsNothing, reason: 'riders set none');
      expect(find.text('Step in as the admin'), findsNothing);
      await tap(app, find.text('Call the pharmacy'), 600);
      expect(find.textContaining('demo number'), findsOneWidget);

      final opened = <Uri>[];
      final before = Launch.opener;
      Launch.opener = (uri, _) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => Launch.opener = before);
      await tap(app, find.text('Email'), 600);
      expect(opened.single.scheme, 'mailto');

      app.as('usr_nandini', 'setUserStatus', {'id': id, 'status': 'active'});
      await app.settle();
      expect(app.path, Paths.riderHome);
    });

    testWidgets('can be left', (tester) async {
      final app = await rider(tester);
      await tap(app, find.text('Sign out'), 2400);
      expect(app.path, Paths.signIn);
      expect(app.container.read(sessionProvider), isNull);
    });

    for (final blocked in [false, true]) {
      testWidgets('can be ended by deleting the account${blocked ? ', also when blocked' : ''}', (
        tester,
      ) async {
        final app = await rider(tester);
        final id = app.me.id;
        if (blocked) app.as('usr_nandini', 'setUserStatus', {'id': id, 'status': 'blocked'});
        await app.settle();
        await tap(app, find.text('Delete account'));
        await tester.enterText(find.byType(EditableText).last, 'three blue boats');
        await tester.pump();
        await tap(app, find.text('Delete account').last, 2400);
        expect(app.path, Paths.signIn);
        expect(app.all.find(Col.users, id), isNull);
      });
    }
  });

  group('settings', () {
    Future<TestApp> open(WidgetTester tester, {Role role = Role.customer, bool calm = true}) =>
        startApp(tester, role: role, path: Paths.settings, lessMotion: calm);

    testWidgets('changes the look', (tester) async {
      final app = await open(tester);
      await tap(app, find.text('Dark'));
      expect(settings(app).theme, ThemeMode.dark);
      await tap(app, find.text('System'));
      expect(settings(app).theme, ThemeMode.system);
    });

    testWidgets('peels the new look open', (tester) async {
      final app = await open(tester, calm: false);
      await tester.tap(find.text('Dark'));
      await outside(tester, () => settings(app).theme == ThemeMode.dark);
      await app.settle();
      expect(Theme.of(tester.element(find.text('Text size'))).brightness, Brightness.dark);
    });

    testWidgets('changes the text size when the finger lets go', (tester) async {
      final app = await open(tester);
      final slider = tester.getRect(find.byType(Slider));
      final sample = find.text('Your order is on the way').last;
      final before = tester.getSize(sample).height;
      final finger = await tester.startGesture(
        Offset(slider.left + slider.width / 4, slider.center.dy),
      );
      await finger.moveTo(slider.centerRight - const Offset(4, 0));
      await app.settle(400);
      expect(settings(app).textScale, 1, reason: 'only the sample has changed so far');
      expect(find.text('Largest'), findsOneWidget);
      expect(tester.getSize(sample).height, greaterThan(before));
      expect(tester.getRect(find.byType(Slider)), slider, reason: 'it stays under the finger');
      await finger.up();
      await app.settle(400);
      expect(settings(app).textScale, 1.5);
    });

    testWidgets('every switch does what it says', (tester) async {
      final app = await open(tester);
      final before = settings(app);
      expect(before.lessMotion, isTrue);
      for (final (title, read) in <(String, bool Function(AppSettings))>[
        ('Less motion', (s) => s.lessMotion),
        ('Vibration', (s) => s.haptics),
        ('Private notifications', (s) => s.privateAlerts),
        ('Street map', (s) => s.streetMap),
        ('Lively demo', (s) => s.lively),
      ]) {
        await tap(app, find.text(title), 500);
        expect(read(settings(app)), !read(before), reason: title);
        await tap(app, find.text(title), 500);
        expect(read(settings(app)), read(before), reason: '$title, back again');
      }
    });

    for (final (phone, asks) in const [
      ('an Android phone', FakeAccessibilityFeatures(disableAnimations: true)),
      ('an iPhone', FakeAccessibilityFeatures(reduceMotion: true)),
    ]) {
      testWidgets('$phone that asks for less motion has decided already', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue = asks;
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final app = await open(tester, calm: false);
        expect(find.text('Your phone asks every app for this'), findsOneWidget);
        await tap(app, find.text('Less motion'));
        expect(settings(app).lessMotion, isFalse);
      });
    }

    testWidgets('starts the demo again', (tester) async {
      final app = await open(tester);
      app.as(ananya, 'updateProfile', {'name': 'Someone Else'});
      await tap(app, find.text('Start the demo again'));
      await tap(app, find.text('Keep it as it is'));
      expect(app.me.name, 'Someone Else');
      await tap(app, find.text('Start the demo again'));
      await tester.tap(find.text('Start again'));
      await app.settle(600);
      await outside(tester, () => app.all.find(Col.users, ananya)?.name == 'Ananya Rao');
      await app.settle(2000);
      expect(app.path, Paths.signIn);
    });

    testWidgets('signs out', (tester) async {
      final app = await open(tester, role: Role.support, calm: false);
      await tap(app, find.text('Sign out'), 2400);
      expect(app.path, Paths.signIn);
    });

    testWidgets('lets staff delete their account too, once nothing waits for them', (tester) async {
      final app = await open(tester, role: Role.support);
      final id = app.me.id;
      await tap(app, find.text('Delete account'));
      expect(find.textContaining('your name stays in its list of who did what'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).last, demoPassword);
      await tester.pump();
      await tap(app, find.text('Delete account').last, 1600);
      expect(app.path, Paths.signIn);
      expect(app.all.find(Col.users, id), isNull);
    });

    testWidgets('tells a rider what has to be settled first', (tester) async {
      final app = await open(tester, role: Role.rider);
      await tap(app, find.text('Delete account'));
      await tester.enterText(find.byType(EditableText).last, demoPassword);
      await tester.pump();
      await tap(app, find.text('Delete account').last, 1600);
      expect(app.path, Paths.settings);
      expect(find.textContaining(RegExp('^Please |^The shop still owes you')), findsOneWidget);
      expect(app.all.find(Col.users, app.me.id), isNotNull);
    });

    testWidgets('leads to help on the web, when whoever publishes the app has some', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Help on the web', skipOffstage: false), findsNothing);
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.settings,
        lessMotion: true,
        edition: Edition(supportPage: 'https://example.com/help'),
      );
      final links = leaving();
      await tap(app, find.text('Help on the web'), 600);
      expect(links, ['https://example.com/help']);
    });

    testWidgets('keeps an account that still has open orders', (tester) async {
      final app = await open(tester);
      await tap(app, find.text('Delete account'));
      expect(find.text('Your account can go once your open orders are finished.'), findsOneWidget);
      expect(find.text('Delete your account?'), findsNothing);
      await tap(app, find.text('View'));
      expect(app.path, Paths.customerOrders);
    });

    testWidgets('deletes an account for good, after asking for the password', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.settings,
        lessMotion: true,
        prepare: (db) {
          final open = db.all(Col.orders).where((o) => o.status.isOpen).toList();
          for (final order in open) {
            db.remove(Col.orders, order.id);
          }
        },
      );
      Future<void> delete(String password) async {
        await tap(app, find.text('Delete account'));
        expect(find.text('Delete your account?'), findsOneWidget);
        expect(find.textContaining('and so are your reviews and stars'), findsOneWidget);
        expect(find.textContaining('in your wallet'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).last, password);
        await tester.pump();
        await tap(app, find.text('Delete account').last, 1600);
      }

      await delete('something else');
      expect(find.text('That password is not right.'), findsOneWidget);
      expect(app.all.find(Col.users, ananya), isNotNull);
      await app.settle(5000);
      await delete(demoPassword);
      expect(app.path, Paths.signIn);
      expect(find.text('Your account is deleted'), findsOneWidget);
      expect(app.all.find(Col.users, ananya), isNull);
    });

    testWidgets('leads to a new password and to the pharmacy', (tester) async {
      final app = await open(tester, role: Role.shopkeeper);
      await tap(app, find.text('Connect to your pharmacy'));
      expect(find.text('Find the pharmacy'), findsOneWidget);
      await tap(app, find.bySemanticsLabel('Close').last);
      await tap(app, find.text('Change password'));
      expect(app.path, Paths.password);
    });
  });

  group('the privacy policy and the terms of use', () {
    /// Taps both rows on the page that is open. Each has to lead to a page of the app.
    Future<void> readBoth(TestApp app) async {
      final from = app.path;
      for (final (row, page) in const [
        ('Privacy policy', Paths.privacy),
        ('Terms of use', Paths.terms),
      ]) {
        await tap(app, find.text(row));
        expect(app.path, page, reason: '$row on $from');
        await tap(app, find.bySemanticsLabel('Back'));
        expect(app.path, from);
      }
    }

    for (final real in [false, true]) {
      testWidgets('can always be found ${real ? 'at a real pharmacy' : 'in the demo'}', (
        tester,
      ) async {
        final app = await startApp(tester, path: Paths.signIn, lessMotion: true);
        final shop = real ? await app.connect() : app.backend;
        await readBoth(app);
        await app.push(Paths.signUp);
        await readBoth(app);
        await shop.signIn(demoLogins[Role.customer]!, demoPassword);
        await app.settle();
        for (final page in [Paths.settings, Paths.about]) {
          await app.go(page);
          await readBoth(app);
        }
        // Whoever is blocked gets to neither of these pages.
        shop.engine.run('usr_nandini', 'setUserStatus', {'id': ananya, 'status': 'blocked'});
        await app.settle();
        expect(app.path, Paths.waiting);
        await readBoth(app);
      });
    }

    testWidgets('lead to the page of the pharmacy as soon as it has one', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.settings,
        lessMotion: true,
      );
      await readBoth(app);
      app.as(
        'usr_nandini',
        'saveSettings',
        app.all.shop.copyWith(privacyUrl: 'shop.example/privacy').toJson(),
      );
      await app.settle(300);
      final links = leaving();
      await tap(app, find.text('Privacy policy'), 600);
      await app.push(Paths.about);
      await tap(app, find.text('Privacy policy').last, 600);
      expect(links, List.filled(2, 'https://shop.example/privacy'));
    });

    // The pharmacy knows best what it does. After that comes whoever publishes the app.
    const theirs = 'https://shop.example/privacy';
    final published = Edition(
      privacyPolicy: 'https://example.com/privacy',
      termsOfUse: 'https://example.com/terms',
    );
    for (final (who, page, edition, policy, terms) in [
      ('nobody', '', Edition(), null, null),
      ('the pharmacy', theirs, Edition(), theirs, null),
      ('the publisher', '', published, published.privacyPolicy, published.termsOfUse),
      ('either', theirs, published, theirs, published.termsOfUse),
    ]) {
      testWidgets('are those on the web when $who has some there', (tester) async {
        final app = await startApp(
          tester,
          path: Paths.signUp,
          edition: edition,
          prepare: (db) => db.put(Col.settings, db.shop.copyWith(privacyUrl: page)),
        );
        final links = leaving();
        for (final real in [false, true]) {
          if (real) {
            await app.connect();
            await app.go(Paths.signUp);
          }
          for (final (row, words, web, inside) in [
            ('Privacy policy', 'privacy policy', policy, Paths.privacy),
            ('Terms of use', 'terms of use', terms, Paths.terms),
          ]) {
            for (final open in [
              () => tap(app, find.text(row)),
              () => tester.tapOnText(find.textRange.ofSubstring(words)),
            ]) {
              await tester.ensureVisible(find.byType(TickMark));
              await app.settle(300);
              await open();
              await app.settle();
              expect(links, [?web]);
              links.clear();
              expect(app.path, web == null ? inside : Paths.signUp);
              if (web == null) await tap(app, find.bySemanticsLabel('Back'));
            }
          }
        }
      });
    }

    testWidgets('say in the demo that it is one, and name a real pharmacy', (tester) async {
      final app = await startApp(tester);
      await app.push(Paths.privacy);
      expect(find.textContaining('nothing that you type or photograph leaves'), findsOneWidget);
      await app.push(Paths.terms);
      expect(find.textContaining('nothing is sold'), findsOneWidget);

      Future<void> name(String pharmacy) async {
        await app.go(Paths.terms);
        expect(find.textContaining('$pharmacy is the seller.'), findsOneWidget);
        await app.go(Paths.privacy);
        expect(find.textContaining('$pharmacy, the pharmacy you are connected to'), findsOne);
      }

      final real = await app.connect();
      await name('Asha Medicals');
      // Whoever has signed in knows what it is called today, and how to reach it.
      await real.signIn(demoLogins[Role.customer]!, demoPassword);
      await app.settle();
      final shop = app.all.shop;
      expect(shop.name, isNot('Asha Medicals'));
      await name(shop.name);
      final end = find.text('This page belongs to version $appVersion of $appName.');
      await tester.dragUntilVisible(
        end,
        find.byType(CustomScrollView).last,
        const Offset(0, -400),
        maxIteration: 60,
      );
      expect(find.text('Ask ${shop.name}'), findsOneWidget);
      expect(find.text(shop.email), findsOneWidget);
    });
  });

  group('your details', () {
    testWidgets('are saved, and the initials follow', (tester) async {
      final app = await startApp(tester, role: Role.customer);
      await app.push(Paths.profile);
      expect(find.text('AR'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await app.settle(400);
      expect(app.path, Paths.profile, reason: 'there is nothing to save yet');
      await type(tester, 'Full name', 'Zoya Khan');
      expect(find.text('ZK'), findsOneWidget);
      await type(tester, 'Email, if you like', '');
      await tap(app, find.text('Save'));
      expect(app.path, Paths.customerHome);
      expect(app.me.name, 'Zoya Khan');
      expect(app.me.email, isNull);
    });

    testWidgets('say when a number belongs to someone else', (tester) async {
      final app = await startApp(tester, role: Role.customer);
      await app.push(Paths.profile);
      await type(tester, 'Mobile number', '55500 00002');
      await tap(app, find.text('Save'));
      expect(find.text('There is already an account with this phone number.'), findsOneWidget);
      expect(app.path, Paths.profile);
      await type(tester, 'Mobile number', '123');
      await tap(app, find.text('Save'));
      expect(find.text('Please enter a valid phone number.'), findsOneWidget);
    });

    testWidgets('are not thrown away without asking', (tester) async {
      final app = await startApp(tester, role: Role.customer);
      await app.push(Paths.profile);
      await type(tester, 'Full name', 'Zoya Khan');
      await tap(app, find.bySemanticsLabel('Back'));
      expect(app.path, Paths.profile);
      await tap(app, find.text('Keep editing'));
      expect(find.text('Zoya Khan'), findsOneWidget);
      await tap(app, find.bySemanticsLabel('Back'));
      await tap(app, find.text('Leave'));
      expect(app.path, Paths.customerHome);
      expect(app.me.name, 'Ananya Rao');
    });

    testWidgets('of a rider include the vehicle', (tester) async {
      final app = await startApp(tester, role: Role.rider);
      await app.push(Paths.profile);
      await type(tester, 'Number plate', '');
      await tap(app, find.text('Save'));
      expect(find.text('Please enter the number plate.'), findsOneWidget);
      await tap(app, find.text('Motorbike'));
      await type(tester, 'Number plate', 'ka 01 zz 9');
      await type(tester, 'Driving licence number', 'ka01-7');
      await tap(app, find.text('Save'));
      expect(app.path, Paths.riderHome);
      expect(app.me.rider!.vehicle, VehicleType.motorbike);
      expect(app.me.rider!.plate, 'KA 01 ZZ 9');
      expect(app.me.rider!.licenceNo, 'KA01-7');
    });
  });

  group('at a pharmacy with its own server', () {
    testWidgets('signing in comes first, without anyone to try out', (tester) async {
      final app = await startApp(tester, path: Paths.signIn);
      await app.connect();
      expect(app.path, Paths.signIn);
      expect(find.byType(RoleDoor), findsNothing);
      await type(tester, 'Phone number or email', '55500 00004');
      await type(tester, 'Password', 'something else');
      await tap(app, find.widgetWithText(CapsuleButton, 'Sign in'), 2400);
      expect(find.text('That phone number or password is not right.'), findsOneWidget);
      await type(tester, 'Password', demoPassword);
      await tap(app, find.widgetWithText(CapsuleButton, 'Sign in'), 2400);
      expect(app.path, Paths.adminHome);
    });

    testWidgets('someone who applied waits for a real admin', (tester) async {
      final app = await startApp(tester);
      final shop = await app.connect();
      await shop.signUp(
        const SignUp(
          name: 'Imran Sheikh',
          phone: '55501 54321',
          password: 'three blue boats',
          role: Role.shopkeeper,
        ),
      );
      await app.settle();
      expect(app.path, Paths.waiting);
      expect(find.text('They may call you on 55501 54321.'), findsOneWidget);
      expect(find.byType(CapsuleButton), findsNothing);
      shop.engine.run('usr_nandini', 'setUserStatus', {'id': app.me.id, 'status': 'active'});
      await app.settle();
      expect(app.path, Paths.shopHome);
    });

    testWidgets('signing out says that reminders fall silent', (tester) async {
      final app = await startApp(tester, lessMotion: true);
      await app.connect(Role.customer);
      await app.go(Paths.settings);
      expect(find.text('Start the demo again', skipOffstage: false), findsNothing);
      await tap(app, find.text('Asha Medicals'));
      expect(find.textContaining('will not ring on this phone'), findsOneWidget);
      await tap(app, find.bySemanticsLabel('Close').last);

      // Customers do it at the end of their account page.
      await app.go(Paths.customerAccount);
      await tap(app, find.text('Sign out'));
      expect(find.textContaining('will not ring on this phone'), findsOneWidget);
      await tap(app, find.text('Stay'));
      expect(app.container.read(sessionProvider), isNotNull);
      await tap(app, find.text('Sign out'));
      await tap(app, find.widgetWithText(CapsuleButton, 'Sign out'));
      expect(app.path, Paths.signIn);
    });

    testWidgets('a blocked customer keeps the reminders', (tester) async {
      final app = await startApp(tester, lessMotion: true);
      final shop = await app.connect(Role.customer);
      expect(app.alerts.planned, isNotEmpty);
      shop.engine.run('usr_nandini', 'setUserStatus', {'id': ananya, 'status': 'blocked'});
      await app.settle();
      expect(app.path, Paths.waiting);
      expect(app.alerts.planned, isNotEmpty);
      expect(find.textContaining('Your medicine reminders keep ringing'), findsOneWidget);
      await tap(app, find.text('Sign out'));
      expect(find.textContaining('will not ring on this phone'), findsOneWidget);
      await tap(app, find.widgetWithText(CapsuleButton, 'Sign out'));
      expect(app.path, Paths.signIn);
      expect(app.alerts.planned, isEmpty);
    });

    testWidgets('a blocked customer can still delete the account', (tester) async {
      final app = await startApp(tester, lessMotion: true);
      final shop = await app.connect(Role.customer);
      shop.engine.run('usr_nandini', 'setUserStatus', {'id': ananya, 'status': 'blocked'});
      await app.settle();
      await tap(app, find.text('Delete account'));
      // This phone does not hear any more how much there is.
      expect(find.textContaining('your points and what is in your wallet'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).last, demoPassword);
      await tester.pump();
      await tap(app, find.text('Delete account').last, 1600);
      expect(app.path, Paths.signIn);
      expect(find.text('Your account is deleted'), findsOneWidget);
      expect(app.all.find(Col.users, ananya), isNull);
    });

    testWidgets('nobody is asked when nothing would ring', (tester) async {
      final app = await startApp(tester, lessMotion: true);
      await app.connect(Role.rider);
      await app.go(Paths.settings);
      await tap(app, find.text('Sign out'));
      expect(app.path, Paths.signIn);
    });

    testWidgets('about says that the pharmacy keeps your things', (tester) async {
      final app = await startApp(tester, lessMotion: true);
      await app.connect(Role.support);
      await app.go(Paths.settings);
      await tap(app, find.text('About $appName'));
      expect(app.path, Paths.about);
      expect(find.text('At Asha Medicals'), findsOneWidget);
      expect(find.textContaining('It goes when you sign out'), findsOneWidget);
    });
  });

  testWidgets('a new password replaces the old one', (tester) async {
    final app = await startApp(tester, role: Role.support);
    await app.push(Paths.password);
    final change = find.text('Change password');
    await tap(app, change);
    expect(find.text('Type your password.'), findsOneWidget);
    expect(find.text('Use at least 6 characters.'), findsOneWidget);
    await type(tester, 'Old password', 'something else');
    await type(tester, 'New password', 'three blue boats');
    await tap(app, change);
    expect(find.text('Your current password is not right.'), findsOneWidget);
    await type(tester, 'Old password', demoPassword);
    await type(tester, 'New password', demoPassword);
    await tap(app, change);
    expect(find.text('That is your current password. Choose a new one.'), findsOneWidget);
    await type(tester, 'New password', 'three blue boats');
    await tap(app, change);
    expect(app.path, Paths.supportHome);
    expect(find.text('Password changed'), findsOneWidget);
    final login = demoLogins[Role.support]!;
    expect(app.backend.engine.signIn(login, 'three blue boats').id, app.me.id);
    expect(() => app.backend.engine.signIn(login, demoPassword), throwsA(isA<AppFault>()));
  });

  testWidgets('about says what is kept where, and credits the map', (tester) async {
    final opened = <Uri>[];
    final before = Launch.opener;
    Launch.opener = (uri, _) async {
      opened.add(uri);
      return true;
    };
    addTearDown(() => Launch.opener = before);
    final app = await startApp(tester, role: Role.rider, path: Paths.about);
    expect(find.textContaining('not medical advice'), findsOneWidget);
    expect(
      find.textContaining(
        '$appName is not a medical device and does not diagnose, treat, cure, or prevent any '
        'medical condition.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('None of it is sent anywhere'), findsOneWidget);
    // Tapped or dragged, the capsule comes together again and the page stays where it is.
    await tester.tap(find.bySemanticsLabel('The $appName capsule'));
    await app.settle();
    await tester.drag(find.bySemanticsLabel('The $appName capsule'), const Offset(60, -60));
    await app.settle();
    expect(tester.getTopLeft(find.bySemanticsLabel('The $appName capsule')).dy, greaterThan(90));
    await tap(app, find.text('Map data'));
    expect(opened.single, Uri.parse(MapStyle.licence));
    await tap(app, find.text('Open-source licences'));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  group('a real pharmacy', () {
    late HttpServer server;

    Future<TestApp> open(
      WidgetTester tester, {
      Role? role,
      String path = Paths.signIn,
      Edition? edition,
    }) async {
      // The test binding answers every request itself unless it is told not to.
      HttpOverrides.global = null;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) {
          request.response
            ..headers.contentType = ContentType.json
            ..write('{"app": "medicine-app", "protocol": 1, "name": "Asha Medicals"}')
            ..close();
        });
      });
      addTearDown(() => server.close(force: true));
      return startApp(tester, role: role, path: path, edition: edition);
    }

    testWidgets('is found, joined and left again', (tester) async {
      final app = await open(tester);
      await tap(app, find.text('Connect to your pharmacy'));
      await type(tester, 'Address', '127.0.0.1:${server.port}');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.textContaining('Looking for it'), findsOneWidget);
      await outside(tester, () => find.text('Connect to Asha Medicals').evaluate().isNotEmpty);
      await app.settle();
      // Another address is another pharmacy.
      await type(tester, 'Address', '127.0.0.1:${server.port}/');
      expect(find.text('Find the pharmacy'), findsOneWidget);
      await tester.tap(find.text('Find the pharmacy'));
      await outside(tester, () => find.text('Connect to Asha Medicals').evaluate().isNotEmpty);
      await app.settle();
      await tester.tap(find.text('Connect to Asha Medicals'));
      await outside(tester, () => settings(app).serverName == 'Asha Medicals');
      await app.settle(2400);
      expect(app.path, Paths.signIn);
      expect(find.byType(RoleDoor), findsNothing);
      expect(field('Phone number or email'), findsOneWidget);

      await tap(app, find.text('Change the pharmacy, or go back to the demo'));
      expect(find.text('You are connected to Asha Medicals.'), findsOneWidget);
      await tester.tap(find.text('Go back to the demo'));
      await outside(tester, () => settings(app).server.isEmpty);
      await app.settle(2400);
      expect(find.byType(RoleDoor), findsWidgets);
      // The harness only knows the demo it started with.
      await tester.pumpWidget(const SizedBox());
      app.container.read(backendProvider).dispose().ignore();
    });

    testWidgets('without https is explained by an app from a store, and not joined', (
      tester,
    ) async {
      final app = await open(tester, edition: Edition(forStore: true));
      await tap(app, find.text('Connect to your pharmacy'));
      await type(tester, 'Address', '127.0.0.1:${server.port}');
      await tester.tap(find.text('Find the pharmacy'));
      final why = find.textContaining('To keep you safe, the app did not connect.');
      await outside(tester, () => why.evaluate().isNotEmpty);
      await app.settle();
      expect(find.text('Find the pharmacy'), findsOneWidget);
      expect(find.text('Connect to Asha Medicals'), findsNothing);
      expect(settings(app).server, isEmpty);
    });

    testWidgets('that does not answer is explained under the address', (tester) async {
      final app = await open(tester, role: Role.customer, path: Paths.settings);
      await tap(app, find.text('Connect to your pharmacy'));
      await tester.tap(find.text('Find the pharmacy'));
      await app.settle(600);
      final before = tester.widget<AppField>(find.byType(AppField).last).forceErrorText;
      expect(before, isNotNull, reason: 'nothing was typed');
      final port = server.port;
      await tester.runAsync(() => server.close(force: true));
      await type(tester, 'Address', '127.0.0.1:$port');
      expect(tester.widget<AppField>(find.byType(AppField).last).forceErrorText, isNull);
      await tester.tap(find.text('Find the pharmacy'));
      await outside(
        tester,
        () => tester.widget<AppField>(find.byType(AppField).last).forceErrorText != null,
      );
      expect(settings(app).server, isEmpty);
      expect(app.container.read(sessionProvider), isNotNull);
    });
  });
}
