import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart' show AppFault;

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// What somebody deleted a moment ago. It is gone from the screens at once, and from the
/// records when the chance to undo has passed. That way undo brings back all of it: a reminder
/// that was made again would have lost every dose ticked off so far.
final removedProvider = NotifierProvider<Removals, Set<String>>(Removals.new);

final class Removals extends Notifier<Set<String>> {
  final _waiting = <String, (Timer, Future<void> Function())>{};

  /// A little longer than the message with "Undo" in it stays.
  static const grace = Duration(milliseconds: 5600);

  @override
  Set<String> build() {
    // Another account has nothing to do with it.
    ref.watch(meProvider.select((me) => me?.id));
    // Nobody can undo in an app that is put away, and it may not come back.
    final life = AppLifecycleListener(onHide: () => _waiting.keys.toList().forEach(_finish));
    ref.onDispose(() {
      life.dispose();
      for (final (timer, _) in _waiting.values) {
        timer.cancel();
      }
      _waiting.clear();
    });
    return const {};
  }

  void _add(String id, Future<void> Function() delete) {
    _waiting[id] = (Timer(grace, () => _finish(id)), delete);
    state = {...state, id};
  }

  void _restore(String id) {
    _waiting.remove(id)?.$1.cancel();
    state = {...state}..remove(id);
  }

  Future<void> _finish(String id) async {
    final (timer, delete) = _waiting.remove(id) ?? (null, null);
    timer?.cancel();
    await delete?.call();
    if (ref.mounted) state = {...state}..remove(id);
  }
}

/// [attempt] for work that may outlast the page it was asked on. What went wrong shows on
/// [overlay], over whatever page is open by then.
Future<void> attemptOn(OverlayState overlay, Future<void> Function() work) async {
  try {
    await work();
  } on Object catch (error) {
    if (!overlay.mounted) return;
    Haptics.error();
    Toast.show(
      overlay.context,
      error is AppFault ? error.message : 'Something went wrong. Please try again.',
      tone: Tone.bad,
      on: overlay,
    );
  }
}

/// Deletes the record with this [id] and offers to undo it for a few seconds. Safe to call
/// right before the page closes. If [delete] is refused the record comes back, with the reason.
void deleteWithUndo(
  BuildContext context,
  WidgetRef ref, {
  required String id,
  required String said,
  required Future<void> Function() delete,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final removals = ref.read(removedProvider.notifier);
  removals._add(id, () => attemptOn(overlay, delete));
  Toast.show(
    overlay.context,
    said,
    on: overlay,
    icon: Icons.delete_outline_rounded,
    action: 'Undo',
    onAction: () => removals._restore(id),
    stay: const Duration(seconds: 5),
  );
}
