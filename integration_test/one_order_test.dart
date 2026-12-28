import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pharmacy/main.dart' as app;

import 'walk.dart';

/// One order on a real phone or simulator, from the first start of the app to the packed bag, and
/// then a look at the same shop through the eyes of everybody else in it.
///
/// Storage, keychain, fonts and the drawing engine are those of the phone. Only the other people
/// are played by the demo. With a phone connected or a simulator running:
///
/// ```sh
/// flutter test integration_test
/// ```
///
/// To get a picture of every step as well, in `build/device`:
///
/// ```sh
/// flutter drive --driver=test_driver/integration_test.dart \
///   --target=integration_test/one_order_test.dart
/// ```
void main() {
  final phone = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    // Draws every frame, as the app does in real life, and not only those the test asks for.
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('an order goes from the basket to the packed bag', (tester) async {
    app.main();
    var surfaceIsImage = false;
    await walkThroughTheDemo(
      tester,
      picture: (name) async {
        if (defaultTargetPlatform == TargetPlatform.android && !surfaceIsImage) {
          // Android can only be photographed this way.
          await phone.convertFlutterSurfaceToImage();
          surfaceIsImage = true;
        }
        await tester.pump();
        await phone.takeScreenshot(name);
      },
    );
  }, timeout: const Timeout(Duration(minutes: 10)));
}
