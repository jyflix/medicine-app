// The two lists that a phone keeps for a customer: what they searched for last, and the saved
// products that were out of stock.

import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/mine.dart';
import '../../core/state/reads.dart';

/// A short list that stays on this phone, and goes when its owner signs out. What people look for
/// in a pharmacy says something about their health.
abstract base class _Kept extends Notifier<List<String>> {
  /// What the list is stored under.
  String get name;

  @override
  List<String> build() {
    final saved = ref.watch(myStoreProvider).read(name);
    if (saved == null) return const [];
    try {
      return [for (final word in jsonDecode(saved) as List<Object?>) '$word'];
    } on FormatException {
      return const [];
    }
  }

  void _write(List<String> words) =>
      ref.read(myStoreProvider).write(name, words.isEmpty ? null : jsonEncode(words));

  void _keep(List<String> words) {
    state = words;
    _write(words);
  }
}

/// The last eight searches that led somewhere, newest first.
final recentSearchesProvider = NotifierProvider<RecentSearches, List<String>>(RecentSearches.new);

/// Keeps the last [most] searches. A single letter is not kept, and the same words in capitals or
/// small letters count once.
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

/// A saved product goes on this list when it is out of stock. It leaves once the person has seen
/// that it is back, or when they do not save it any more.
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

  /// Takes a product off the list, once the person knows that it is back.
  void seen(String id) => _keep([...state.where((w) => w != id)]);
}

/// Saved products that can be bought again after they had run out.
final backInStockProvider = Provider<List<Product>>(
  (ref) => [
    for (final id in ref.watch(waitingProvider))
      if (ref.row(Col.products, id) case final p? when p.active && p.inStock) p,
  ],
);
