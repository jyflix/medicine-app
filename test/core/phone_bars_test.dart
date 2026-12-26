import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/boot.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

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
      await startApp(tester, role: Role.customer, dark: dark);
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

  testWidgets('it can be read over a photo and again after it', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    PhotoViewer.open(tester.element(find.text('Buy again')), const ['sample:1']).ignore();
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
