import 'dart:async';

import '../../test/flutter_test_config.dart' as app;

/// The pictures need the app's own fonts, as its tests do.
Future<void> testExecutable(FutureOr<void> Function() testMain) => app.testExecutable(testMain);
