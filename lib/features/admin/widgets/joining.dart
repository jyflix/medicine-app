import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/brand.dart';
import '../../../core/state/settings.dart';

/// How a phone that has only just got the app finds this pharmacy: a sentence to send along.
/// Null in the demo, which is on every phone already.
final wayInProvider = Provider<String?>((ref) {
  final server = Uri.tryParse(ref.watch(settingsProvider.select((s) => s.server)));
  return server == null || server.authority.isEmpty
      ? null
      : 'Get the $appName app, tap "Connect to your pharmacy" and type ${server.authority}.';
});
