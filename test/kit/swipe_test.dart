import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/swipe_to_confirm.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

/// What a hand can do with the capsule besides sliding it across.
void main() {
  const how = 'Slide it across,\nor hold it';
  final track = find.byType(SwipeToConfirm);
  var orders = 0;
  setUp(() => orders = 0);

  Future<void> show(WidgetTester tester, {bool still = false, bool on = true}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(size: phone, disableAnimations: still),
            child: Center(
              child: SizedBox(
                width: 350,
                child: SwipeToConfirm(
                  label: 'Swipe to order',
                  onConfirmed: on ? () async => orders++ : null,
                ),
              ),
            ),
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

  /// Where the arrow on the capsule is.
  double arrow(WidgetTester tester) =>
      tester.getCenter(find.byIcon(Icons.arrow_forward_rounded)).dx;

  /// The middle of the capsule at the start of the track.
  Offset capsule(WidgetTester tester) => tester.getRect(track).centerLeft + const Offset(55, 0);

  testWidgets('a tap shows which way it goes and how it works, and orders nothing', (tester) async {
    await show(tester);
    final start = arrow(tester);
    for (final at in [capsule(tester), tester.getCenter(track)]) {
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(at);
        var far = 0.0;
        for (var ms = 0; ms < 1000; ms += 20) {
          await tester.pump(const Duration(milliseconds: 20));
          far = [far, arrow(tester) - start].reduce((a, b) => a > b ? a : b);
        }
        // The track is 350 wide, and 240 of it is the way across.
        expect(far, inInclusiveRange(60, 100), reason: 'about a third of the way');
        expect(arrow(tester), moreOrLessEquals(start, epsilon: 2), reason: 'and back');
        expect(find.text(how), findsOne);
        expect(find.text('Swipe to order'), findsNothing);
      }
    }
    await pass(tester, 2400);
    expect(find.text('Swipe to order'), findsOne);
    expect(find.text(how), findsNothing);
    expect(orders, 0);
  });

  testWidgets('a keyboard gets to it and says yes with Enter', (tester) async {
    await show(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await pass(tester, 100);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pass(tester, 2400);
    expect(orders, 1, reason: 'The second one came while it was at work');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await pass(tester, 2400);
    expect(orders, 2, reason: 'It is still where the keyboard is');
    await show(tester, on: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pass(tester, 2400);
    expect(orders, 2);
  });

  testWidgets('a finger that rests on it takes it to the end', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(capsule(tester));
    await pass(tester, 500);
    expect(arrow(tester), greaterThan(capsule(tester).dx + 60), reason: 'it is on its way');
    expect(orders, 0);
    await pass(tester, 420);
    expect(orders, 1, reason: 'within a second');
    await finger.up();
    await pass(tester, 2400);
    expect(orders, 1);
  });

  testWidgets('a finger lifted too early lets it spring back', (tester) async {
    await show(tester);
    final start = arrow(tester);
    final finger = await tester.startGesture(capsule(tester));
    await pass(tester, 400);
    await finger.up();
    await pass(tester, 900);
    expect(arrow(tester), moreOrLessEquals(start, epsilon: 2));
    expect(orders, 0);
    expect(find.text(how), findsOne);
    await pass(tester, 1600);
  });

  testWidgets('a finger resting beside the capsule does nothing', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(tester.getCenter(track) + const Offset(60, 0));
    await pass(tester, 1500);
    expect(orders, 0);
    await finger.up();
    await pass(tester, 2400);
    expect(orders, 0);
  });

  testWidgets('it follows a finger that starts to slide after resting', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(capsule(tester));
    await pass(tester, 260);
    await finger.moveBy(const Offset(24, 0));
    await tester.pump(const Duration(milliseconds: 16));
    final at = arrow(tester);
    await pass(tester, 1200);
    expect(arrow(tester), moreOrLessEquals(at, epsilon: 1), reason: 'it waits for the finger');
    expect(orders, 0);
    await finger.moveBy(const Offset(200, 0));
    await finger.up();
    await pass(tester, 2400);
    expect(orders, 1);
  });

  testWidgets('with less movement only the words change', (tester) async {
    await show(tester, still: true);
    final start = arrow(tester);
    await tester.tapAt(tester.getCenter(track));
    for (var ms = 0; ms < 600; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(arrow(tester), start);
    }
    expect(find.text(how), findsOne);
    await pass(tester, 2400);
    expect(find.text('Swipe to order'), findsOne);
    final finger = await tester.startGesture(capsule(tester));
    await pass(tester, 960);
    expect(orders, 1, reason: 'holding works all the same');
    await finger.up();
    await pass(tester, 2400);
  });

  testWidgets('is still when it cannot be used, also in the middle of it', (tester) async {
    await show(tester, on: false);
    await tester.tapAt(tester.getCenter(track));
    await pass(tester, 300);
    expect(find.text(how), findsNothing);

    await show(tester);
    final start = arrow(tester);
    final finger = await tester.startGesture(capsule(tester));
    await pass(tester, 500);
    await show(tester, on: false);
    await pass(tester, 900);
    expect(arrow(tester), moreOrLessEquals(start, epsilon: 2));
    await finger.up();
    expect(orders, 0);
  });

  testWidgets('the hand feels the tap and the end of the way', (tester) async {
    final touches = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'HapticFeedback.vibrate') touches.add(call.arguments);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await show(tester);
    await tester.tapAt(tester.getCenter(track));
    await pass(tester, 700);
    expect(touches, ['HapticFeedbackType.selectionClick']);
    touches.clear();
    final finger = await tester.startGesture(capsule(tester));
    await pass(tester, 940);
    expect(touches, ['HapticFeedbackType.mediumImpact']);
    await finger.up();
    await pass(tester, 2400);
  });
}
