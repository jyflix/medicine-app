import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/state/settings.dart';

import '../../integration_test/walk.dart';
import '../support/app_harness.dart';

/// The walk that `integration_test` takes on phones and simulators. Those are slow to start, so
/// this one notices first when a button on the way has got another name.
void main() {
  testWidgets('the walk for real phones finds its way', (tester) async {
    final app = await startApp(tester, welcomed: false, madeBy: true);
    app.container.read(settingsProvider.notifier).change((s) => s.copyWith(lively: true));
    final seen = <String>[];
    await walkThroughTheDemo(
      tester,
      picture: (name) async {
        seen.add(name);
        await shot(tester, 'device-$name');
      },
    );
    expect(seen, hasLength(13));
  });
}
