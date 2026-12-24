import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('probe', () {
    const ms = 1400;
    final a = Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: const Interval(1040 / ms, 1110 / ms)));
    for (final t in [0, 200, 600, 860, 1040, 1080, 1110, 1200]) {
      // ignore: avoid_print
      print('$t ${a.transform(t / ms)}');
    }
  });

  testWidgets('fade in flow', (tester) async {
    final run = AnimationController(vsync: tester, duration: const Duration(milliseconds: 1400));
    final a = run.drive(Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: const Interval(.74, .79))));
    a.addListener(() {});
    run.forward().ignore();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      // ignore: avoid_print
      print('${run.value} ${a.value}');
    }
    run.dispose();
  });
}
