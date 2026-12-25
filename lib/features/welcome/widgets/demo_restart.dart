import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/reveal.dart';
import '../../../core/backend/local_backend.dart';
import '../../../core/kit.dart';
import '../../../core/state/mine.dart';
import '../../../core/state/reads.dart';
import '../../../core/state/store.dart';

/// Asks first, then takes the demo back to its first day and signs out. [title] and [body]
/// can say why it is being suggested.
Future<void> restartDemo(
  BuildContext context,
  WidgetRef ref, {
  String title = 'Start the demo again?',
  String body =
      'Every order, message and account you made in it is gone, and the pharmacy is as it was '
      'on the first day.',
}) async {
  final demo = ref.read(backendProvider);
  if (demo is! LocalBackend) return;
  final yes = await askFirst(
    context,
    title: title,
    body: body,
    confirm: 'Start again',
    cancel: 'Keep it as it is',
    danger: true,
  );
  if (!yes || !context.mounted) return;
  final pal = context.pal, store = ref.read(storeProvider);
  await attempt(
    context,
    () => RevealHost.of(context).doors(
      a: pal.primary,
      b: pal.accent,
      work: () async {
        await demo.reset();
        forgetPeople(store);
      },
    ),
  );
}
