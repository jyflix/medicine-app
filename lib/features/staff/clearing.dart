import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../../core/state/unsent.dart';
import '../../core/widgets/toast.dart' show Toast;

/// A batch on one product's shelf.
typedef BatchKey = ({String productId, String batchNo});

/// The batches that are being cleared away and can still be brought back.
final clearingProvider = NotifierProvider<Clearing, Set<BatchKey>>(Clearing.new);

/// Takes expired batches off the shelf, a few seconds after somebody asked for it.
///
/// Once such a batch is gone it can never be put back, so "Undo" has to come before the count
/// changes and not after. Until then it is only out of sight on this phone.
final class Clearing extends Notifier<Set<BatchKey>> {
  /// How long it can be taken back. The message that offers it stays just as long.
  static Duration get regret => Toast.timeFor(const Duration(seconds: 5));

  final _waiting = <BatchKey, (Timer, void Function(Object error))>{};

  @override
  Set<BatchKey> build() {
    ref.watch(sessionProvider.select((s) => s?.userId));
    // Nobody undoes anything from the home screen, and the phone may close the app there.
    final life = AppLifecycleListener(onHide: _sendAll);
    ref.sendsBeforeLeaving(_sendAll);
    ref.onDispose(() {
      life.dispose();
      for (final (timer, _) in _waiting.values) {
        timer.cancel();
      }
      _waiting.clear();
    });
    return const {};
  }

  /// Hides [batches] now and takes them off the count once it is too late to [undo]. If that
  /// is refused they are back, and [onFault] says why.
  void clear(Iterable<BatchKey> batches, {required void Function(Object error) onFault}) {
    for (final key in batches) {
      _waiting[key]?.$1.cancel();
      _waiting[key] = (Timer(regret, () => _send(key)), onFault);
    }
    state = {...state, ...batches};
  }

  void undo(Iterable<BatchKey> batches) {
    for (final key in batches) {
      _waiting.remove(key)?.$1.cancel();
    }
    state = state.difference(batches.toSet());
  }

  Future<void> _sendAll() => Future.wait([..._waiting.keys].map(_send));

  Future<void> _send(BatchKey key) async {
    final (timer, onFault) = _waiting.remove(key)!;
    timer.cancel();
    try {
      await ref.read(apiProvider).adjustStock(key.productId, key.batchNo, 0, 'Expired');
    } on Object catch (error) {
      if (ref.mounted) onFault(error);
    }
    if (ref.mounted) state = {...state}..remove(key);
  }
}

/// [p] without the batches in [leaving].
Product withoutLeaving(Product p, Set<BatchKey> leaving) => leaving.isEmpty
    ? p
    : p.batches.any((b) => leaving.contains((productId: p.id, batchNo: b.batchNo)))
    ? p.copyWith(
        batches: [
          for (final b in p.batches)
            if (!leaving.contains((productId: p.id, batchNo: b.batchNo))) b,
        ],
      )
    : p;
