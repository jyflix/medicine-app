import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/state/reads.dart';

/// What all reviews come to. Hidden ones do not count, just as in the shop.
typedef ReviewFacts = ({
  int shown,
  int hidden,
  double average,

  /// How many reviews gave 1 star, 2 stars and so on.
  List<int> spread,
});

/// Adds up [all] reviews. The average is 0 when none of them is on show.
ReviewFacts reviewFactsOf(Iterable<Review> all) {
  final spread = List.filled(5, 0);
  var shown = 0, hidden = 0, stars = 0;
  for (final r in all) {
    if (r.hidden) {
      hidden++;
      continue;
    }
    shown++;
    stars += r.stars;
    spread[(r.stars - 1).clamp(0, 4)]++;
  }
  return (shown: shown, hidden: hidden, average: shown == 0 ? 0 : stars / shown, spread: spread);
}

/// The [ReviewFacts] of every review there is, always up to date.
final reviewFactsProvider = Provider.autoDispose<ReviewFacts>(
  (ref) => reviewFactsOf(ref.rows(Col.reviews)),
);

/// Which reviews the list shows: those with that many `stars`, or all of them, or only the
/// hidden ones.
typedef ReviewFilter = ({int? stars, bool hidden});

/// Every review, the hidden ones included.
const allReviews = (stars: null, hidden: false);

/// The reviews behind a filter, newest first. All of them includes the hidden ones, in
/// their place.
final reviewListProvider = Provider.autoDispose.family<List<Review>, ReviewFilter>((ref, filter) {
  final (:stars, :hidden) = filter;
  return [
    for (final r in ref.rows(Col.reviews))
      if ((stars == null || r.stars == stars) && (!hidden || r.hidden)) r,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
});
