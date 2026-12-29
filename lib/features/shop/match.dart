// Shows why a search found something: which letters matched, and where.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';

/// Where the words that a search for [query] looks for are in [text], as start and end. The
/// start of a word counts first, the way the search ranks them. With [inside] a longer part
/// from the middle of a word counts too, which says something in a name and nowhere else.
List<(int, int)> matchesIn(String text, String query, {bool inside = false}) =>
    _find(text, _wordsFor(query), inside: inside);

/// The last question and its answer, because every row of the results asks for the same words.
(String, List<String>)? _last;

List<String> _wordsFor(String query) {
  if (_last case (final asked, final words) when asked == query) return words;
  final words = wordsLookedFor(query);
  _last = (query, words);
  return words;
}

/// Where [words] begin in [text], as start and end. Places that touch or overlap are joined into
/// one. With [inside] a word of five letters or more may also stand in the middle of another.
List<(int, int)> _find(String text, Iterable<String> words, {bool inside = false}) {
  final low = text.toLowerCase();
  final found = <(int, int)>[];
  for (final word in words) {
    // A word starts where no letter, accent or digit stands in front of it.
    final starts = RegExp(
      '(?<![\\p{L}\\p{M}\\p{N}])${RegExp.escape(word)}',
      unicode: true,
    ).allMatches(low);
    final hits = starts.isEmpty && inside && word.length > 4 ? word.allMatches(low) : starts;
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

/// Whether [p] has what [query] asks for as it was typed, or what that stands for. If not, the
/// search had to forgive a slip to find it.
bool isExact(Product p, String query) {
  if (p.barcode == query.trim()) return true;
  final fields = [
    p.name,
    ...p.alsoKnownAs,
    p.salt,
    p.strength,
    p.maker,
    p.form.label,
    ...p.uses,
  ].join(' ');
  bool has(String word) => _find(fields, [word], inside: true).isNotEmpty;
  final words = _wordsFor(query);
  // "650mg" is the number and its unit, as in the search itself.
  final typed = {
    ...query
        .toLowerCase()
        .replaceAllMapped(RegExp(r'(\d)(mcg|mg|ml|gm|g|iu)\b'), (m) => '${m[1]} ${m[2]}')
        .split(RegExp(r'[^\p{L}\p{M}\p{N}.%]+', unicode: true)),
  };
  return words.every((word) => !typed.contains(word) || has(word)) ||
      words.any((word) => !typed.contains(word) && has(word));
}

/// How heavy the matching letters are.
const kLoud = FontWeight.w800;

/// [text] with the letters that match [query] in the shop's own colour.
TextSpan emphasise(BuildContext context, String text, String query) {
  final hits = matchesIn(text, query, inside: true);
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

/// Why a product turned up when its name does not say so: "For fever", "Contains paracetamol". Null
/// when the name is reason enough.
String? whyFound(Product p, String query) {
  if (matchesIn(p.name, query, inside: true).isNotEmpty) return null;
  for (final name in p.alsoKnownAs) {
    if (matchesIn(name, query, inside: true).isNotEmpty) return 'Also called $name';
  }
  if (_useFor(p, query) case final use?) return 'For ${_small(use)}';
  if (p.form != DosageForm.device && matchesIn(p.salt, query, inside: true).isNotEmpty) {
    return 'Contains ${_small(_askedIn(p.salt, query))}';
  }
  return null;
}

/// The ingredients of [salt] that [query] asks for, by the name it uses: "vitamin D3", and not
/// "calcium carbonate and cholecalciferol (vitamin D3)".
String _askedIn(String salt, String query) => [
  for (final name in salt.split(RegExp(r', | and | \(|\)')))
    if (matchesIn(name, query, inside: true).isNotEmpty) name,
].join(' and ');

/// Whether it is only here for what it helps with, and not because somebody asked for it.
bool isForUse(Product p, String query) => whyFound(p, query) != null && _useFor(p, query) != null;

/// Whether [query] itself says what [p] is for. "Fever" does, while "bukhar" only stands for it.
bool saysUse(Product p, String query) {
  final use = _useFor(p, query), typed = query.toLowerCase();
  return use != null && _find(use, _wordsFor(query).where(typed.contains)).isNotEmpty;
}

/// What it is for that fits [query] best: "cough child" is the cough of children and not
/// their fever.
String? _useFor(Product p, String query) {
  String? best;
  var most = 0;
  for (final use in p.uses) {
    final fits = matchesIn(use, query).length;
    if (fits > most) (best, most) = (use, fits);
  }
  return best;
}

/// Lower case at the start, unless the word is an abbreviation such as "ORS".
String _small(String words) => words.length > 1 && words[1] == words[1].toLowerCase()
    ? '${words[0].toLowerCase()}${words.substring(1)}'
    : words;
