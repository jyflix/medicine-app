import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

void main() {
  const size = Size(200, 300);
  const red = Color(0xFFFF0000), blue = Color(0xFF0000FF);
  final bg = Pal.of(Role.customer, Brightness.light).bg;
  final old = GlobalKey(), next = GlobalKey();
  var touched = 0;

  /// The old page is red at the top, the next one is blue at the bottom.
  Widget page(Key key, Color color, Alignment at) => Scaffold(
    key: key,
    body: Align(
      alignment: at,
      child: Listener(
        onPointerDown: (_) => touched++,
        child: SizedBox(
          height: 100,
          width: double.infinity,
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );

  Future<NavigatorState> open(WidgetTester tester, {bool tabs = false, bool still = false}) async {
    usePhone(tester, size: size);
    final navigator = GlobalKey<NavigatorState>();
    final below = page(old, red, Alignment.topCenter);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        // The tabs of a role are a page that does not move by itself.
        onGenerateRoute: (settings) => tabs
            ? PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => below,
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
              )
            : MaterialPageRoute<void>(builder: (_) => below),
      ),
    );
    return navigator.currentState!;
  }

  Route<void> after({bool sheet = false}) => MaterialPageRoute<void>(
    fullscreenDialog: sheet,
    builder: (_) => page(next, blue, Alignment.bottomCenter),
  );

  /// The colour at [at], as it is on the screen.
  Future<Color> look(WidgetTester tester, Offset at) async {
    // ignore: invalid_use_of_protected_member
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final bytes = await tester.runAsync(() async {
      final image = await layer.toImage(at & const Size(1, 1));
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    return Color.fromARGB(255, bytes![0], bytes[1], bytes[2]);
  }

  /// How much of the old page and of the next one a person sees right now, from 0 to 1.
  Future<({double old, double next})> seen(WidgetTester tester) async {
    double strength(Color shown, Color full) => (shown.g - bg.g).abs() / (full.g - bg.g).abs();
    return (
      old: strength(await look(tester, const Offset(100, 50)), red),
      next: strength(await look(tester, const Offset(100, 250)), blue),
    );
  }

  /// Plays a move and returns how long it took until the page that comes could be read.
  Future<int> play(WidgetTester tester, {required bool forward}) async {
    int? readable;
    for (var ms = 0; ms <= 480; ms += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      final (:old, :next) = await seen(tester);
      expect(math.min(old, next), lessThan(0.05), reason: 'both pages show after $ms ms');
      if ((forward ? next : old) > 0.9) readable ??= ms;
    }
    final end = await seen(tester);
    expect(end.old, closeTo(forward ? 0 : 1, 0.01));
    expect(end.next, closeTo(forward ? 1 : 0, 0.01));
    return readable!;
  }

  for (final (name, tabs) in [('a page', false), ('the tabs', true)]) {
    testWidgets('$name and the next page are never seen at the same time', (tester) async {
      final navigator = await open(tester, tabs: tabs);
      navigator.push(after()).ignore();
      await tester.pump();
      expect(await play(tester, forward: true), lessThan(230));

      navigator.pop();
      await tester.pump();
      expect(await play(tester, forward: false), lessThan(200));
    });
  }

  testWidgets('the old page leaves to the left and comes back from there', (tester) async {
    final navigator = await open(tester, tabs: true);
    navigator.push(after()).ignore();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getTopLeft(find.byKey(old)).dx, lessThan(-5));
    expect(tester.getTopLeft(find.byKey(next)).dx, greaterThan(5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(next)), Offset.zero);

    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(find.byKey(old)).dx, lessThan(-2));
    final before = touched;
    await tester.tapAt(const Offset(100, 50));
    expect(touched, before + 1, reason: 'The page below can be used at once');
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(old)), Offset.zero);
    expect(find.byKey(next), findsNothing);
  });

  testWidgets('with less motion pages stay where they are', (tester) async {
    final navigator = await open(tester, tabs: true, still: true);
    for (final sheet in [false, true]) {
      navigator.push(after(sheet: sheet)).ignore();
      await tester.pump();
      for (var ms = 0; ms < 420; ms += 60) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.getTopLeft(find.byKey(old, skipOffstage: false)), Offset.zero);
        expect(tester.getTopLeft(find.byKey(next)), Offset.zero);
        final both = await seen(tester);
        expect(math.min(both.old, both.next), lessThan(0.05));
      }
      navigator.pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a page that makes something new rises over the page it belongs to', (tester) async {
    final navigator = await open(tester, tabs: true);
    navigator.push(after(sheet: true)).ignore();
    await tester.pump();
    var top = size.height;
    for (var ms = 0; ms < 400; ms += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = tester.getTopLeft(find.byKey(next)).dy;
      expect(now, lessThanOrEqualTo(top));
      if (now > 0) expect(tester.getTopLeft(find.byKey(old)), Offset.zero);
      top = now;
    }
    expect(top, 0);

    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getTopLeft(find.byKey(next)).dy, greaterThan(60));
    expect(await look(tester, const Offset(100, 50)), isNot(bg));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(next), findsNothing);
  });

  testWidgets('a back swipe shows the page below, whole and still', (tester) async {
    Future<void> system(String method, [double? progress]) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/backgesture',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(
              method,
              progress == null
                  ? null
                  : {
                      'touchOffset': [100 * progress, 150.0],
                      'progress': progress,
                      'swipeEdge': 0,
                    },
            ),
          ),
          (_) {},
        );

    final navigator = await open(tester, tabs: true);
    navigator.push(after()).ignore();
    await tester.pumpAndSettle();
    await system('startBackGesture', 0);
    await system('updateBackGestureProgress', 0.6);
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(old)), Offset.zero);
    expect(tester.getSize(find.byKey(old)), size);
    expect(await look(tester, const Offset(1, 50)), red);

    await system('cancelBackGesture');
    await tester.pumpAndSettle();
    expect((await seen(tester)).next, closeTo(1, 0.01));

    await system('startBackGesture', 0);
    await system('updateBackGestureProgress', 0.6);
    await tester.pump();
    await system('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byKey(next), findsNothing);
    expect(await seen(tester), (old: 1.0, next: 0.0));
  });
}
