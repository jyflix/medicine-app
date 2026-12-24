import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';

/// Shows why a search found something: which letters matched, and where.

/// Where the words of [query] are in [text], as start and end. The start of a word counts
/// first, the way the search ranks them.
List<(int, int)> matchesIn(String text, String query) {
  final low = text.toLowerCase();
  final found = <(int, int)>[];
  for (final word in _wordsOf(query)) {
    final whole = RegExp('(?<![a-z0-9])${RegExp.escape(word)}').allMatches(low);
    final hits = whole.isEmpty && word.length > 2 ? word.allMatches(low) : whole;
    found.addAll([for (final hit in hits) (hit.start, hit.end)]);
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final (start, end) in found) {
    if (merged.isNotEmpty && start <= merged.last.$2) {
      merged.last = (merged.last.$1, math.max(merged.last.$2, end));
    } else {
      merged.add((start, end));
    }
  }
  return merged;
}

/// Whether [p] has every word of [query] as it was typed. If not, the search had to forgive a
/// slip to find it.
bool isExact(Product p, String query) =>
    p.barcode == query.trim() ||
    _wordsOf(query).every(
      (word) => [
        p.name,
        p.salt,
        p.strength,
        p.maker,
        p.form.label,
        ...p.uses,
      ].any((field) => matchesIn(field, word).isNotEmpty),
    );

Iterable<String> _wordsOf(String query) => query
    .toLowerCase()
    // "650mg" is the number and its unit, as in the search itself.
    .replaceAllMapped(RegExp(r'(\d)(mcg|mg|ml|gm|g|iu)\b'), (m) => '${m[1]} ${m[2]}')
    .split(RegExp('[^a-z0-9.%]+'))
    .where((w) => w.isNotEmpty);

/// How heavy the matching letters are.
const kLoud = FontWeight.w800;

/// [text] with the letters that match [query] in the shop's own colour.
TextSpan emphasise(BuildContext context, String text, String query) {
  final hits = matchesIn(text, query);
  if (hits.isEmpty) return TextSpan(text: text);
  final loud = TextStyle(color: context.pal.primaryText, fontWeight: kLoud);
  var at = 0;
  return TextSpan(
    children: [
      for (final (start, end) in hits) ...[
        TextSpan(text: text.substring(at, start)),
        TextSpan(text: text.substring(start, at = end), style: loud),
      ],
      TextSpan(text: text.substring(at)),
    ],
  );
}

/// Why a product turned up when its name does not say so: "For fever", "Contains
/// paracetamol" or its maker. Null when the name is reason enough.
String? whyFound(Product p, String query) {
  if (matchesIn(p.name, query).isNotEmpty) return null;
  for (final use in p.uses) {
    if (matchesIn(use, query).isNotEmpty) return 'For ${_small(use)}';
  }
  if (p.form != DosageForm.device && matchesIn(p.salt, query).isNotEmpty) {
    return 'Contains ${_small(p.salt)}';
  }
  return null;
}

/// Lower case at the start, unless the word is an abbreviation such as "ORS".
String _small(String words) => words.length > 1 && words[1] == words[1].toLowerCase()
    ? '${words[0].toLowerCase()}${words.substring(1)}'
    : words;
