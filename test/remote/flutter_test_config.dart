import 'dart:async';

/// These tests talk to a real server on this machine. They must run without the widget
/// binding, which replaces every network connection with a fake one.
Future<void> testExecutable(FutureOr<void> Function() testMain) async => testMain();
