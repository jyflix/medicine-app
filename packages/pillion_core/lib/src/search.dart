import 'dart:math' as math;

import 'models/catalog.dart';
import 'text.dart';

/// Products matching [query], best first.
///
/// Every word has to match something: the name, the ingredient, the strength, what the
/// medicine is for, or the maker. When nothing matches, small typing slips are forgiven,
/// so "paracetmol" still finds paracetamol.
List<Product> searchProducts(Iterable<Product> all, String query) {
  // Somebody can paste a whole page, and this runs on every key press.
  final typed = query.substring(0, math.min(query.length, 200));
  final code = tidy(typed, max: 200, code: true);
  final words = _words(typed).take(12).toList();
  if (words.isEmpty) return const [];
  for (final slips in const [false, true]) {
    final hits = <(int, Product)>[
      for (final p in all)
        if (p.barcode == code)
          (1 << 20, p)
        else if (_score(_index[p] ??= _Index(p), words, slips: slips) case final score
            when score > 0)
          (score, p),
    ];
    if (hits.isEmpty) continue;
    hits.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : b.$2.sold.compareTo(a.$2.sold));
    return [for (final hit in hits) hit.$2];
  }
  return const [];
}

/// The words of a product by how much a match on them says. Kept per product, because
/// this runs on every key press.
final class _Index {
  _Index(Product p)
    : fields = [
        (_words(p.name), 100),
        (_words(p.salt), 60),
        (_words(p.strength), 45),
        (_words(p.uses.join(' ')), 30),
        (_words(p.maker), 20),
        (_words(p.form.label), 15),
      ];

  final List<(List<String>, int)> fields;
}

final _index = Expando<_Index>();

int _score(_Index index, List<String> words, {required bool slips}) {
  var total = 0;
  for (final (i, word) in words.indexed) {
    var best = 0;
    for (final (field, weight) in index.fields) {
      for (final (at, own) in field.indexed) {
        final double match;
        if (own == word) {
          match = 1;
        } else if (own.startsWith(word)) {
          match = 0.8;
        } else if (slips && _isNear(word, own)) {
          match = 0.4;
        } else if (word.length > 2 && own.contains(word)) {
          match = 0.3;
        } else {
          continue;
        }
        // The first word of a name is usually the one people know it by.
        final first = i == 0 && at == 0 ? 1.2 : 1.0;
        best = math.max(best, (weight * match * first).round());
      }
    }
    if (best == 0) return 0;
    total += best;
  }
  return total;
}

final _unit = RegExp(r'(\d)(mcg|mg|ml|gm|g|iu)\b');
final _gap = RegExp(r'[^\p{L}\p{M}\p{N}.%]+', unicode: true);

List<String> _words(String text) {
  final spaced = comparable(text).replaceAllMapped(_unit, (m) => '${m[1]} ${m[2]}');
  return [...spaced.split(_gap).where((w) => w.isNotEmpty)];
}

/// One slip in a word of four letters or more, two in a long one. Swapped neighbours
/// count as one. Words still being typed are compared with the start of [own].
bool _isNear(String word, String own) {
  if (word.length < 4) return false;
  final allowed = word.length >= 8 ? 2 : 1;
  for (final target in {own, own.substring(0, math.min(own.length, word.length))}) {
    if ((target.length - word.length).abs() <= allowed && slips(word, target) <= allowed) {
      return true;
    }
  }
  return false;
}
