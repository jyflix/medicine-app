import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'reads.dart';
import 'store.dart';

/// What this phone keeps for the signed-in person until they sign out, such as their basket or
/// a message they have not sent. Whoever signs in after them finds nothing of it.
///
/// In the demo it stays, so a basket is still there after a look at the shop from behind the
/// counter.
final myStoreProvider = Provider<Store>((ref) {
  final backend = ref.watch(backendProvider);
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  if (me == null) return MemoryStore();
  final mine = _Mine(ref.watch(storeProvider), me);
  ref.onDispose(() {
    if (!backend.isDemo && backend.session.value?.userId != me) mine._leave();
  });
  return mine;
});

/// Forgets what was kept for anybody, for when the demo starts again, or when nobody can sign out of
/// a pharmacy any more.
void forgetPeople(Store store) => _forget(store, _Mine._people);

void _forget(Store store, String start) {
  for (final key in [...store.keys.where((k) => k.startsWith(start))]) {
    store.write(key, null);
  }
}

final class _Mine implements Store {
  _Mine(this._all, String me) : _start = '$_people$me.';

  static const _people = 'person.';

  final Store _all;
  final String _start;
  bool _over = false;

  @override
  Iterable<String> get keys => [
    for (final key in _all.keys)
      if (key.startsWith(_start)) key.substring(_start.length),
  ];

  @override
  String? read(String key) => _all.read('$_start$key');

  /// A page on its way off the screen may still have something to keep. That is too late.
  @override
  void write(String key, String? value) {
    if (!_over) _all.write('$_start$key', value);
  }

  void _leave() {
    _over = true;
    _forget(_all, _start);
  }
}
