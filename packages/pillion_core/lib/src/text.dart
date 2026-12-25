import 'dart:math';

import 'package:characters/characters.dart';

/// What somebody typed or pasted, the way it is kept: without marks that nobody can see, and
/// without more space than it needs. Empty when there is nothing to see in it. Null when it is
/// longer than [max] characters, which are counted the way people and forms do it.
///
/// It stays on one line unless it may have [lines]. A [code] is there to be compared, such as an
/// email address, so it does without the marks that shape letters and emoji too.
String? tidy(String typed, {required int max, bool lines = false, bool code = false}) {
  // Counting takes a while, and nobody needs ten units for each character.
  if (typed.length > max * 10) return null;
  final seen = typed.replaceAll(_breaks, '\n').replaceAll(code ? _unseen : _stray, '');
  final text = lines
      ? seen.replaceAll('\t', ' ').replaceAll(_emptyLines, '\n\n').trim()
      : seen.replaceAll(_space, ' ').trim();
  if (!_visible.hasMatch(text)) return '';
  return text.length > max && text.characters.length > max ? null : text;
}

/// For comparing: small letters, and no marks that some have in a word and others do not.
String comparable(String text) {
  final small = text.toLowerCase();
  // Most text has none, and seeing that is quicker than looking for them.
  return _latin.hasMatch(small) ? small : small.replaceAll(_unseen, '');
}

/// How many letters are wrong, missing or too many between [a] and [b]. Two neighbours that
/// changed places count once.
int slips(String a, String b) {
  var before = List.filled(b.length + 1, 0);
  var last = List.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final row = List.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final same = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1);
      row[j] = min(min(row[j - 1], last[j]) + 1, last[j - 1] + (same ? 0 : 1));
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
        row[j] = min(row[j], before[j - 2] + 1);
      }
    }
    before = last;
    last = row;
  }
  return last[b.length];
}

final _latin = RegExp(r'^[ -~]*$');
final _breaks = RegExp(r'\r\n?|[\v\f\x85\u2028\u2029]');
final _emptyLines = RegExp(r'\n(?:[^\S\n]*\n){2,}');
final _space = RegExp(r'\s+');

/// Control characters, and marks that only turn, join or part what is around them.
final _unseen = RegExp(r'(?![\t\n])[\p{Cc}\p{DI}]', unicode: true);

/// The same, except for those that letters in some scripts and emoji are put together with.
final _stray = RegExp(r'(?![\t\n\u200C\u200D\uFE00-\uFE0F])[\p{Cc}\p{DI}]', unicode: true);

/// A blank in Braille is a letter to a computer, and nothing to everybody else.
final _visible = RegExp(r'[^\s\p{DI}\u2800]', unicode: true);
