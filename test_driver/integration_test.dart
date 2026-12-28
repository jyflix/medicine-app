import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// The half of a device test that runs on the computer: saves the pictures the phone sends as
/// `build/device/<name>.png`.
Future<void> main() => integrationDriver(
  onScreenshot: (name, bytes, [args]) async {
    final file = await File('build/device/$name.png').create(recursive: true);
    await file.writeAsBytes(bytes);
    return true;
  },
);
