import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/unsent.dart';

/// What somebody deleted a moment ago. It is gone from the screens at once, and from the
/// records when the chance to undo has passed. That way undo brings back all of it: a reminder
/// that was made again would have lost every dose ticked off so far.
final removedProvider = NotifierProvider<Removals, Set<String>>(Removals.new);

/// Holds the ids of what is gone from the screens. Each record is deleted when [grace] is over, or
/// earlier when the app is put away or somebody signs out.
final class Removals extends Notifier<Set<String>> {
  final _waiting = <String, (Timer, Future<void> Function())>{};

  /// How long the message with "Undo" in it stays.
  static Duration get regret => Toast.timeFor(const Duration(seconds: 5));

  /// How long a record waits before it is deleted: a little longer than [regret], so that a late
  /// tap on "Undo" still counts.
  static Duration get grace => regret + const Duration(milliseconds: 600);

  @override
  Set<String> build() {
    // Another account has nothing to do with it.
    ref.watch(meProvider.select((me) => me?.id));
    // Nobody can undo in an app that is put away, and it may not come back.
    final life = AppLifecycleListener(onHide: finishAll);
    ref.sendsBeforeLeaving(finishAll);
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

  /// Deletes now what still waits.
  Future<void> finishAll() async {
    await Future.wait([..._waiting.keys].map(_finish));
  }

  Future<void> _finish(String id) async {
    final (timer, delete) = _waiting.remove(id) ?? (null, null);
    timer?.cancel();
    await delete?.call();
    if (ref.mounted) state = {...state}..remove(id);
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
  final anywhere = Overlay.of(context, rootOverlay: true).context;
  final removals = ref.read(removedProvider.notifier);
  removals._add(id, () => attempt(anywhere, delete));
  Toast.show(
    anywhere,
    said,
    icon: Icons.delete_outline_rounded,
    action: 'Undo',
    onAction: () => removals._restore(id),
    stay: Removals.regret,
  );
}
