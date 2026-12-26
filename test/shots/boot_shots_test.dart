import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/boot.dart';
import 'package:pharmacy/app/reveal.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../support/shots.dart';

void main() {
  setUpAll(loadFonts);

  Widget page(Role role, String text) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(role, Brightness.light),
    home: Scaffold(
      body: Center(
        child: Builder(builder: (c) => Text(text, style: c.text.displayMedium)),
      ),
    ),
  );

  testWidgets('start-up opens like doors', (tester) async {
    usePhone(tester);
    final loaded = Completer<Widget>();
    await tester.pumpWidget(Boot(start: () => loaded.future));
    await tester.pump(const Duration(milliseconds: 100));
    loaded.complete(page(Role.customer, 'Good morning'));
    await filmstrip(tester, 'boot', [
      0,
      240,
      400,
      480,
      560,
      660,
      860,
      1240,
      1360,
      1480,
      1640,
      1860,
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Good morning'), findsOneWidget);
  });

  testWidgets('a start that fails offers another try', (tester) async {
    usePhone(tester);
    var tries = 0;
    await tester.pumpWidget(
      Boot(
        start: () async => tries++ == 0 ? throw StateError('disk') : page(Role.customer, 'Hello'),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isStateError);
    await shot(tester, 'boot_failed');
    await tester.tap(find.text('Try again'));
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Hello'), findsOneWidget);
  });

  testWidgets('stepping into a role', (tester) async {
    usePhone(tester);
    final role = ValueNotifier(Role.customer);
    final host = GlobalKey<RevealHostState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData.fromView(tester.view),
          child: RevealHost(
            key: host,
            child: ValueListenableBuilder(
              valueListenable: role,
              builder: (context, r, _) => page(r, r.label),
            ),
          ),
        ),
      ),
    );
    final pal = Pal.of(Role.rider, Brightness.light);
    final done = host.currentState!.doors(
      from: const Rect.fromLTWH(20, 560, 350, 92),
      a: pal.primary,
      b: pal.accent,
      work: () async => role.value = Role.rider,
    );
    await filmstrip(tester, 'boot_role', [
      0,
      80,
      160,
      260,
      400,
      580,
      860,
      980,
      1080,
      1180,
      1300,
      1450,
    ]);
    await tester.pump(const Duration(seconds: 1));
    await done;
    expect(find.text('Rider'), findsOneWidget);
    expect(host.currentState!.busy, isFalse);
  });

  testWidgets('the capsule breathes while a slow server answers', (tester) async {
    usePhone(tester);
    final host = GlobalKey<RevealHostState>();
    final answer = Completer<void>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData.fromView(tester.view),
          child: RevealHost(key: host, child: page(Role.customer, 'Sign in')),
        ),
      ),
    );
    final pal = Pal.of(Role.support, Brightness.light);
    final done = host.currentState!.doors(a: pal.primary, b: pal.accent, work: () => answer.future);
    await tester.pump();
    await filmstrip(tester, 'boot_wait', [900, 1200, 1400, 1650, 1900, 2250]);
    answer.complete();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await done;
    expect(host.currentState!.busy, isFalse);
  });

  testWidgets('a refused sign-in closes the doors again', (tester) async {
    usePhone(tester);
    final host = GlobalKey<RevealHostState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData.fromView(tester.view),
          child: RevealHost(key: host, child: page(Role.customer, 'Sign in')),
        ),
      ),
    );
    Object? seen;
    unawaited(
      host.currentState!
          .doors(a: Boot.green, b: Boot.butter, work: () async => throw StateError('no'))
          .catchError((Object e) => seen = e),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(seen, isStateError);
    expect(host.currentState!.busy, isFalse);
  });
}
