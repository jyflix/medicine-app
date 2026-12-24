import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/shots.dart';

/// Runs around every test file. Fonts have to be there before a test starts: loading them
/// halfway would lay everything out again.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  await testMain();
}
