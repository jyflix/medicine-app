import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/icon_words.dart';
import 'package:pharmacy/core/widgets/swipe_to_confirm.dart';
import 'package:pharmacy/features/staff/step_button.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';
import '../support/words.dart';

void main() {
  setUpAll(loadFonts);
  final pal = Pal.of(Role.customer, Brightness.light);

  /// Puts [child] in the middle of a phone. [still] asks for less movement.
  Future<void> show(WidgetTester tester, Widget child, {bool still = false}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(size: phone, disableAnimations: still),
            child: Center(child: SizedBox(width: 300, child: child)),
          ),
        ),
      ),
    );
  }

  Future<void> pass(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// How much of these words can be seen, 0 to 1.
  double seen(WidgetTester tester, String words) {
    var share = 0.0;
    for (final found in find.text(words).evaluate()) {
      var through = 1.0;
      found.visitAncestorElements((parent) {
        if (parent.widget case Opacity(:final opacity)) through *= opacity;
        return parent.widget is! Scaffold;
      });
      if (through > share) share = through;
    }
    return share;
  }

  group('a button that goes on to the next step', () {
    Widget button(String label, {Object? step, ButtonTone tone = ButtonTone.primary}) =>
        CapsuleButton(label: label, step: step, tone: tone, onPressed: () {});

    testWidgets('never shows two labels at once', (tester) async {
      await show(tester, button('Accept order', step: 1));
      final before = tester.state(find.byType(CapsuleButton));
      await show(tester, button('Check prescription', step: 2));
      for (var ms = 0; ms <= 360; ms += 20) {
        final old = seen(tester, 'Accept order'), next = seen(tester, 'Check prescription');
        expect(old == 0 || next == 0, isTrue, reason: '$old and $next after $ms ms');
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('Accept order'), findsNothing);
      expect(seen(tester, 'Check prescription'), 1);
      expect(tester.state(find.byType(CapsuleButton)), same(before), reason: 'one and the same');
      expect(find.bySemanticsLabel('Check prescription'), findsOneWidget);
    });

    testWidgets('changes colour on the way instead of in one jump', (tester) async {
      await show(tester, button('Accept', step: 1));
      final edge = tester.getRect(find.byType(CapsuleButton)).centerLeft + const Offset(12, 0);
      expect(await look(tester, edge), isColor(pal.primary));
      await show(tester, button('Wait', step: 2, tone: ButtonTone.soft));
      await tester.pump(const Duration(milliseconds: 160));
      final between = await look(tester, edge);
      expect(between, isNot(isColor(pal.primary)));
      expect(between, isNot(isColor(pal.soft)));
      await pass(tester, 300);
      expect(await look(tester, edge), isColor(pal.soft));
    });

    testWidgets('has other words for the same step at once', (tester) async {
      await show(tester, button('3 items left', step: 'ticking'));
      await show(tester, button('2 items left', step: 'ticking'));
      expect(find.text('3 items left'), findsNothing);
      expect(seen(tester, '2 items left'), 1);
    });

    testWidgets('jumps when less movement is asked for', (tester) async {
      await show(tester, button('Accept order', step: 1), still: true);
      await show(tester, button('Packed', step: 2, tone: ButtonTone.soft), still: true);
      expect(find.text('Accept order'), findsNothing);
      expect(seen(tester, 'Packed'), 1);
      final edge = tester.getRect(find.byType(CapsuleButton)).centerLeft + const Offset(12, 0);
      expect(await look(tester, edge), isColor(pal.soft));
    });

    testWidgets('may hug words of any length', (tester) async {
      Widget small(String label, Object step) =>
          CapsuleButton(label: label, step: step, expand: false, small: true, onPressed: () {});
      await show(tester, Center(child: small('A label that is rather long', 1)));
      await show(tester, Center(child: small('Short', 2)));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
      expect(seen(tester, 'A label that is rather long'), greaterThan(0.3));
    });
  });

  group('the icon of a button', () {
    /// Whether it can be seen in a button that is [width] wide.
    Future<bool> pictured(
      WidgetTester tester,
      String label,
      double width, {
      double text = 1,
      bool expand = true,
    }) async {
      await show(
        tester,
        MediaQuery(
          data: MediaQueryData(size: phone, textScaler: TextScaler.linear(text)),
          child: Center(
            child: SizedBox(
              width: width,
              child: Center(
                child: CapsuleButton(
                  label: label,
                  icon: Icons.check_rounded,
                  expand: expand,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tornWords(tester, find.byType(CapsuleButton)), isEmpty, reason: '$label in $width');
      return tester
          .renderObject<RenderIconWords>(find.byType(IconWords))
          .paintsChild(tester.renderObject(find.byType(Icon)));
    }

    testWidgets('goes before a word is torn', (tester) async {
      // Beside "Refuse" on a small phone, with the letters that Android calls the largest.
      expect(await pictured(tester, 'Approve', 155, text: 1.3), isFalse);
      final button = tester.getCenter(find.byType(CapsuleButton));
      expect(tester.getCenter(find.text('Approve')).dx, moreOrLessEquals(button.dx, epsilon: 1));
      expect(find.bySemanticsLabel('Approve'), findsOneWidget);

      expect(await pictured(tester, 'Approve', 155), isTrue);
      expect(await pictured(tester, 'Approve', 200, text: 1.3), isTrue);
    });

    testWidgets('stays where words fit into two lines', (tester) async {
      expect(await pictured(tester, 'Give to rider', 155), isTrue);
      expect(tester.getSize(find.text('Give to rider')).height, greaterThan(30));
      expect(await pictured(tester, 'Give to rider', 300), isTrue);
      expect(tester.getSize(find.text('Give to rider')).height, lessThan(30));
    });

    testWidgets('is as near to the words in a button that hugs them', (tester) async {
      expect(await pictured(tester, 'Pack', 300, expand: false), isTrue);
      final icon = tester.getRect(find.byType(Icon)), words = tester.getRect(find.text('Pack'));
      expect(words.left - icon.right, moreOrLessEquals(9, epsilon: 0.1));
      expect(icon.center.dy, moreOrLessEquals(words.center.dy, epsilon: 0.6));
      final button = tester.getRect(find.byType(CapsuleButton));
      expect(icon.left - button.left, moreOrLessEquals(24, epsilon: 0.6));
      expect(button.right - words.right, moreOrLessEquals(24, epsilon: 0.6));
    });
  });

  testWidgets('the halves of a waiting button stay where they are when the next tumble begins', (
    tester,
  ) async {
    final answer = Completer<void>();
    await show(tester, CapsuleButton(label: 'Place order', onPressed: () => answer.future));
    final middle = tester.getCenter(find.byType(CapsuleButton));
    await tester.tap(find.text('Place order'));
    var now = 0;
    // Each tumble takes 1250 ms and is half a turn. Nothing turns around its end.
    for (final (end, below, above) in [
      (1360, pal.accent, pal.primary),
      (2610, pal.primary, pal.accent),
    ]) {
      await pass(tester, end - 120 - now);
      for (now = end - 120; now < end + 120; now += 20) {
        expect(await look(tester, middle + const Offset(-9, 9)), isColor(below), reason: '$now ms');
        expect(await look(tester, middle + const Offset(9, -9)), isColor(above), reason: '$now ms');
        await tester.pump(const Duration(milliseconds: 20));
      }
    }
    answer.complete();
    await pass(tester, 2000);
  });

  testWidgets('the step button shows its check and is then ready for the next step', (
    tester,
  ) async {
    final steps = <String>[];
    var step = 0;
    late StateSetter turn;
    await show(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          turn = setState;
          return StepButton(
            step: step,
            label: ['Accept', 'Packed', 'Give to rider'][step],
            onPressed: () async {
              steps.add('$step');
              await Future<void>.delayed(const Duration(milliseconds: 40));
              // The order has moved on before the button has shown its check.
              turn(() => step++);
            },
          );
        },
      ),
    );
    await tester.tap(find.byType(CapsuleButton));
    await pass(tester, 400);
    expect(find.text('Packed'), findsNothing, reason: 'the check comes first');
    await pass(tester, 700);
    expect(seen(tester, 'Packed'), 1);
    await tester.tap(find.byType(CapsuleButton));
    await pass(tester, 1100);
    expect(steps, ['0', '1'], reason: 'it can be pressed again as soon as it can be read');
    expect(seen(tester, 'Give to rider'), 1);
  });

  group('swipe to confirm', () {
    Future<void> swipe(WidgetTester tester) async {
      final track = tester.getRect(find.byType(SwipeToConfirm));
      final finger = await tester.startGesture(track.centerLeft + const Offset(40, 0));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(const Offset(24, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pump();
    }

    testWidgets('fills up with both colours, and one closes over the other when it is done', (
      tester,
    ) async {
      final answer = Completer<void>();
      await show(
        tester,
        SwipeToConfirm(label: 'Swipe', done: 'Placed', onConfirmed: () => answer.future),
      );
      final track = tester.getRect(find.byType(SwipeToConfirm));
      final left = track.centerLeft + const Offset(24, 0);
      final right = track.centerRight - const Offset(24, 0);
      await swipe(tester);
      for (var ms = 0; ms < 600; ms += 60) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(await look(tester, right), isColor(pal.accent), reason: 'after $ms ms');
      }
      expect(await look(tester, left), isColor(pal.primary));
      expect(await look(tester, track.center - const Offset(42, 0)), isColor(pal.primary));
      expect(await look(tester, track.center + const Offset(42, 0)), isColor(pal.accent));
      expect(find.text('Placed'), findsNothing);

      answer.complete();
      await pass(tester, 400);
      expect(await look(tester, left), isColor(pal.primary));
      expect(await look(tester, right), isColor(pal.primary));
      expect(find.text('Placed'), findsOneWidget);
      await pass(tester, 2400);
      expect(find.text('Placed'), findsNothing);
      expect(find.text('Swipe'), findsOneWidget);
    });

    testWidgets('does not make anybody wait when the answer is there at once', (tester) async {
      await show(tester, SwipeToConfirm(label: 'Swipe', onConfirmed: () async {}));
      await swipe(tester);
      await pass(tester, 340);
      expect(find.text('Done'), findsNothing, reason: 'it closes first');
      await pass(tester, 40);
      expect(find.text('Done'), findsOneWidget);
      await pass(tester, 2400);
    });

    testWidgets('comes back in both colours when it is refused', (tester) async {
      await show(
        tester,
        SwipeToConfirm(
          label: 'Swipe',
          onConfirmed: () async {
            await Future<void>.delayed(const Duration(milliseconds: 400));
            throw const AppFault.denied();
          },
        ),
      );
      final track = tester.getRect(find.byType(SwipeToConfirm));
      await swipe(tester);
      await pass(tester, 1400);
      expect(await look(tester, track.centerLeft + const Offset(24, 0)), isColor(pal.primary));
      expect(await look(tester, track.centerLeft + const Offset(66, 0)), isColor(pal.accent));
      expect(find.text('Swipe'), findsOneWidget);
      await pass(tester, 5000);
    });
  });
}
