import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/state/reads.dart';
import '../../core/state/store.dart';

/// A few words kept on this phone for each account, until they sign out: what people look for
/// in a pharmacy says something about their health.
abstract base class _Kept extends Notifier<List<String>> {
  static const _names = ['searches', 'waiting'];

  String get name;
  String? _key;

  @override
  List<String> build() {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    _key = me == null ? null : '$name:$me';
    if (me == null) return const [];
    final store = ref.watch(storeProvider);
    final session = ref.watch(backendProvider).session;
    // This runs the moment the session ends. All lists go, as this may be the only one that
    // was looked at today.
    ref.onDispose(() {
      if (session.value != null) return;
      for (final name in _names) {
        store.write('$name:$me', null);
      }
    });
    final saved = store.read(_key!);
    if (saved == null) return const [];
    try {
      return [for (final word in jsonDecode(saved) as List<Object?>) '$word'];
    } on FormatException {
      return const [];
    }
  }

  void _write(List<String> words) {
    if (_key case final key?) {
      ref.read(storeProvider).write(key, words.isEmpty ? null : jsonEncode(words));
    }
  }

  void _keep(List<String> words) {
    state = words;
    _write(words);
  }
}

/// The last eight searches that led somewhere, newest first.
final recentSearchesProvider = NotifierProvider<RecentSearches, List<String>>(RecentSearches.new);

final class RecentSearches extends _Kept {
  static const most = 8;

  @override
  String get name => 'searches';

  void add(String words) {
    final clean = words.trim();
    if (clean.length < 2) return;
    _keep([clean, ..._without(clean)].take(most).toList());
  }

  void remove(String words) => _keep(_without(words));
  void clear() => _keep(const []);

  List<String> _without(String words) => [
    ...state.where((w) => w.toLowerCase() != words.toLowerCase()),
  ];
}

/// Saved products that were out of stock when this phone last looked, by id.
final waitingProvider = NotifierProvider<WaitingList, List<String>>(WaitingList.new);

final class WaitingList extends _Kept {
  @override
  String get name => 'waiting';

  @override
  List<String> build() {
    final known = super.build();
    final saved = ref.watch(meProvider)?.favourites ?? const [];
    final next = [
      ...known.where(saved.contains),
      for (final id in saved)
        if (!known.contains(id))
          if (ref.row(Col.products, id) case final p? when !p.inStock) id,
    ];
    if (!listEquals(next, known)) _write(next);
    return next;
  }

  /// The person knows that it is back.
  void seen(String id) => _keep([...state.where((w) => w != id)]);
}

/// Saved products that can be bought again after they had run out.
final backInStockProvider = Provider<List<Product>>(
  (ref) => [
    for (final id in ref.watch(waitingProvider))
      if (ref.row(Col.products, id) case final p? when p.active && p.inStock) p,
  ],
);
