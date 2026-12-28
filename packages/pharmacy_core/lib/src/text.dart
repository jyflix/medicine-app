// Text that people type or paste: how it is kept, and how two pieces of it are compared.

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

/// The address of a web page the way it is kept, or null when [typed] is none. People leave out
/// the beginning, which their browser does not show.
String? webAddress(String typed) {
  final text = typed.trim();
  final page = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  final isPage =
      page != null &&
      page.isScheme('https') &&
      page.userInfo.isEmpty &&
      RegExp(r'^([a-z0-9-]+\.)+[a-z][a-z0-9-]+$').hasMatch(page.host);
  return isPage ? '$page' : null;
}

/// For comparing: small letters, each written in one way, and no marks that some have in a word
/// and others do not.
String comparable(String text) {
  final small = text.toLowerCase();
  // Most text has none, and seeing that is quicker than looking for them.
  if (_latin.hasMatch(small)) return small;
  return small.replaceAllMapped(_twoWays, (m) => _oneWay[m[0]]!).replaceAll(_unseen, '');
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

/// Letters that keyboards write in two ways. They look the same, and people see no difference.
const _oneWay = {
  // Hindi and Marathi: "ज़" is one character or two, and many leave the dot out. "साँप" is
  // written "सांप" as well.
  '\u0958': '\u0915', '\u0959': '\u0916', '\u095a': '\u0917', '\u095b': '\u091c', //
  '\u095c': '\u0921', '\u095d': '\u0922', '\u095e': '\u092b', '\u095f': '\u092f',
  '\u093c': '', '\u0901': '\u0902', '\u0972': '\u0905\u0945',
  // Bengali: "ড়", "ঢ়" and "য়". Without the dot these are other letters, so it stays.
  '\u09dc': '\u09a1\u09bc', '\u09dd': '\u09a2\u09bc', '\u09df': '\u09af\u09bc',
  // Malayalam: letters without a vowel at the end of a word, which many write with a joiner.
  '\u0d23\u0d4d\u200d': '\u0d7a', '\u0d28\u0d4d\u200d': '\u0d7b', '\u0d30\u0d4d\u200d': '\u0d7c',
  '\u0d32\u0d4d\u200d': '\u0d7d', '\u0d33\u0d4d\u200d': '\u0d7e',
};
final _twoWays = RegExp(_oneWay.keys.join('|'));
final _breaks = RegExp(r'\r\n?|[\v\f\x85\u2028\u2029]');
final _emptyLines = RegExp(r'\n(?:[^\S\n]*\n){2,}');
final _space = RegExp(r'\s+');

/// Control characters, and marks that only turn, join or part what is around them.
final _unseen = RegExp(r'(?![\t\n])[\p{Cc}\p{DI}]', unicode: true);

/// The same, except for those that letters in some scripts and emoji are put together with.
final _stray = RegExp(r'(?![\t\n\u200C\u200D\uFE00-\uFE0F])[\p{Cc}\p{DI}]', unicode: true);

/// A blank in Braille is a letter to a computer, and nothing to everybody else.
final _visible = RegExp(r'[^\s\p{DI}\u2800]', unicode: true);
