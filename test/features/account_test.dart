import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/account/widgets/balance_capsule.dart';
import 'package:pharmacy/features/account/widgets/folds.dart';
import 'package:pharmacy/features/account/widgets/purse.dart';
import 'package:pharmacy/features/account/widgets/role_card.dart';
import 'package:pharmacy/features/common/living_list.dart';
import 'package:pharmacy/features/common/order_choice.dart';
import 'package:pharmacy/features/common/role_switch.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

const _ananya = 'usr_ananya';

/// A round button, by what it says to a screen reader.
Finder iconFor(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

/// Needs a moment to save anything.
final class _SlowServer extends PharmacyServer {
  _SlowServer(super.inner);

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    final answer = await inner.call(method, args);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    return answer;
  }
}

extension on TestApp {
  /// Goes over from the demo to a pharmacy's own server.
  Future<void> connect([Role? role = Role.customer]) => connectTo(PharmacyServer.new, role);

  AppSettings get settings => container.read(settingsProvider);

  /// Makes the letters of the app as large or as small as the settings can.
  Future<void> letters(double size) async {
    container.read(settingsProvider.notifier).change((s) => s.copyWith(textScale: size));
    await settle();
  }

  /// Brings something into the middle of the screen and taps it.
  Future<void> press(Finder what) async {
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(AppPage).last, const Offset(0, -260));
      await settle(300);
    }
    final target = what.first;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
      await settle(200);
    }
    await tester.tap(target);
    await settle();
  }

  Future<void> pressText(String words) => press(find.text(words));

  Future<void> pressIcon(String label) => press(iconFor(label));

  Future<void> type(String field, String words) async {
    final target = find.widgetWithText(AppField, field);
    Scrollable.ensureVisible(tester.element(target.first), alignment: 0.5).ignore();
    await settle(200);
    await tester.enterText(
      find.descendant(of: target.first, matching: find.byType(EditableText)),
      words,
    );
    await settle(300);
  }

  Address address(String id) => all.get(Col.addresses, id);
  Iterable<Address> get addresses => all.all(Col.addresses).where((a) => a.userId == _ananya);
  int balance(LedgerKind kind) => balanceOf(all, _ananya, kind);
}

void main() {
  Future<TestApp> customer(
    WidgetTester tester, [
    String path = Paths.customerAccount,
    void Function(Db db)? prepare,
  ]) => startApp(tester, role: Role.customer, path: path, prepare: prepare);

  group('every page', () {
    const pages = [
      Paths.customerAccount,
      Paths.customerWallet,
      '${Paths.customerWallet}?show=points',
      Paths.addresses,
      Paths.newAddress,
      '/c/address/adr_home',
      '/c/address/gone',
      Paths.family,
      Paths.invite,
      Paths.help,
      Paths.notices,
      Paths.profile,
      Paths.password,
      Paths.settings,
      Paths.about,
      Paths.privacy,
      Paths.terms,
    ];

    /// Names and amounts as long as they get in life.
    void stretch(Db db) {
      const long = 'Venkatanarasimharajuvaripeta Subrahmanyam';
      final me = db.get(Col.users, _ananya);
      db
        ..put(
          Col.users,
          me.copyWith(
            name: long,
            patients: [for (final p in me.patients) p.copyWith(name: '$long ${p.name}')],
          ),
        )
        ..put(
          Col.addresses,
          db.get(Col.addresses, 'adr_work').copyWith(label: 'The office behind the station'),
        );
      // ₹1,28,450.50 in all, in the largest amounts the pharmacy can give at once.
      for (var i = 0; i < 26; i++) {
        db.put(
          Col.ledger,
          LedgerEntry(
            id: 'led_much_$i',
            userId: _ananya,
            kind: LedgerKind.wallet,
            amount: 494040,
            title: 'Refund for a very large order of equipment',
            at: DateTime(2026, 6, 18, 9, i),
          ),
        );
      }
    }

    for (final (name, size, text, dark) in const [
      ('a small phone with large text', Size(320, 640), 2.0, true),
      ('a phone', Size(390, 844), 1.0, false),
      ('a tablet', Size(834, 1112), 1.3, false),
    ]) {
      testWidgets('fits $name from top to bottom', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          size: size,
          text: text,
          dark: dark,
          prepare: stretch,
        );
        for (final path in pages) {
          await app.go(Paths.customerHome);
          await app.go(path);
          final page = find.byType(AppPage).last;
          for (var i = 0; i < 12; i++) {
            expect(tester.takeException(), isNull, reason: '$path, $i screens down');
            await tester.dragFrom(
              tester.getBottomLeft(page) + const Offset(8, -140),
              Offset(0, -size.height * 0.5),
            );
            await app.settle(200);
          }
        }
      });
    }

    testWidgets('can be used by touch and by ear', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await startApp(tester, role: Role.customer, lessMotion: true);
      for (final path in pages) {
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

  group('account', () {
    testWidgets('every row leads where it says', (tester) async {
      // On a phone as long as the page, so that no row is forgotten here.
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerAccount,
        size: const Size(390, 1500),
      );
      const rows = {
        'Ananya Rao': Paths.profile,
        'Addresses': Paths.addresses,
        'Family': Paths.family,
        'Invite friends': Paths.invite,
        'Settings': Paths.settings,
        'Help': Paths.help,
      };
      for (final MapEntry(key: row, value: path) in rows.entries) {
        await app.pressText(row);
        expect(app.path, path, reason: row);
        app.router.pop();
        await app.settle();
      }
      expect(find.byType(PanelRow), findsNWidgets(rows.length), reason: 'And one to sign out.');
    });

    testWidgets('the bell is in the corner, as on the home page', (tester) async {
      final app = await customer(tester);
      final news = app.container.read(unreadNoticesProvider);
      expect(news, greaterThan(0));
      await app.press(find.bySemanticsLabel('Notifications, $news new'));
      expect(app.path, Paths.notices);
    });

    testWidgets('each half of the capsule opens its side of the wallet', (tester) async {
      final app = await customer(tester);
      expect(find.byType(BalanceCapsule), findsOne);
      await app.press(find.text('Points'));
      expect(find.textContaining('Worth ₹'), findsOne);
      app.router.pop();
      await app.settle();
      await app.press(find.text('Wallet'));
      expect(find.text('Wallet balance'), findsOne);
    });

    testWidgets('help begins with the order that is on its way', (tester) async {
      final app = await customer(tester, Paths.help);
      expect(
        tester.getTopLeft(find.text('Help with P-1440')).dy,
        lessThan(tester.getTopLeft(find.text('Call')).dy),
      );
      await app.pressText('Help with P-1440');
      await app.pressText('Order is late');
      expect(app.path, startsWith('/chat/'));
      final thread = app.all.get(Col.threads, app.path.split('/').last);
      expect(thread.orderNumber, 'P-1440');
    });

    testWidgets('help names no order when none is on its way', (tester) async {
      await customer(tester, Paths.help, (db) {
        final open = db.all(Col.orders).where((o) => o.number == 'P-1440').single;
        db.put(Col.orders, open.copyWith(status: OrderStatus.delivered));
      });
      expect(find.textContaining('Help with'), findsNothing);
    });

    testWidgets('counts what is waiting', (tester) async {
      final app = await customer(tester);
      final ticket = app.all.all(Col.threads).firstWhere((t) => t.kind == ThreadKind.support);
      app
        ..as('usr_farah', 'sendMessage', {'id': ticket.id, 'text': 'Did the strip arrive?'})
        ..as(_ananya, 'readNotices');
      await tester.drag(find.byType(AppPage), const Offset(0, -500));
      await app.settle();
      expect(find.bySemanticsLabel('Help\n1 new'), findsOne);
    });

    testWidgets('signs out without a question in the demo', (tester) async {
      final app = await customer(tester);
      expect(find.text('Switch role', skipOffstage: false), findsOne);
      await app.pressText('Sign out');
      await app.settle(2500);
      expect(app.container.read(sessionProvider), isNull);
      expect(app.path, Paths.signIn);
    });

    testWidgets('on a real account it says that reminders will stop', (tester) async {
      final app = await customer(tester);
      await app.connect();
      await app.go(Paths.customerAccount);
      await tester.drag(find.byType(AppPage), const Offset(0, -900));
      await app.settle();
      expect(find.text('Switch role'), findsNothing);
      expect(find.text('Reset demo'), findsNothing);
      await app.pressText('Sign out');
      expect(find.text('Reminders will stop on this phone.'), findsOne);
      await tester.tap(find.text('Cancel'));
      await app.settle();
      expect(app.container.read(sessionProvider), isNotNull);
      await app.pressText('Sign out');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Sign out'));
      await app.settle(2500);
      expect(app.container.read(sessionProvider), isNull);
    });
  });

  group('the roles of the demo', () {
    const pages = {
      Role.customer: Paths.customerAccount,
      Role.shopkeeper: Paths.shopMore,
      Role.rider: Paths.riderAccount,
      Role.admin: Paths.adminMore,
      Role.support: Paths.supportAccount,
    };

    Finder name(Role role) =>
        find.descendant(of: find.byType(RoleStrip), matching: find.text(role.label));

    Finder tile(Role role) => find.ancestor(of: name(role), matching: find.byType(Pressable)).first;

    for (final MapEntry(key: here, value: path) in pages.entries) {
      testWidgets('are all on the page of the ${here.name}, with their full names', (tester) async {
        final app = await startApp(tester, role: here, path: path, size: const Size(360, 780));
        for (final (size, _) in [Letters.choices.first, Letters.choices.last]) {
          await app.letters(size);
          await app.press(find.text('Reset demo'));
          expect(find.text('Orders, messages and changes will be\u00A0deleted.'), findsOne);
          await tester.tap(find.text('Cancel'));
          await app.settle();
          for (final role in Role.values) {
            expect(tester.widget<Pressable>(tile(role)).selected, role == here);
            final box = tester.getRect(tile(role)), words = tester.getRect(name(role));
            expect(words.left, greaterThan(box.left), reason: '${role.label} at $size');
            expect(words.right, lessThan(box.right), reason: '${role.label} at $size');
            expect(tester.renderObject<RenderParagraph>(name(role)).didExceedMaxLines, isFalse);
          }
        }
      });
    }

    testWidgets('are one tap away from each other', (tester) async {
      final app = await customer(tester);
      await app.press(name(Role.support));
      await app.settle(2400);
      expect(app.me.role, Role.support);
      expect(app.path, Paths.supportHome);
    });

    testWidgets('go back to their first day, but only after a yes', (tester) async {
      final app = await customer(tester);
      app.as(_ananya, 'updateProfile', {'name': 'Someone Else'});
      await app.pressText('Reset demo');
      await tester.tap(find.text('Cancel'));
      await app.settle();
      expect(app.me.name, 'Someone Else');
      await app.pressText('Reset demo');
      await tester.tap(find.text('Reset'));
      await app.settle(600);
      // The first day is made on a thread of its own.
      for (var i = 0; i < 200 && app.all.find(Col.users, _ananya)?.name != 'Ananya Rao'; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await app.settle(2000);
      expect(app.all.get(Col.users, _ananya).name, 'Ananya Rao');
      expect(app.path, Paths.signIn);
    });
  });

  group('settings', () {
    /// On a phone as long as the page, so that all of it is there.
    Future<TestApp> open(
      WidgetTester tester, {
      Role role = Role.customer,
      bool real = false,
      bool calm = true,
    }) async {
      final app = await startApp(
        tester,
        role: role,
        path: Paths.settings,
        size: const Size(390, 1900),
        lessMotion: calm,
      );
      if (real) {
        await app.connect(role);
        await app.go(Paths.settings);
      }
      return app;
    }

    const demo = [
      'Dose language',
      'Reduce motion',
      'Vibration',
      'Hide medicine names',
      'Privacy policy',
      'Terms of use',
      'Delete account',
      'About $appName',
    ];
    for (final (who, role, real, rows) in [
      ('a customer in the demo', Role.customer, false, demo),
      (
        'a customer of a real pharmacy',
        Role.customer,
        true,
        [...demo.take(6), 'Change password', ...demo.skip(6)],
      ),
      (
        'staff in the demo',
        Role.shopkeeper,
        false,
        [...demo.take(6).skip(1), 'Sign out', ...demo.skip(6)],
      ),
      (
        'staff of a real pharmacy',
        Role.rider,
        true,
        [...demo.take(6).skip(1), 'Change password', 'Sign out', ...demo.skip(6)],
      ),
    ]) {
      testWidgets('have nothing that $who does not need', (tester) async {
        await open(tester, role: role, real: real);
        expect([
          for (final row in tester.widgetList<PanelRow>(find.byType(PanelRow))) row.title,
        ], rows);
      });
    }

    testWidgets('every switch does what it says', (tester) async {
      final app = await open(tester);
      final before = app.settings;
      expect(before.lessMotion, isTrue);
      for (final (title, read) in <(String, bool Function(AppSettings))>[
        ('Reduce motion', (s) => s.lessMotion),
        ('Vibration', (s) => s.haptics),
        ('Hide medicine names', (s) => s.privateAlerts),
      ]) {
        await app.pressText(title);
        expect(read(app.settings), !read(before), reason: title);
        await app.pressText(title);
        expect(read(app.settings), read(before), reason: '$title, back again');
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
        expect(find.text('On in your phone settings'), findsOne);
        await app.pressText('Reduce motion');
        expect(app.settings.lessMotion, isFalse);
      });
    }

    testWidgets('the words grow under the finger, and the app follows when it lets go', (
      tester,
    ) async {
      final app = await open(tester);
      final slider = tester.getRect(find.byType(Slider));
      // The first one only keeps the room.
      final sample = find.text('Order on the way').last;
      final before = tester.getSize(sample).height;
      final finger = await tester.startGesture(
        Offset(slider.left + slider.width / 4, slider.center.dy),
      );
      await finger.moveTo(slider.centerRight - const Offset(4, 0));
      await app.settle(400);
      expect(app.settings.textScale, 1, reason: 'only the sample has changed so far');
      expect(find.text('Largest'), findsOne);
      expect(tester.getSize(sample).height, greaterThan(before));
      expect(tester.getRect(find.byType(Slider)), slider, reason: 'it stays under the finger');
      await finger.up();
      await app.settle(400);
      expect(app.settings.textScale, Letters.choices.last.$1);
    });

    testWidgets('each of the five letters stands above its size', (tester) async {
      final app = await open(tester);
      final letters = find.text('A');
      expect(letters, findsNWidgets(Letters.choices.length));
      for (final (i, (size, name)) in Letters.choices.indexed) {
        await tester.tap(letters.at(i));
        await app.settle(400);
        expect(app.settings.textScale, size);
        expect(find.text(name), findsOne);
        // The slider thinks the same of the place below it.
        final below = Offset(
          tester.getCenter(letters.at(i)).dx,
          tester.getCenter(find.byType(Slider)).dy,
        );
        await tester.tapAt(below);
        await app.settle(400);
        expect(app.settings.textScale, size, reason: 'below the letter for $name');
      }
    });
  });

  group('deleting the account', () {
    void nothingOpen(Db db) => db
        .all(Col.orders)
        .where((o) => o.status.isOpen)
        .toList()
        .forEach((o) => db.remove(Col.orders, o.id));

    Future<TestApp> open(
      WidgetTester tester, {
      Role role = Role.customer,
      bool real = false,
      void Function(Db db)? prepare,
    }) async {
      final app = await startApp(
        tester,
        role: role,
        path: Paths.settings,
        lessMotion: true,
        prepare: prepare,
      );
      if (real) {
        await app.connect(role);
        await app.go(Paths.settings);
      }
      await app.pressText('Delete account');
      expect(find.text('Delete account?'), findsOne);
      return app;
    }

    /// The button of the sheet, and not the row on the page behind it.
    final button = find.widgetWithText(CapsuleButton, 'Delete account');

    testWidgets('says what goes and what stays, and does it', (tester) async {
      final app = await open(tester, prepare: nothingOpen);
      expect(find.textContaining('messages and reviews'), findsOne);
      expect(find.text('Kept by law'), findsOne);
      expect(find.textContaining(RegExp(r'^₹623 and \d+ points will be lost$')), findsOne);
      expect(find.byType(PasswordField), findsNothing, reason: 'the demo knows no passwords');
      await tester.tap(find.text('Cancel'));
      await app.settle();
      expect(app.all.find(Col.users, _ananya), isNotNull);
      await app.pressText('Delete account');
      await tester.tap(button);
      await app.settle(1600);
      expect(app.path, Paths.signIn);
      expect(find.text('Account deleted'), findsOne);
      expect(app.all.find(Col.users, _ananya), isNull);
    });

    testWidgets('takes the password at a real pharmacy', (tester) async {
      final app = await open(tester, real: true, prepare: nothingOpen);
      expect(tester.widget<CapsuleButton>(button).onPressed, isNull);
      await app.type('Password', 'something else');
      await tester.tap(button);
      await app.settle(1600);
      expect(find.text('Wrong password.'), findsOne);
      expect(app.all.find(Col.users, _ananya), isNotNull);
      await app.type('Password', demoPassword);
      await tester.tap(button);
      await app.settle(1600);
      expect(app.path, Paths.signIn);
      expect(app.all.find(Col.users, _ananya), isNull);
    });

    testWidgets('waits for an open order, and leads there', (tester) async {
      final app = await open(tester);
      expect(find.text('Open order'), findsOne);
      expect(button, findsNothing);
      await tester.tap(find.text('View orders'));
      await app.settle();
      expect(app.path, Paths.customerOrders);
    });

    testWidgets('leaves the name of staff in the records', (tester) async {
      final app = await open(tester, role: Role.support);
      final id = app.me.id;
      expect(find.text('Your name in shop records'), findsOne);
      await tester.tap(button);
      await app.settle(1600);
      expect(app.path, Paths.signIn);
      expect(app.all.find(Col.users, id), isNull);
    });

    testWidgets('tells a rider what has to be settled first', (tester) async {
      final app = await open(tester, role: Role.rider);
      expect(find.text('Do this first'), findsOne);
      await tester.tap(button);
      await app.settle(1600);
      expect(app.path, Paths.settings);
      expect(
        find.textContaining(RegExp('^Return P-|^Deposit the |^The shop still owes you')),
        findsOne,
      );
      expect(app.all.find(Col.users, app.me.id), isNotNull);
    });
  });

  group('about', () {
    /// On a phone as long as the page, so that all of it is there.
    Future<TestApp> open(WidgetTester tester, {bool real = false}) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.about,
        size: const Size(390, 3600),
      );
      if (real) {
        await app.connect();
        await app.go(Paths.about);
      }
      return app;
    }

    for (final real in [false, true]) {
      testWidgets(
        'shows what the app does for each role, ${real ? 'at a pharmacy' : 'as a demo'}',
        (tester) async {
          await open(tester, real: real);
          expect(find.text('Version $appVersion'), findsOne);
          expect([
            for (final card in tester.widgetList<RoleCard>(find.byType(RoleCard))) card.role,
          ], Role.values);
          for (final role in Role.values) {
            expect(find.text(role.label), findsOne);
          }
          expect(find.text('Demo app'), real ? findsNothing : findsOne);
          // Word for word what both stores ask for.
          expect(
            find.textContaining(
              '$appName is not a medical device and does not diagnose, treat, cure, or prevent any '
              'medical condition.',
            ),
            findsOne,
          );
        },
      );
    }

    testWidgets('credits the map together with the licences', (tester) async {
      final app = await open(tester);
      await app.pressText('Licences');
      expect(find.byType(LicensePage), findsOne);
      expect(find.textContaining(MapStyle.credit), findsOne);
      expect(find.textContaining(MapStyle.licence), findsOne);
    });

    testWidgets('the capsule comes together again, and the page stays where it is', (tester) async {
      final app = await customer(tester, Paths.about);
      final capsule = find.bySemanticsLabel('The $appName capsule');
      final before = tester.getRect(capsule);
      await tester.tap(capsule);
      await app.settle();
      await tester.drag(capsule, const Offset(60, -60));
      await app.settle();
      expect(tester.getRect(capsule), before);
    });
  });

  group('the pages of the law', () {
    testWidgets('open one part at a time, and shut it again', (tester) async {
      final app = await customer(tester, Paths.terms);
      final parts = tester.widget<Folds>(find.byType(Folds)).all;
      expect(find.byType(Points), findsNothing);
      for (final part in parts) {
        await app.pressText(part.title);
        expect(find.byType(Points), findsOne, reason: part.title);
        await app.pressText(part.title);
        expect(find.byType(Points), findsNothing, reason: part.title);
      }
    });

    testWidgets('say in the demo that it is one, and name a real pharmacy', (tester) async {
      final app = await startApp(tester);
      await app.push(Paths.privacy);
      expect(find.textContaining('stays on this phone, even your mobile number'), findsOne);
      await app.push(Paths.terms);
      expect(find.textContaining('Nothing is sold'), findsOne);

      await app.connect();
      final shop = app.all.shop;
      await app.go(Paths.terms);
      expect(find.textContaining('${shop.name} is the seller.'), findsOne);
      await app.go(Paths.privacy);
      expect(find.textContaining('${shop.name}, the pharmacy you are connected to'), findsOne);
      await tester.dragUntilVisible(
        find.text('Version $appVersion'),
        find.byType(CustomScrollView).last,
        const Offset(0, -400),
      );
      expect(find.text('Contact'), findsOne);
      expect(find.text(shop.email), findsOne);
    });
  });

  group('the largest letters on a small phone', () {
    /// Opens a page on a phone that is as long as the page.
    Future<void> open(WidgetTester tester, String path) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: path,
        size: const Size(360, 4000),
      );
      await app.letters(Letters.choices.last.$1);
    }

    /// Checks that all [words] have the room they need, so that none of them breaks.
    void expectOneLineEach(WidgetTester tester, Finder words) {
      expect(words, findsWidgets);
      for (final text in tester.renderObjectList<RenderParagraph>(words)) {
        expect(
          text.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(text.constraints.maxWidth),
          reason: text.text.toPlainText(),
        );
      }
    }

    testWidgets('leave what a role can do on one line each', (tester) async {
      await open(tester, Paths.about);
      expectOneLineEach(
        tester,
        find.descendant(of: find.byType(RoleCard), matching: find.byType(Text)),
      );
    });

    for (final path in [Paths.help, Paths.privacy, Paths.terms]) {
      testWidgets('leave the headings of $path on one line each', (tester) async {
        await open(tester, path);
        expectOneLineEach(
          tester,
          find.descendant(of: find.byType(Folds), matching: find.byType(Text)),
        );
      });
    }

    testWidgets('leave the steps of an invitation beside each other', (tester) async {
      await open(tester, Paths.invite);
      const steps = ['Share code', 'They join', 'They order'];
      final places = [
        // The first one is also what the button says.
        for (final step in steps) tester.getRect(find.text(step).first),
      ];
      for (final (i, step) in steps.indexed) {
        expectOneLineEach(tester, find.text(step));
        if (i > 0) expect(places[i].left - places[i - 1].right, greaterThanOrEqualTo(12));
      }
    });
  });

  group('the profile', () {
    testWidgets('is saved, and the initials follow', (tester) async {
      final app = await customer(tester);
      await app.push(Paths.profile);
      expect(find.text('AR'), findsOne);
      await tester.tap(find.text('Save'));
      await app.settle(400);
      expect(app.path, Paths.profile, reason: 'there is nothing to save yet');
      await app.type('Full name', 'Zoya Khan');
      expect(find.text('ZK'), findsOne);
      await app.type('Email (optional)', '');
      await app.pressText('Save');
      expect(app.path, Paths.customerAccount);
      expect(app.me.name, 'Zoya Khan');
      expect(app.me.email, isNull);
    });

    testWidgets('says what a new number means, and nothing about the old one', (tester) async {
      final app = await customer(tester, Paths.profile);
      const news = 'You will sign in with this number';
      expect(find.text(news), findsNothing);
      await app.type('Mobile number', '55501 22222');
      expect(find.text(news), findsOne);
      await app.type('Mobile number', app.me.phone);
      expect(find.text(news), findsNothing);
    });
  });

  testWidgets('a new password replaces the old one', (tester) async {
    final app = await startApp(tester, role: Role.support);
    await app.push(Paths.password);
    await app.pressText('Save');
    expect(find.text('Enter your password.'), findsOne);
    expect(find.text('At least 6 characters.'), findsOne);
    await app.type('Current password', 'something else');
    await app.type('New password', 'three blue boats');
    await app.pressText('Save');
    expect(find.text('Your current password is wrong.'), findsOne);
    await app.type('Current password', demoPassword);
    await app.type('New password', demoPassword);
    await app.pressText('Save');
    expect(find.text('That is your current password. Choose a new one.'), findsOne);
    await app.type('New password', 'three blue boats');
    await app.pressText('Save');
    expect(app.path, Paths.supportHome);
    expect(find.text('Password changed'), findsOne);
    final login = demoLogins[Role.support]!;
    expect(app.backend.engine.signIn(login, 'three blue boats').id, app.me.id);
    expect(() => app.backend.engine.signIn(login, demoPassword), throwsA(isA<AppFault>()));
  });

  group('wallet', () {
    testWidgets('demo money drops in and the figure follows', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      final before = app.balance(LedgerKind.wallet);
      Money shown() => tester.widget<RollingMoney>(find.byType(RollingMoney)).value;
      expect(shown(), Money(before));
      await tester.tap(find.widgetWithText(CapsuleButton, '₹500'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(app.balance(LedgerKind.wallet), before + 50000);
      expect(shown(), Money(before), reason: 'No coin has landed yet.');
      await app.settle(2000);
      expect(shown(), Money(before + 50000));
      expect(find.textContaining('Today, '), findsOne);
      expect(find.text('+₹500'), findsOne);
    });

    testWidgets('money that leaves while coins still fall is counted too', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      final before = app.balance(LedgerKind.wallet);
      Money shown() => tester.widget<RollingMoney>(find.byType(RollingMoney)).value;
      await tester.tap(find.widgetWithText(CapsuleButton, '₹1,000'));
      await app.settle(700);
      expect(shown(), Money(before + 100000), reason: 'The first coins are down.');
      // The same person pays for an order on another phone.
      final now = app.container.read(clockProvider)();
      app.as(
        _ananya,
        'placeOrder',
        OrderDraft(
          items: const [CartItem(productId: 'vitamin-c-500', qty: 2)],
          addressId: 'adr_home',
          slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
          payMethod: PayMethod.wallet,
        ).toJson(),
      );
      await app.settle(2000);
      expect(app.balance(LedgerKind.wallet), lessThan(before + 100000));
      expect(shown(), Money(app.balance(LedgerKind.wallet)));
    });

    testWidgets('without motion the figure is right at once', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerWallet,
        lessMotion: true,
      );
      final before = app.balance(LedgerKind.wallet);
      await tester.tap(find.widgetWithText(CapsuleButton, '₹100'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, Money(before + 10000));
      await app.settle();
    });

    testWidgets('a real pharmacy never offers pretend money', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      expect(find.text('Add demo money'), findsOne);
      await app.connect();
      await app.go(Paths.customerWallet);
      expect(find.text('Add demo money'), findsNothing);
      await app.pressText('Invite friends');
      expect(app.path, Paths.invite);
    });

    testWidgets('points show what they are worth and only their own history', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      await tester.tap(find.bySemanticsLabel('Points'));
      await app.settle();
      expect(find.text('Worth ₹58 at checkout'), findsOne);
      expect(find.text('2 points per ₹100'), findsOne);
      expect(find.textContaining('Refund for'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'Earned on P-1419[\s\S]*\+2 points')), findsOne);
      await app.pressText('Earned on P-1419');
      expect(app.path, startsWith('/c/order/'));
    });

    testWidgets('starts empty and says so', (tester) async {
      await customer(tester, Paths.customerWallet, (db) {
        for (final e in db.all(Col.ledger).where((e) => e.userId == _ananya).toList()) {
          db.remove(Col.ledger, e.id);
        }
      });
      expect(tester.widget<Purse>(find.byType(Purse)).money, Money.zero);
      expect(find.text('Refunds are added here'), findsOne);
      expect(find.text('No transactions yet'), findsOne);
    });
  });

  group('addresses', () {
    testWidgets('say which one is too far away, the default one first', (tester) async {
      await customer(tester, Paths.addresses, (db) {
        final work = db.get(Col.addresses, 'adr_work');
        db.put(Col.addresses, work.copyWith(at: const GeoPoint(13.2, 77.7)));
      });
      expect(find.text('Default'), findsOne);
      expect(find.text('Outside our delivery area'), findsOne);
      expect(
        tester.getTopLeft(find.text('Home')).dy,
        lessThan(tester.getTopLeft(find.text('Amma')).dy),
      );
    });

    testWidgets('another one can be chosen', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressIcon('More for Work');
      await app.pressText('Set as default');
      expect(app.address('adr_work').isDefault, isTrue);
      expect(app.address('adr_home').isDefault, isFalse);
      expect(
        tester.getTopLeft(find.text('Work')).dy,
        lessThan(tester.getTopLeft(find.text('Home')).dy),
      );
    });

    testWidgets('a deleted one comes back as it was, also from another page', (tester) async {
      final app = await customer(tester, Paths.addresses);
      app.container
          .read(cartProvider.notifier)
          .change((c) => c.copyWith(addressId: () => 'adr_home'));
      await app.pressIcon('More for Home');
      await app.pressText('Delete');
      expect(app.all.find(Col.addresses, 'adr_home'), isNull);
      expect(find.text('Home'), findsNothing);
      await app.go(Paths.customerAccount);
      await tester.tap(find.text('Undo'));
      await app.settle();
      final back = app.addresses.singleWhere((a) => a.label == 'Home');
      expect(back.isDefault, isTrue);
      expect(back.line1, startsWith('Flat 3B, Jasmine Court'));
      expect(app.container.read(cartProvider).addressId, back.id);
    });

    testWidgets('the first one is asked for', (tester) async {
      final app = await customer(tester, Paths.addresses, (db) {
        for (final a in db.all(Col.addresses).where((a) => a.userId == _ananya).toList()) {
          db.remove(Col.addresses, a.id);
        }
      });
      expect(find.text('No addresses yet'), findsOne);
      await app.pressText('Add address');
      expect(app.path, Paths.newAddress);
    });
  });

  group('one address', () {
    Future<void> dragMap(TestApp app, [Offset by = const Offset(-80, 100)]) async {
      await app.tester.drag(find.byType(PlacePicker), by);
      await app.settle();
    }

    for (final (name, size, text) in const [
      ('a phone', Size(390, 844), 1.0),
      ('a small phone with large text', Size(320, 640), 2.0),
    ]) {
      testWidgets('says below the button what happens to the location, on $name', (tester) async {
        await startApp(tester, role: Role.customer, path: Paths.newAddress, size: size, text: text);
        final words = tester.getRect(find.text('Used once, to place the pin'));
        expect(words.top, greaterThan(tester.getRect(find.byType(MapPill)).bottom));
        // Nobody has to scroll for it.
        final foot = tester.getRect(find.widgetWithText(CapsuleButton, 'Save address'));
        expect(words.bottom, lessThan(foot.top));
      });
    }

    testWidgets('needs a place and the words to find it', (tester) async {
      final app = await customer(tester, Paths.addresses);
      final before = app.addresses.length;
      await app.pressText('Add address');
      await app.pressText('Save address');
      expect(find.text('Enter the flat or house number.'), findsOne);
      expect(find.text('The pin is still at the pharmacy'), findsOne);
      await dragMap(app);
      expect(find.text('The pin is still at the pharmacy'), findsNothing);
      expect(find.textContaining('from the pharmacy'), findsOne);
      await app.type('Save as', 'Gym');
      await app.type('Flat, floor, building', '12, Second floor');
      await app.type('PIN code', '56003');
      await app.pressText('Save address');
      expect(find.text('A PIN code has 6 digits.'), findsOne);
      expect(app.addresses, hasLength(before));
      await app.type('PIN code', '560038');
      await app.pressText('Save address');
      expect(app.path, Paths.addresses);
      final saved = app.addresses.singleWhere((a) => a.label == 'Gym');
      expect(saved.city, 'Bengaluru');
      expect(saved.recipient, 'Ananya Rao');
      expect(phoneKey(saved.phone), phoneKey(app.me.phone));
      expect(saved.at.kmTo(app.all.shop.at), greaterThan(0.1), reason: 'It is where the pin is.');
      expect(app.container.read(cartProvider).addressId, isNot(saved.id));
    });

    testWidgets('added on the way to paying, this order goes there', (tester) async {
      final app = await customer(tester, Paths.customerHome);
      await app.push(Paths.cart);
      await app.push(Paths.newAddress);
      await dragMap(app);
      await app.type('Save as', 'Hotel');
      await app.type('Flat, floor, building', 'Room 12');
      await app.type('PIN code', '560038');
      await app.pressText('Save address');
      expect(app.path, Paths.cart);
      final saved = app.addresses.singleWhere((a) => a.label == 'Hotel');
      expect(app.container.read(cartProvider).addressId, saved.id);
    });

    testWidgets('keeps what was there and what is changed', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressText('Home');
      expect(app.path, Paths.address('adr_home'));
      final before = app.address('adr_home');
      await app.type('Landmark (optional)', 'Blue gate');
      await app.pressText('Save address');
      expect(app.path, Paths.addresses);
      expect(app.address('adr_home'), isNot(same(before)));
      expect(app.address('adr_home').landmark, 'Blue gate');
      expect(app.address('adr_home').at, before.at);
      expect(app.address('adr_home').isDefault, isTrue);
    });

    testWidgets('asks before changes are lost', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressText('Home');
      await app.type('Landmark (optional)', 'Blue gate');
      await app.pressIcon('Back');
      expect(find.text('Leave without saving?'), findsOne);
      await tester.tap(find.text('Keep editing'));
      await app.settle();
      expect(app.path, Paths.address('adr_home'));
      await app.pressIcon('Back');
      await tester.tap(find.text('Leave'));
      await app.settle();
      expect(app.path, Paths.addresses);
      expect(app.address('adr_home').landmark, isNot('Blue gate'));
    });

    testWidgets('may be out of reach, and says so', (tester) async {
      final app = await customer(tester, Paths.addresses, (db) {
        final home = db.get(Col.addresses, 'adr_home');
        db.put(Col.addresses, home.copyWith(at: GeoPoint(db.shop.at.lat + 0.0715, db.shop.at.lng)));
      });
      await app.pressText('Home');
      expect(find.text('We deliver here'), findsOne);
      await dragMap(app, const Offset(0, 160));
      expect(find.textContaining('We deliver up to 8 km'), findsOne);
      await app.pressText('Save address');
      expect(app.all.shop.delivers(app.address('adr_home').at), isFalse);
    });

    testWidgets('explains a refusal and keeps what was typed', (tester) async {
      final app = await customer(tester, Paths.addresses, (db) {
        final home = db.get(Col.addresses, 'adr_home');
        for (var i = 0; i < 7; i++) {
          db.put(Col.addresses, home.copyWith(id: 'adr_$i', label: 'Place $i', isDefault: false));
        }
      });
      await app.pressText('Add address');
      await dragMap(app);
      await app.type('Save as', 'Eleventh');
      await app.type('Flat, floor, building', 'Room 11');
      await app.type('PIN code', '560038');
      await app.pressText('Save address');
      expect(find.text('You can save up to 10 addresses.'), findsOne);
      expect(app.path, Paths.newAddress);
      expect(find.text('Room 11'), findsOne);
    });

    testWidgets('that is gone says so', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressText('Work');
      app.as(_ananya, 'deleteAddress', {'id': 'adr_work'});
      await app.settle();
      expect(find.text('Address deleted'), findsOne);
      await app.pressText('All addresses');
      expect(app.path, Paths.addresses);
    });
  });

  group('family', () {
    Patient person(TestApp app, String name) =>
        app.me.patients.singleWhere((p) => p.name.startsWith(name));

    testWidgets('someone new, with an allergy that was typed but not added', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressText('Add member');
      await app.pressText('Save');
      expect(find.text('Enter a name.'), findsOne);
      await app.type('Full name', 'Meera Rao');
      await app.pressText('Daughter');
      await app.type('Year of birth', '2031');
      await app.pressText('Save');
      expect(find.text('Check the year of birth.'), findsOne);
      await app.type('Year of birth', '2015');
      expect(find.text('Turns 11 this year'), findsOne);
      await app.pressText('O-');
      await app.pressText('Sulfa');
      await app.type('Add allergy', 'strawberries');
      await app.pressText('Save');
      final meera = person(app, 'Meera');
      expect(meera.relation, 'Daughter');
      expect(meera.birthYear, 2015);
      expect(meera.bloodGroup, 'O-');
      expect(meera.allergies, ['Sulfa', 'Strawberries']);
      await tester.scrollUntilVisible(find.text('Meera Rao'), 200);
      expect(find.text('Allergy: Strawberries'), findsOne);
    });

    testWidgets('allergies can be taken off again', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressIcon('Edit Lakshmi');
      await app.pressText('Penicillin');
      await app.pressText('Save');
      expect(person(app, 'Lakshmi').allergies, isEmpty);
      expect(person(app, 'Lakshmi').conditions, hasLength(2));
    });

    for (final late in [50, 150, 250]) {
      testWidgets('a sheet put away $late ms before it closes by itself takes only itself along', (
        tester,
      ) async {
        final app = await customer(tester);
        await app.connectTo(_SlowServer.new, Role.customer);
        await app.go(Paths.customerAccount);
        await app.push(Paths.family);
        await app.pressIcon('Edit Lakshmi');
        final save = find.widgetWithText(CapsuleButton, 'Save');
        await tester.tap(save);
        await app.settle(600 - late);
        expect(save, findsOne);
        Navigator.pop(tester.element(save));
        await app.settle(2000);
        expect(save, findsNothing);
        expect(app.path, Paths.family);
      });
    }

    testWidgets('changes are not lost by a slip', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressIcon('Edit Vihaan');
      await app.pressText('Latex');
      await tester.tap(iconFor('Close'));
      await app.settle();
      expect(find.text('Leave without saving?'), findsOne);
      await tester.tap(find.text('Leave'));
      await app.settle();
      expect(find.text('Save'), findsNothing);
      expect(person(app, 'Vihaan').allergies, ['Peanuts']);
    });

    testWidgets('someone without reminders goes, and can come back', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressIcon('Edit Karthik');
      await app.pressText('Remove Karthik');
      expect(app.me.patients.map((p) => p.name), isNot(contains('Karthik Rao')));
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(person(app, 'Karthik').bloodGroup, 'O+');
    });

    testWidgets('someone with reminders only goes after a warning', (tester) async {
      final app = await customer(tester, Paths.family);
      final id = person(app, 'Lakshmi').id;
      Iterable<Reminder> theirs() => app.all.all(Col.reminders).where((r) => r.patientId == id);
      expect(theirs(), hasLength(2));
      await app.pressIcon('Edit Lakshmi');
      await app.pressText('Remove Lakshmi');
      expect(find.text('2 medicine reminders will be deleted too.'), findsOne);
      await tester.tap(find.text('Cancel'));
      await app.settle();
      expect(theirs(), hasLength(2));
      await app.pressText('Remove Lakshmi');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Remove'));
      await app.settle();
      expect(theirs(), isEmpty);
      expect(find.text('Lakshmi Rao'), findsNothing);
      expect(find.text('Undo'), findsNothing, reason: 'The reminders could not come back.');
    });

    testWidgets('a medical card shows and shares what a doctor needs', (tester) async {
      final shared = <ShareParams>[];
      final real = Share.sender;
      addTearDown(() => Share.sender = real);
      Share.sender = (what) async {
        shared.add(what);
        return const ShareResult('', ShareResultStatus.success);
      };
      final app = await customer(tester, Paths.family);
      await app.pressText('Lakshmi Rao');
      expect(find.text('Medical card'), findsOne);
      expect(find.text('Allergies'), findsOne);
      expect(find.text('Penicillin'), findsOne);
      expect(find.text('68'), findsOne);
      expect(find.text('Metformin 500'), findsOne);
      await app.pressText('Share');
      expect(shared.single.text, contains('Allergies: Penicillin'));
      expect(shared.single.text, contains('Blood group: B+'));
      expect(shared.single.text, contains('- Metformin 500, '));
      app.as(_ananya, 'deletePatient', {'id': person(app, 'Lakshmi').id});
      await app.settle();
      expect(find.text('Person removed'), findsOne);
    });

    testWidgets('the customer has a card too, with their own medicines', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressText('Add yourself');
      expect(find.text('Ananya Rao'), findsOne);
      await app.pressText('Save');
      expect(person(app, 'Ananya').relation, 'Self');
      expect(find.text('Add yourself'), findsNothing);
      await app.pressText('Ananya Rao');
      expect(find.text('Levothyroxine 50'), findsOne);
      expect(find.text('Not recorded'), findsNWidgets(4), reason: 'Only what they take is known.');
    });

    testWidgets('has room for ten and says so', (tester) async {
      final app = await customer(tester, Paths.family, (db) {
        final me = db.get(Col.users, _ananya);
        db.put(
          Col.users,
          me.copyWith(
            patients: [
              for (var i = 0; i < 10; i++) Patient(id: 'p$i', name: 'No $i', relation: ''),
            ],
          ),
        );
      });
      await app.pressText('Add member');
      await app.type('Full name', 'Eleventh');
      await app.pressText('Save');
      expect(find.text('You can add up to 10 people.'), findsOne);
      expect(app.me.patients, hasLength(10));
    });

    testWidgets('starts with a way to add somebody', (tester) async {
      final app = await customer(tester, Paths.family, (db) {
        db.put(Col.users, db.get(Col.users, _ananya).copyWith(patients: const []));
      });
      expect(find.text('No family members'), findsOne);
      await app.press(find.widgetWithText(CapsuleButton, 'Add member'));
      expect(find.text('Full name'), findsOne);
    });
  });

  group('invite', () {
    testWidgets('the code can be copied and shared', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final shared = <ShareParams>[];
      final real = Share.sender;
      addTearDown(() => Share.sender = real);
      Share.sender = (what) async {
        shared.add(what);
        return const ShareResult('', ShareResultStatus.success);
      };
      final app = await customer(tester, Paths.invite);
      await app.settle();
      await app.pressText('Copy');
      expect(copied, 'ANAN214');
      await app.press(find.widgetWithText(CapsuleButton, 'Share code'));
      expect(shared.single.text, contains('ANAN214'));
      expect(shared.single.text, contains('₹50'));
      await tester.scrollUntilVisible(find.text('Rohan'), 200);
      expect(find.text('Friends joined'), findsOne);
    });

    testWidgets('promises nothing when the pharmacy gives nothing', (tester) async {
      await customer(tester, Paths.invite, (db) {
        db.put(Col.settings, db.shop.copyWith(referralReward: Money.zero));
      });
      expect(find.text('Invite a friend'), findsOne);
      expect(find.textContaining('₹0'), findsNothing);
    });
  });

  group('help', () {
    late List<String> opened;
    final real = Launch.opener;
    setUp(() {
      opened = [];
      Launch.opener = (uri, _) async {
        opened.add('$uri');
        return true;
      };
    });
    tearDown(() => Launch.opener = real);

    testWidgets('puts the emergency number first', (tester) async {
      final app = await customer(tester, Paths.help);
      final first = find.text('Emergency');
      expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(find.text('Call')).dy));
      await tester.tap(first);
      await app.settle();
      expect(opened, ['tel:112']);
    });

    testWidgets('reaches a real pharmacy, and nobody in the demo', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Call');
      expect(opened, isEmpty);
      final shop = app.all.shop;
      // Nobody can have these: no number in India starts like this. The app does not know
      // that, as it only keeps 55500 for the demo.
      app.as(app.person(Role.admin).id, 'saveSettings', {
        ...shop.copyWith(phone: '55501 01234', whatsapp: '55501 05678').toJson(),
      });
      await app.settle();
      await app.pressText('Call');
      await app.pressText('WhatsApp');
      expect(opened.first, 'tel:5550101234');
      expect(opened.last, startsWith('https://wa.me/915550105678?text=Hello'));
    });

    testWidgets('says when the door is shut', (tester) async {
      final app = await customer(tester, Paths.help, (db) {
        db.put(Col.settings, db.shop.copyWith(opensAt: 14 * 60, closesAt: 22 * 60));
      });
      expect(find.text('Closed now. We open at 2 pm'), findsOne);
      // It opens while somebody has the phone in a pocket.
      await app.putAway(const Duration(hours: 3));
      expect(find.text('Closed now. We open at 2 pm'), findsNothing);
      expect(find.text('Open until 10 pm'), findsOne);
    });

    testWidgets('answers unfold and fold', (tester) async {
      final app = await customer(tester, Paths.help);
      const answer = 'Until it is packed. Open the order to cancel it.';
      expect(find.text(answer), findsNothing);
      await app.pressText('Cancel an order');
      expect(find.text(answer), findsOne);
      await app.pressText('Cancel an order');
      expect(find.text(answer), findsNothing);
      await app.pressText('Privacy');
      expect(find.textContaining('the names of the patient and the doctor'), findsOne);
      expect(find.textContaining('your reviews too'), findsOne);
    });

    testWidgets('does not promise that a bill never goes up', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Payments');
      // The shop may offer something dearer for what is missing.
      final answer = tester.widget<Text>(find.textContaining('It gets smaller when')).data!;
      expect(answer, endsWith('If we offer a replacement, you see its price before you say yes.'));
    });

    testWidgets('promises no delivery faster than the pharmacy does', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Delivery time');
      final answer = tester.widget<Text>(find.textContaining('at the edge of our area')).data!;
      final promised = int.parse(RegExp(r'up to (\d+)').firstMatch(answer)![1]!);
      final shop = app.all.shop;
      for (final (north, east) in const [(1.0, 0.0), (0.0, 1.0), (0.7, 0.7), (-0.7, 0.7)]) {
        final edge = GeoPoint(
          shop.at.lat + north * shop.radiusKm / 111.4,
          shop.at.lng + east * shop.radiusKm / 108.6,
        );
        expect(shop.delivers(edge), isTrue);
        expect(etaMinutes(pathKm(streetPath(shop.at, edge))), lessThanOrEqualTo(promised));
      }
    });

    testWidgets('a question about an order becomes a conversation', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Chat with us');
      await app.press(find.byWidgetPredicate((w) => w is OrderRow && w.order.number == 'P-1440'));
      await app.pressText('Something else');
      await app.pressText('Send');
      expect(find.text('Write a few words or add a photo.'), findsOne);
      await app.type('How can we help?', 'The rider rang the wrong bell. Please try again.');
      await app.pressText('Send');
      expect(app.path, startsWith('/chat/'));
      final ticket = app.all.get(Col.threads, app.path.split('/').last);
      expect(ticket.topic, 'Order');
      expect(ticket.orderNumber, 'P-1440');
      expect(ticket.subject, 'The rider rang the wrong bell');
      expect(ticket.messages.single.text, contains('Please try again.'));
      app.router.pop();
      await app.settle();
      expect(find.text('The rider rang the wrong bell'), findsOne);
      expect(find.textContaining('We have it'), findsOne);
      app.as('usr_farah', 'updateTicket', {'id': ticket.id, 'assignToMe': true});
      await app.settle();
      expect(find.textContaining('Farah is on it'), findsOne);
      app.as('usr_farah', 'sendMessage', {'id': ticket.id, 'text': 'He is on his way back.'});
      await app.settle();
      expect(find.textContaining('Farah answered'), findsOne);
      expect(find.bySemanticsLabel(RegExp('wrong bell.*1 new', dotAll: true)), findsOne);
    });
  });

  group('notices', () {
    int unread(TestApp app) =>
        app.all.all(Col.notices).where((n) => n.userId == app.me.id && !n.read).length;

    for (final role in Role.values) {
      testWidgets('lead every ${role.name} somewhere', (tester) async {
        final app = await startApp(tester, role: role, path: Paths.notices);
        final all = app.container.read(noticesProvider);
        expect(all, isNotEmpty);
        for (final n in all) {
          if (n.route.isEmpty) continue;
          await app.go(Paths.homeOf(role));
          await app.push(Paths.notices);
          await tester.scrollUntilVisible(
            find.byKey(ValueKey(n.id)),
            300,
            scrollable: find.byType(Scrollable).last,
          );
          await app.press(find.byKey(ValueKey(n.id)));
          expect(app.path, n.route, reason: n.title);
          expect(app.all.get(Col.notices, n.id).read, isTrue);
          // A page leads back to the list. A tab has nothing behind it.
          if (app.router.canPop()) {
            app.router.pop();
            await app.settle();
            expect(app.path, Paths.notices, reason: n.title);
          }
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('are all read at once', (tester) async {
      final app = await customer(tester, Paths.notices);
      expect(unread(app), greaterThan(3));
      expect(find.text('${unread(app)} unread'), findsOne);
      await app.pressText('Mark all read');
      expect(unread(app), 0);
      expect(find.text('All read'), findsOne);
      expect(find.text('Mark all read'), findsNothing);
    });

    for (final (role, question, yes) in [
      (Role.customer, 'Order updates', 'Turn on notifications'),
      (Role.support, 'New work alerts', 'Turn on notifications'),
    ]) {
      testWidgets('offer a ${role.name} a way back after a no', (tester) async {
        const quiet = 'Notifications are off', on = 'Turn on';
        final app = await startApp(tester, role: role);
        await app.push(Paths.notices);
        expect(find.text(quiet), findsNothing);
        // It was switched off in the settings of the phone.
        app.alerts.answer = AlertAccess.denied;
        await app.putAway(const Duration(seconds: 5));
        expect(find.text(quiet), findsOne);
        await app.pressText(on);
        expect(find.text(question), findsOne);
        await app.pressText('Not now');
        await app.pressText(on);
        app.alerts.answer = AlertAccess.granted;
        await app.pressText(yes);
        expect(find.text(question), findsNothing);
        expect(find.text(quiet), findsNothing);
      });
    }

    testWidgets('are only cleared by somebody who is sure', (tester) async {
      final app = await customer(tester, Paths.notices);
      await app.pressText('Clear all');
      await tester.tap(find.text('Cancel'));
      await app.settle();
      expect(app.container.read(noticesProvider), isNotEmpty);
      await app.pressText('Clear all');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Clear all').last);
      await app.settle();
      expect(app.container.read(noticesProvider), isEmpty);
      expect(find.text('No notifications'), findsOne);
    });

    testWidgets('without a way anywhere are only marked as read', (tester) async {
      final app = await customer(tester, Paths.customerHome, (db) {
        db.put(
          Col.notices,
          Notice(
            id: 'ntc_far',
            userId: _ananya,
            kind: NoticeKind.system,
            title: 'For the shop',
            route: Paths.shopHome,
            at: DateTime(2026, 6, 18, 11, 19),
          ),
        );
      });
      await app.push(Paths.notices);
      await app.pressText('For the shop');
      expect(app.path, Paths.notices);
      expect(app.all.get(Col.notices, 'ntc_far').read, isTrue);
    });
  });

  group('a list that changes', () {
    for (final (what, corner, rises) in [
      ('lifts cards', Corner.large, true),
      ('leaves rows on one panel flat', null, false),
    ]) {
      testWidgets('$what on the way to another place', (tester) async {
        Widget list(List<String> items) => MaterialApp(
          theme: buildTheme(Role.customer, Brightness.light),
          home: Align(
            alignment: Alignment.topCenter,
            child: LivingList(
              items: items,
              idOf: (name) => name,
              corner: corner,
              builder: (_, name) => SizedBox(height: 60, child: Text(name)),
            ),
          ),
        );
        final all = find.byType(LivingList<String>);
        final flat = isNot(paints..rrect());
        await tester.pumpWidget(list(['Home', 'Work']));
        expect(all, flat);
        await tester.pumpWidget(list(['Work', 'Home']));
        await tester.pump();
        await tester.pump(Motion.slow ~/ 2);
        expect(all, rises ? (paints..rrect()) : flat);
        await tester.pumpAndSettle();
        expect(all, flat);
        expect(tester.getTopLeft(find.text('Work')).dy, 0);
      });
    }
  });
}
