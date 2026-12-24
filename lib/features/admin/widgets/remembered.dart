import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/store.dart';

/// Orders whose low rating has been opened. That is all there is to do about one, so it
/// leaves the overview for good.
final seenRatingsProvider = NotifierProvider<RememberedIds, Set<String>>(
  () => RememberedIds('admin.seen-ratings'),
);

/// People whose approval has to wait. They stay on the people screen, folded away.
final setAsideProvider = NotifierProvider<RememberedIds, Set<String>>(
  () => RememberedIds('admin.set-aside'),
);

/// Records this phone remembers under [key], so that nobody has to deal with them twice.
final class RememberedIds extends Notifier<Set<String>> {
  RememberedIds(this.key);

  final String key;

  /// Older ones no longer matter by the time this many have come after them.
  static const _most = 60;

  @override
  Set<String> build() => {...?ref.watch(storeProvider).read(key)?.split(' ')};

  void add(String id) => _keep({...state, id});

  void remove(String id) => _keep({...state}..remove(id));

  void clear() => _keep(const {});

  void _keep(Set<String> ids) {
    state = {...ids.skip(ids.length > _most ? ids.length - _most : 0)};
    ref.read(storeProvider).write(key, state.isEmpty ? null : state.join(' '));
  }
}
