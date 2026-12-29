import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/boot.dart';
import 'package:pharmacy/app/link_strip.dart';
import 'package:pharmacy/app/reveal.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

/// A pharmacy's server that can be out of reach.
final class _Shop extends PharmacyServer {
  _Shop(super.inner);

  @override
  final ValueNotifier<Link> link = ValueNotifier(Link.online);
}

Future<void> _pass(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// What the phone was last told about the bars above and below the app.
SystemUiOverlayStyle get _bars => SystemChrome.latestStyle!;

Matcher get _dark => equals(Brightness.dark);
Matcher get _light => equals(Brightness.light);

void main() {
  for (final dark in [false, true]) {
    final page = dark ? 'dark' : 'light';
    testWidgets('the clock can be read on a $page page and has no veil behind it', (tester) async {
      // The phone itself is light both times.
      final app = await startApp(tester, role: Role.customer, dark: dark);
      // The first page has a green top, in both looks.
      expect(_bars.statusBarIconBrightness, _light);
      await app.go(Paths.customerOrders);
      expect(_bars.statusBarColor, Colors.transparent);
      expect(_bars.statusBarIconBrightness, dark ? _light : _dark);
      expect(_bars.systemNavigationBarIconBrightness, dark ? _light : _dark);
      // An iPhone asks for the page, not for the symbols on it.
      expect(_bars.statusBarBrightness, dark ? _dark : _light);
    });
  }

  testWidgets('it can still be read when the look changes', (tester) async {
    final app = await startApp(tester, role: Role.rider);
    final settings = app.container.read(settingsProvider.notifier);
    settings.change((s) => s.copyWith(theme: ThemeMode.dark));
    await app.settle();
    expect(_bars.statusBarIconBrightness, _light);
    settings.change((s) => s.copyWith(theme: ThemeMode.light));
    await app.settle();
    expect(_bars.statusBarIconBrightness, _dark);
  });

  testWidgets('it turns when the circle of the new look reaches it', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.settings);
    final above = Offset(phone.width / 2, tester.view.padding.top / 2);
    final told = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'SystemChrome.setSystemUIOverlayStyle') {
        told.add((call.arguments as Map)['statusBarIconBrightness']);
      }
      return null;
    });
    for (final (name, symbols) in [('Dark', _light), ('Light', _dark)]) {
      await tester.tap(find.text(name));
      var turned = 0;
      for (var ms = 0; ms < 900; ms += 20) {
        await tester.pump(const Duration(milliseconds: 20));
        final page = (await look(tester, above)).computeLuminance();
        expect(_bars.statusBarIconBrightness, page > 0.5 ? _dark : _light, reason: '$name: $ms ms');
        if (turned == 0 && symbols.matches(_bars.statusBarIconBrightness, {})) turned = ms;
      }
      expect(turned, inInclusiveRange(100, 500), reason: 'the circle takes a while to get there');
      await app.settle();
    }
    // Twice for each look, because the circle gets to the buttons below at another time.
    final turns = [
      for (final (i, to) in told.indexed)
        if (i == 0 || to != told[i - 1]) to,
    ];
    expect(turns, ['Brightness.light', 'Brightness.dark'], reason: 'it never flickers');
  });

  testWidgets('it can be read on the doors between two roles', (tester) async {
    final app = await startApp(tester, role: Role.customer, dark: true);
    final arrive = Completer<void>();
    final host = RevealHost.of(tester.element(find.text('Buy again')));
    final pal = Pal.of(Role.rider, Brightness.dark);
    host.doors(a: pal.primary, b: pal.accent, work: () => arrive.future).ignore();
    await app.settle(2000);
    expect(host.busy, isTrue);
    expect(await hiddenClock(tester), 0);
    expect(_bars.statusBarIconBrightness, _dark);
    arrive.complete();
    await app.settle(2000);
    expect(host.busy, isFalse);
    expect(_bars.statusBarIconBrightness, _light);

    // They go back the way they came, and so does the clock.
    host
        .doors(a: pal.primary, b: pal.accent, work: () async => throw StateError('no such role'))
        .ignore();
    await app.settle(2000);
    expect(host.busy, isFalse);
    expect(_bars.statusBarIconBrightness, _light);
  });

  testWidgets('it can be read over a photo and again after it', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.customerOrders);
    PhotoViewer.open(tester.element(find.text('Orders').first), const ['sample:1']).ignore();
    await app.settle();
    expect(
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Photo viewer'),
      findsOne,
    );
    expect(_bars.statusBarIconBrightness, _light);
    await tester.binding.handlePopRoute();
    await app.settle();
    expect(_bars.statusBarIconBrightness, _dark);
  });

  for (final dark in [false, true]) {
    testWidgets('it can be read on the strip above a ${dark ? 'dark' : 'light'} page', (
      tester,
    ) async {
      final app = await startApp(tester, dark: dark);
      final shop = await app.connectTo(_Shop.new, Role.customer);
      expect(await hiddenClock(tester), 0);
      shop.link.value = Link.offline;
      await app.settle(LinkStrip.patience.inMilliseconds + 1000);
      expect(find.textContaining('You are offline.').hitTestable(), findsOne);
      expect(await hiddenClock(tester), 0);
      // The page goes on below it, behind the buttons.
      expect(_bars.systemNavigationBarIconBrightness, dark ? _light : _dark);
      shop.link.value = Link.online;
      await app.settle();
      expect(await hiddenClock(tester), 0);
    });
  }

  testWidgets('it can be read on both doors of the opening', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(Boot(start: () async => const SizedBox()));
    for (var i = 0; i < 10; i++) {
      await _pass(tester, 100);
      expect(_bars.statusBarIconBrightness, _dark);
      expect(_bars.statusBarColor, Colors.transparent);
    }
    await _pass(tester, 3000);
  });

  testWidgets('it can be read when the app cannot start', (tester) async {
    usePhone(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(Boot(start: () async => throw StateError('disk')));
    await _pass(tester, 4000);
    expect(tester.takeException(), isStateError);
    expect(find.text('Try again'), findsOne);
    expect(_bars.statusBarIconBrightness, _light);
  });

  testWidgets('it can be read over white paper that was drawn closer', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    PhotoViewer.open(tester.element(find.text('Buy again')), const ['sample:1']).ignore();
    await app.settle();
    final middle = phone.center(Offset.zero);
    await tester.tapAt(middle);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(middle);
    await app.settle();
    // The paper is under the clock now, a little darker there than on the rest of the screen.
    final below = (await look(tester, Offset(8, phone.height / 2))).computeLuminance();
    final behind = (await look(tester, const Offset(8, 24))).computeLuminance();
    expect(below, greaterThan(0.6));
    expect(behind, inExclusiveRange(0.05, 0.3));
    expect(await hiddenClock(tester), 0);
  });

  for (final dark in [false, true]) {
    testWidgets("the phone's buttons have calm ground on a ${dark ? 'dark' : 'light'} page", (
      tester,
    ) async {
      final app = await startApp(tester, role: Role.customer, dark: dark, buttons: true);
      final delivered = app.container
          .read(ordersProvider)
          .firstWhere((o) => o.status == OrderStatus.delivered);
      for (final path in [
        Paths.customerHome,
        Paths.customerAccount,
        Paths.settings,
        Paths.search,
        Paths.customerOrder(delivered.id),
      ]) {
        app.router.go(path);
        await app.settle();
        final list = find.byType(CustomScrollView).hitTestable().first;
        for (var i = 0; i < 8; i++) {
          expect(await busyButtons(tester), 0, reason: '$path, $i steps down');
          await tester.drag(list, const Offset(0, -130), warnIfMissed: false);
          await app.settle(400);
        }
      }
    });
  }

  testWidgets('with gestures too, nothing of a page looks out below the tabs', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    for (var i = 0; i < 8; i++) {
      expect(await busyButtons(tester), 0, reason: '$i steps down');
      await tester.drag(find.byType(CustomScrollView).hitTestable().first, const Offset(0, -110));
      await app.settle(400);
    }
  });

  testWidgets('with gestures a page goes on to the edge', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.settings);
    final busy = <double>[];
    for (var i = 0; i < 4; i++) {
      busy.add(await busyButtons(tester));
      await tester.drag(find.byType(CustomScrollView).hitTestable().first, const Offset(0, -60));
      await app.settle(400);
    }
    expect(busy, contains(greaterThan(0.05)));
  });

  testWidgets('the end of a long sheet stays clear of the buttons', (tester) async {
    final app = await startApp(tester, role: Role.customer, buttons: true);
    showAppSheet<void>(
      tester.element(find.text('Buy again')),
      title: 'Everything',
      builder: (_) => Column(children: [for (var i = 0; i < 40; i++) Text('Line number $i of it')]),
    ).ignore();
    await app.settle();
    expect(await busyButtons(tester), 0);
    await tester.drag(find.text('Line number 9 of it'), const Offset(0, -300));
    await app.settle(400);
    expect(await busyButtons(tester), 0);
    await tester.fling(find.text('Line number 25 of it'), const Offset(0, -300), 6000);
    await app.settle(2000);
    expect(await busyButtons(tester), 0);
    final last = tester.getRect(find.text('Line number 39 of it'));
    expect(last.bottom, lessThanOrEqualTo(phone.height - 48));
  });

  testWidgets('the buttons of an older phone stand on the colour of the page', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    expect(_bars.systemNavigationBarColor, Colors.transparent, reason: 'the page is behind them');
    tester.view
      ..padding = const FakeViewPadding(top: 24)
      ..viewPadding = const FakeViewPadding(top: 24);
    await app.settle();
    expect(
      _bars.systemNavigationBarColor,
      buildTheme(Role.customer, Brightness.light).extension<Pal>()!.bg,
    );
  });
}
