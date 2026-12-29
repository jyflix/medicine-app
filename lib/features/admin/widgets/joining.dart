import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/brand.dart';
import '../../../core/edition.dart';
import '../../../core/state/settings.dart';

/// How a phone that has only just got the app finds this pharmacy: a sentence to send along.
/// Null in the demo, which is on every phone already.
final wayInProvider = Provider<String?>((ref) {
  final address = ref.watch(settingsProvider.select((s) => s.server));
  final server = Uri.tryParse(address);
  if (server == null || server.authority.isEmpty) return null;
  // The app of a pharmacy opens there by itself.
  return address == ref.watch(editionProvider).server
      ? 'Get the $appName app.'
      : 'Get the $appName app, tap "Connect to your pharmacy" and type ${server.authority}.';
});
