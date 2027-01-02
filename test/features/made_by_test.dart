import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/app.dart';
import 'package:pharmacy/app/link_strip.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/welcome/made_by.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

Finder get _words => find.bySemanticsLabel('This is a demo made by youcric.in');
Finder get _site => find.bySemanticsLabel('youcric.in');
Finder get _open => find.text('Open the demo');

/// The page in front of the demo that says who made it.
void main() {
  /// What is behind it. Its strip for a lost connection is there on every page.
  final app = find.byType(LinkStrip);

  /// Answers every link with [works], and returns what was asked for.
  List<(String, LaunchMode)> watchLinks({required bool works}) {
    final asked = <(String, LaunchMode)>[], was = Launch.opener;
    Launch.opener = (uri, mode) async {
      asked.add(('$uri', mode));
      return works;
    };
    addTearDown(() => Launch.opener = was);
    return asked;
  }

  group('the way into the demo', () {
    for (final still in [false, true]) {
      final how = still ? 'without motion' : 'behind the scooter';

      testWidgets('leads to the tour $how', (tester) async {
        final demo = await startApp(tester, welcomed: false, lessMotion: still, madeBy: true);
        expect(_words, findsOne);
        expect(_site, findsOne);
        expect(app, findsNothing, reason: 'nothing rings or asks behind it');
        await tester.tap(_open);
        await demo.settle(1500);
        expect(_words, findsNothing);
        expect(_open, findsNothing);
        expect(find.text('Next').hitTestable(), findsOne);
        expect(tester.getTopLeft(app), Offset.zero);
      });

      testWidgets('leads back to where somebody is signed in $how', (tester) async {
        final demo = await startApp(
          tester,
          role: Role.rider,
          path: Paths.riderEarnings,
          lessMotion: still,
          madeBy: true,
        );
        expect(app, findsNothing);
        await tester.tap(_open);
        await demo.settle(1500);
        expect(_words, findsNothing);
        expect(demo.path, Paths.riderEarnings);
        expect(find.text('Earnings').hitTestable(), findsWidgets);
      });
    }

    for (final still in [false, true]) {
      testWidgets(
        'takes one tap, and a hasty second one does nothing in the app${still ? ', '
                  'also without motion' : ''}',
        (tester) async {
          final demo = await startApp(tester, welcomed: false, lessMotion: still, madeBy: true);
          await tester.tap(_open);
          for (var i = 0; i < (still ? 6 : 18); i++) {
            await tester.pump(const Duration(milliseconds: 50));
            // Both the button that is on its way out and "Next", which comes in below the finger.
            await tester.tapAt(const Offset(195, 792));
          }
          await demo.settle(1500);
          expect(
            find.textContaining('a few taps').hitTestable(),
            findsOne,
            reason: 'the first page',
          );
        },
      );
    }

    testWidgets('has to be taken before anybody orders, so that the first order rings', (
      tester,
    ) async {
      final demo = await startApp(tester, role: Role.shopkeeper, madeBy: true);
      final settings = demo.container.read(settingsProvider.notifier);
      settings.change((s) => s.copyWith(lively: true));
      final before = demo.all.all(Col.orders).length;
      await demo.settle(15000);
      expect(demo.all.all(Col.orders), hasLength(before));
      await tester.tap(_open);
      await demo.settle(12000);
      expect(demo.all.all(Col.orders).length, greaterThan(before));
      expect(demo.bell.rings, greaterThan(0));
      settings.change((s) => s.copyWith(lively: false));
      await demo.settle();
    });

    testWidgets('builds the app once and leaves it alone from there', (tester) async {
      final demo = await startApp(tester, welcomed: false, madeBy: true);
      await tester.tap(_open);
      await demo.settle(500);
      final element = tester.element(app);
      expect(tester.getTopLeft(app).dx, inExclusiveRange(-phone.width, 0));
      await demo.settle(1500);
      expect(tester.element(app), same(element));
    });

    testWidgets('is asked for again at the next start', (tester) async {
      final demo = await startApp(tester, welcomed: false, madeBy: true);
      await tester.tap(_open);
      await demo.settle(1500);
      expect(_words, findsNothing);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          key: UniqueKey(),
          container: demo.container,
          child: const PharmacyApp(),
        ),
      );
      await demo.settle();
      expect(_words, findsOne);
      expect(app, findsNothing);
    });

    testWidgets('less motion can be asked for in the middle of it', (tester) async {
      final demo = await startApp(tester, welcomed: false, madeBy: true);
      demo.container.read(settingsProvider.notifier).change((s) => s.copyWith(lessMotion: true));
      await demo.settle(400);
      expect(tester.binding.transientCallbackCount, 0, reason: 'everything stands still');
      await tester.tap(_open);
      await tester.pump();
      await tester.pump();
      expect(_words, findsNothing);
      expect(tester.getTopLeft(app), Offset.zero);
      await demo.settle(500);
      expect(find.text('Next').hitTestable(), findsOne);
    });

    testWidgets('back leaves the app', (tester) async {
      final told = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        told.add(call.method);
        return null;
      });
      await startApp(tester, madeBy: true);
      await tester.binding.handlePopRoute();
      expect(told, contains('SystemNavigator.pop'));
    });
  });

  group('the website', () {
    testWidgets('opens in the browser of the phone', (tester) async {
      final asked = watchLinks(works: true);
      final demo = await startApp(tester, madeBy: true);
      await tester.tap(_site);
      await demo.settle(300);
      expect(asked, [('https://youcric.in', LaunchMode.externalApplication)]);
      expect(_words, findsOne, reason: 'the page is still there for whoever comes back');
    });

    for (final still in [false, true]) {
      testWidgets('can be copied when there is no browser${still ? ', and nothing moves' : ''}', (
        tester,
      ) async {
        final copied = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text']);
          return null;
        });
        watchLinks(works: false);
        final demo = await startApp(tester, welcomed: false, lessMotion: still, madeBy: true);
        await tester.tap(_site);
        await demo.settle(600);
        expect(find.text('That page did not open.'), findsOne);
        await tester.tap(find.text('Copy'));
        await demo.settle(600);
        expect(copied, ['https://youcric.in']);

        // It is about this page, so it goes with it, and the app can tell its own news.
        await tester.tap(_site);
        await demo.settle(600);
        await tester.tap(_open);
        await demo.settle(1500);
        expect(find.text('That page did not open.'), findsNothing);
        Toast.show(tester.element(find.text('Next')), 'Saved');
        await demo.settle(600);
        expect(find.text('Saved').hitTestable(), findsOne);
        await demo.settle(6000);
      });
    }
  });

  group('only the demo says who made it, and not', () {
    for (final (name, edition) in [
      ('an app for a store', Edition(forStore: true)),
      ('the app of a pharmacy', Edition(server: 'https://shop.example.com')),
      (
        'the app of a pharmacy for a store',
        Edition(forStore: true, server: 'https://shop.example.com'),
      ),
    ]) {
      testWidgets(name, (tester) async {
        final demo = await startApp(tester, welcomed: false, edition: edition, madeBy: true);
        expect(demo.container.read(saysWhoMadeItProvider), isFalse);
        expect(find.byType(MadeBy), findsNothing);
        expect(find.text('Next').hitTestable(), findsOne);
      });
    }

    testWidgets('a phone that is connected to a pharmacy', (tester) async {
      final demo = await startApp(tester, madeBy: true);
      expect(demo.container.read(saysWhoMadeItProvider), isTrue);
      await demo.connectTo(PharmacyServer.new);
      expect(demo.container.read(saysWhoMadeItProvider), isFalse);
    });
  });

  group('it looks like', () {
    const sky = Offset(12, 400), road = Offset(12, 836);
    // In the middle of a line of the first letter of the title and of the logo, and in the left eye.
    const title = Offset(39, 155), logo = Offset(30, 285), eye = Offset(131, 262);

    testWidgets('the day in the light theme and the night in the dark one', (tester) async {
      final demo = await startApp(tester, madeBy: true);
      final settings = demo.container.read(settingsProvider.notifier);
      expect(await look(tester, sky), isColor(YouCric.yellow));
      expect(await look(tester, road), isColor(YouCric.dayTown.road));
      expect(SystemChrome.latestStyle!.statusBarIconBrightness, Brightness.dark);
      settings.change((s) => s.copyWith(theme: ThemeMode.dark));
      await demo.settle();
      expect(await look(tester, sky), isColor(YouCric.black));
      expect(await look(tester, road), isColor(YouCric.nightTown.road));
      expect(SystemChrome.latestStyle!.statusBarIconBrightness, Brightness.light);
    });

    for (final (name, dark, letters, eyes) in const [
      ('ink with red eyes by day', false, YouCric.ink, YouCric.red),
      ('white with yellow eyes by night', true, Color(0xFFFFFFFF), YouCric.yellow),
    ]) {
      testWidgets(name, (tester) async {
        await startApp(tester, dark: dark, lessMotion: true, madeBy: true);
        expect(await look(tester, title), isColor(letters));
        expect(await look(tester, logo), isColor(letters));
        expect(await look(tester, eye), isColor(eyes));
      });
    }

    testWidgets('a logo that hops in, looks around, and does it again every now and then', (
      tester,
    ) async {
      await startApp(tester, madeBy: true, wait: false);
      // Whether the eye is at its place on the u, every tenth of a second.
      final there = <bool>[];
      for (var i = 0; i < 130; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        there.add(isColor(YouCric.red).matches(await look(tester, eye), {}));
      }
      expect(there.sublist(0, 20), everyElement(isFalse), reason: 'it has not come yet');
      expect(there.sublist(50, 56), everyElement(isTrue), reason: 'it rests');
      expect(there.sublist(57, 65), contains(isFalse), reason: 'a hop runs through the letters');
      expect(there.sublist(117, 125), contains(isFalse), reason: 'and another one');
    });

    testWidgets('the phone itself unless somebody has chosen', (tester) async {
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final demo = await startApp(tester, madeBy: true);
      final settings = demo.container.read(settingsProvider.notifier);
      settings.change((s) => s.copyWith(theme: ThemeMode.system));
      for (final (phone, color) in [
        (Brightness.dark, YouCric.black),
        (Brightness.light, YouCric.yellow),
      ]) {
        tester.platformDispatcher.platformBrightnessTestValue = phone;
        await demo.settle();
        expect(await look(tester, sky), isColor(color));
      }
    });
  });

  /// Nothing is cut off or covered on a screen of this [size], with [edges] that are the phone's own,
  /// and the words are at least [wide].
  Future<void> expectRoom(
    WidgetTester tester,
    Size size,
    FakeViewPadding edges, {
    double wide = 150,
  }) async {
    final why = '$size, ${edges.top} above, ${edges.left} beside, ${edges.bottom} below';
    tester.view
      ..physicalSize = size
      ..padding = edges
      ..viewPadding = edges;
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull, reason: why);
    final safe = Rect.fromLTRB(
      edges.left,
      edges.top,
      size.width - edges.right,
      size.height - edges.bottom,
    );
    final said = tester.getRect(_words), site = tester.getRect(_site);
    final go = tester.getRect(find.ancestor(of: _open, matching: find.byType(Pressable)));
    for (final (name, box) in [('words', said), ('button', go), ('website', site)]) {
      expect(safe.expandToInclude(box), safe, reason: 'the $name on $why');
    }
    expect(said.overlaps(go), isFalse, reason: why);
    expect(said.overlaps(site), isFalse, reason: why);
    expect(go.overlaps(site), isFalse, reason: why);
    expect(go.height, greaterThanOrEqualTo(56), reason: why);
    expect(site.height, greaterThanOrEqualTo(48), reason: why);
    expect(said.width, greaterThan(wide), reason: why);
  }

  // Phones from small to large, folded and unfolded, half of a screen, tablets, and each of them
  // turned on its side.
  const screens = [
    Size(280, 653),
    Size(320, 568),
    Size(360, 640),
    Size(360, 800),
    Size(375, 667),
    Size(390, 844),
    Size(430, 932),
    Size(390, 400),
    Size(673, 841),
    Size(834, 1112),
    Size(1024, 1366),
  ];
  for (final text in [0.85, 1.0, 1.3, 2.0]) {
    testWidgets('everything has its room on every screen with letters of $text', (tester) async {
      final demo = await startApp(tester, text: text, lessMotion: true, madeBy: true);
      for (final upright in screens) {
        for (final bottom in [0.0, 28.0, 48.0]) {
          await expectRoom(tester, upright, FakeViewPadding(top: 47, bottom: bottom));
          final sides = FakeViewPadding(left: 47, right: 47, bottom: bottom);
          await expectRoom(tester, upright.flipped, sides);
        }
      }
      // Small windows on a phone that is showing two apps.
      for (final window in const [Size(320, 240), Size(340, 290), Size(360, 240), Size(412, 300)]) {
        for (final edges in const [FakeViewPadding(top: 24), FakeViewPadding(bottom: 24)]) {
          await expectRoom(tester, window, edges, wide: 90);
        }
      }
      await demo.settle(100);
    });
  }

  for (final (name, dark, size, text) in const [
    ('by day', false, phone, 1.0),
    ('by night', true, phone, 1.0),
    ('by night, small, with large letters', true, Size(320, 640), 2.0),
    ('on a tablet', false, Size(834, 1112), 1.0),
  ]) {
    testWidgets('it can be read, heard and tapped $name', (tester) async {
      final heard = tester.ensureSemantics();
      await startApp(
        tester,
        dark: dark,
        size: size,
        text: text,
        lessMotion: true,
        buttons: true,
        madeBy: true,
      );
      expect(await hiddenClock(tester), 0);
      expect(await busyButtons(tester), 0);
      for (final rule in [
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        labeledTapTargetGuideline,
        textContrastGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(rule));
      }
      expect(
        tester.getSemantics(_words),
        isSemantics(label: 'This is a demo made by youcric.in', isHeader: true, namesRoute: true),
      );
      expect(
        find.semantics.ancestor(
          of: find.semantics.byLabel('This is a demo made by youcric.in'),
          matching: find.semantics.byPredicate((node) => node.flagsCollection.scopesRoute),
        ),
        findsOne,
        reason: 'a screen reader begins to read where a new page begins',
      );
      expect(
        tester.getSemantics(_site),
        isSemantics(isButton: true, hint: 'Opens the website', hasTapAction: true),
      );
      heard.dispose();
    });
  }
}
