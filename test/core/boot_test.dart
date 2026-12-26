import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/boot.dart';

import '../support/shots.dart';

void main() {
  /// Opens an app that takes [load] ms to start.
  Future<void> open(WidgetTester tester, {required int load}) async {
    usePhone(tester);
    addTearDown(() => Boot.calm = false);
    await tester.pumpWidget(
      Boot(
        start: () => Future.delayed(
          Duration(milliseconds: load),
          () => const Directionality(textDirection: TextDirection.ltr, child: Text('Open')),
        ),
      ),
    );
  }

  Future<void> pass(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  for (final load in [40, 400, 680, 800, 2400]) {
    testWidgets('nothing goes on moving behind an app that took $load ms', (tester) async {
      await open(tester, load: load);
      await pass(tester, load + 4000);
      expect(find.text('Open').hitTestable(), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  for (final load in [40, 800, 2400]) {
    testWidgets('each half of the capsule lands on the other colour after $load ms', (
      tester,
    ) async {
      await open(tester, load: load);
      await pass(tester, load);
      final middle = phone.center(Offset.zero);
      var frames = 0;
      while ((await look(tester, Offset(middle.dx + 2, 40))).r < 0.5) {
        expect(frames++, lessThan(200), reason: 'the second colour never reached the middle');
        await tester.pump(const Duration(milliseconds: 20));
      }
      await pass(tester, 40);
      // It stays like this while the name comes, which leaves the upper edge free.
      for (var i = 0; i < 6; i++) {
        expect(await look(tester, middle + const Offset(-30, -26)), isColor(Boot.butter));
        expect(await look(tester, middle + const Offset(30, -26)), isColor(Boot.green));
        await tester.pump(const Duration(milliseconds: 80));
      }
      await pass(tester, 2000);
    });
  }

  group('no opening for somebody who asked for less motion', () {
    final asked = <String, void Function(WidgetTester)>{
      'on Android': (tester) => tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true),
      'on an iPhone': (tester) => tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true),
      'in the app': (_) => Boot.calm = true,
    };
    for (final MapEntry(key: where, value: ask) in asked.entries) {
      testWidgets(where, (tester) async {
        final felt = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
          return null;
        });
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        await open(tester, load: 1500);
        // An iPhone says so a moment after the first frame, and the app has to read it first.
        await pass(tester, 100);
        ask(tester);
        await pass(tester, 1300);
        expect(tester.binding.transientCallbackCount, 0, reason: 'the capsule does not tumble');
        await pass(tester, 140);
        expect(find.text('Open').hitTestable(), findsOneWidget);
        expect(felt, isEmpty);
      });

      testWidgets('$where, and a start that fails stands still as well', (tester) async {
        usePhone(tester);
        addTearDown(() => Boot.calm = false);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        ask(tester);
        await tester.pumpWidget(Boot(start: () async => throw StateError('disk')));
        await pass(tester, 1000);
        expect(tester.takeException(), isStateError);
        expect(find.text('Try again').hitTestable(), findsOneWidget);
        expect(tester.binding.transientCallbackCount, 0);
      });
    }
  });
}
