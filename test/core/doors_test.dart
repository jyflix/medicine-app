import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/reveal.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

void main() {
  final pal = Pal.of(Role.rider, Brightness.light);
  const page = Color(0xFFFFFFFF);

  testWidgets('the doors click when they meet, and nobody waits behind them', (tester) async {
    usePhone(tester);
    final host = GlobalKey<RevealHostState>();
    var clock = 0;
    int? clicked;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'HapticFeedback.vibrate') clicked ??= clock;
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData.fromView(tester.view),
          child: RevealHost(
            key: host,
            child: const ColoredBox(color: page, child: SizedBox.expand()),
          ),
        ),
      ),
    );

    /// Whether the page shows anywhere at the seam or at the edges.
    Future<bool> covered() async {
      final image = await grab(tester);
      final bytes = (await tester.runAsync(image.toByteData))!;
      image.dispose();
      return [const Offset(195, 60), const Offset(2, 60), const Offset(387, 780)].every((at) {
        final i = (at.dy.round() * image.width + at.dx.round()) * 4;
        return bytes.getUint8(i) != 255 || bytes.getUint8(i + 1) != 255;
      });
    }

    for (final from in [const Rect.fromLTWH(20, 560, 350, 92), null]) {
      clock = 0;
      clicked = null;
      var done = false;
      unawaited(
        host.currentState!
            .doors(from: from, a: pal.primary, b: pal.accent, work: () async {})
            .whenComplete(() => done = true),
      );
      while (!done && clock < 3000) {
        await tester.pump(const Duration(milliseconds: 10));
        clock += 10;
        if (clicked == clock) expect(await covered(), isTrue, reason: 'it clicks when it is shut');
      }
      expect(clicked, inInclusiveRange(150, 310), reason: 'from $from');
      expect(clock, lessThan(1000), reason: 'from $from');
      await tester.pump();
      expect(host.currentState!.busy, isFalse);
    }
  });
}
