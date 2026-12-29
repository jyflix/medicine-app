import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/brand.dart';
import '../../../core/state/reads.dart';

/// How somebody who is new in the team gets into this pharmacy: a sentence to send along. Null in
/// the demo, where nobody else can see them.
final wayInProvider = Provider<String?>(
  (ref) => ref.watch(backendProvider).isDemo
      ? null
      : 'Get the $appName app and sign in with your mobile number.',
);
