import 'dart:math' as math;

import 'models/catalog.dart';
import 'names.dart';
import 'rules.dart';
import 'safety.dart';
import 'text.dart';

/// Products matching [query], best first.
///
/// Everything that was typed has to match something: the name, the ingredient, the strength, what
/// the medicine is for, the maker or the form. It is read the way people mean it. "Crocin" also
/// finds other paracetamol, "bukhar" what is for a fever, and "medicine for" says nothing. When
/// nothing matches, names that are still being typed count, and then small slips are forgiven, so
/// "paracetmol" finds paracetamol too.
List<Product> searchProducts(Iterable<Product> all, String query) {
  final code = tidy(_short(query), max: 200, code: true);
  final asked = _Asked(query);
  if (asked.saysNothing || helpFor(query) != null) return const [];
  for (final care in _Care.values) {
    final hits = <(int, Product)>[
      for (final p in all)
        if (p.barcode == code)
          (1 << 20, p)
        else if (_score(_Index.of(p), asked, care) case final score when score > 0)
          (score, p),
    ];
    if (hits.isEmpty) continue;
    hits.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : b.$2.sold.compareTo(a.$2.sold));
    return [for (final hit in hits) hit.$2];
  }
  return const [];
}

/// Why a search for [query] [found] these, when nobody could tell from their names: they have in
/// them what the brand has that somebody typed. Null when there is nothing to explain.
String? whyThese(String query, List<Product> found) {
  if (found.isEmpty) return null;
  final asked = _Asked(query);
  for (final care in _Care.values) {
    for (final want in asked.wants) {
      // The shop has it under the name that was typed, or under one much like it.
      if (found.any((p) => want.typedIn(_Index.of(p).names, care) > 0)) continue;
      for (final brand in want.brands(care)) {
        if (!found.every((p) => _isLike(brand, p))) continue;
        if (brand.has.isEmpty) return 'This is what we have in place of ${brand.name}.';
        final these = found.length == 1 ? 'does this one' : 'do these ${found.length}';
        final check = found.every((p) => p.needsRx)
            ? 'The pharmacist compares it with your prescription first.'
            : 'Compare the strength.';
        return '${brand.name} has ${_listed(brand.has)} in it. So $these. $check';
      }
    }
  }
  return null;
}

/// Every word a search for [query] looks for: as it was typed, and what it stands for. Good for
/// showing in the results why they are there. Empty when it says nothing yet, like "medicine for".
List<String> wordsLookedFor(String query) {
  final asked = _Asked(query);
  return {
    for (final want in asked.wants) ...[
      ...want.words,
      ...want.others(_Care.none).expand((words) => words),
      for (final brand in want.brands(_Care.none)) ...[...brand.like, ..._words(brand.has)],
    ],
    if (asked.years != null) ...['children', 'babies'],
  }.toList();
}

/// How much is made of what was typed. Each step is only taken when the one before found nothing.
enum _Care {
  none,

  /// Names that are not typed to the end.
  unfinished,

  /// For one of two complaints: "cough and cold".
  either,

  /// Words with a letter wrong, missing or too many.
  slips,
}

/// What somebody typed, read one thing after the other.
final class _Asked {
  _Asked(String typed) {
    final words = _words(_short(typed).replaceAllMapped(_whoFor, _somebody)).take(12).toList();
    var afterBrand = false;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final n = _nameAt(words, i);
      if (n == 0) {
        if (youngAt[word] case final age?) {
          years ??= age;
        } else if (softWords.contains(word)) {
          soft.add(word.replaceFirst(RegExp(r's$'), ''));
        } else if (word == 'low' && words.length > 1) {
          // It says something about its neighbour, on whichever side that is.
          final last = i == words.length - 1 && wants.isNotEmpty;
          final other = last ? wants.removeLast().words : [words[math.min(++i, words.length - 1)]];
          wants.add(_Want([word, ...other], together: true));
        } else if (!_isFiller(words, i)) {
          // "Telma H" is not telmisartan alone, and "Telma 40" not another strength.
          wants.add(_Want([word], exact: afterBrand && _ending.hasMatch(word)));
        }
        afterBrand = false;
        continue;
      }
      final some = words.sublist(i, i + n), brand = knownBrands[some.join()];
      wants.add(_Want(some, brand: brand, meant: sayings[some.join(' ')] ?? const []));
      afterBrand = brand != null;
      i += n - 1;
    }
    // "Tablets" and nothing else means all of them.
    if (saysNothing) {
      wants.addAll([
        for (final word in soft) _Want([word]),
      ]);
    }
  }

  final wants = <_Want>[];

  /// Words that only move what has them up.
  final soft = <String>[];

  /// The oldest somebody young can be that this is for. Null when it is for anybody.
  int? years;

  bool get saysNothing => wants.isEmpty && years == null;

  late final _allComplaints = wants.length > 1 && wants.every((want) => want.isComplaint);

  /// How many words from [i] on are one name. The longest counts: "montair lc" is not montair
  /// with something else. Zero when there is none.
  static int _nameAt(List<String> words, int i) {
    for (var n = math.min(longestName, words.length - i); n > 0; n--) {
      final some = words.sublist(i, i + n);
      if (sayings.containsKey(some.join(' ')) || knownBrands.containsKey(some.join())) return n;
    }
    return 0;
  }

  static final _ending = RegExp(r'^(?:\d.*|\p{L}{1,3})$', unicode: true);

  /// "4 years old", "15 kg", "for 3 days".
  static final _whoFor = RegExp(
    r'(?<![\p{L}\p{N}.])(?:aged? *(\d+)|(\d+)(?:[.,]\d+)?[ -]*'
    r'(years?|yrs?|months?|mths?|weeks?|days?|kgs?|kilos?)([ -]*old)?)(?![\p{L}\p{N}])',
    caseSensitive: false,
    unicode: true,
  );

  /// Whoever is four years old is a child. A number is only an age with "age", "aged" or "old"
  /// beside it. Weights say nothing: a diaper goes by the kilo as well, and is found without.
  String _somebody(Match m) {
    if (m[1] == null && m[4] == null) return ' ';
    final count = int.tryParse(m[1] ?? m[2]!) ?? 99;
    final age = m[1] != null || m[3]!.toLowerCase().startsWith('y') ? count : 0;
    if (age < 12) years = age;
    return ' ';
  }

  static bool _isFiller(List<String> words, int i) =>
      fillers.contains(words[i]) ||
      // "Vitamin A" is one of a kind, "a cream" is any.
      words[i] == 'a' && (i == 0 || !words[i - 1].startsWith('vit'));
}

/// One thing that was typed, and what else it may be.
final class _Want {
  _Want(this.words, {this.brand, this.meant = const [], this.together = false, this.exact = false});

  /// As it was typed. A name can have several words.
  final List<String> words;
  final Brand? brand;

  /// What the shelves call it, the closest first.
  final List<List<String>> meant;

  /// Whether the words only count next to each other. "Low sugar" is the opposite of what "High
  /// blood sugar" and "Low vitamin D" are about.
  final bool together;

  /// Whether nothing but these very words in the name or the strength will do.
  final bool exact;

  late final _joined = words.join();

  late final isComplaint =
      complaints.contains(words.join(' ')) || meant.any((w) => complaints.contains(w.join(' ')));

  /// Nobody with a cough made a slip in "rough".
  _Care _careFor(_Care care) => care == _Care.slips && isComplaint ? _Care.none : care;

  /// The brands it may stand for: itself, one that begins like this, or one with a slip in it.
  List<Brand> brands(_Care care) => switch (_careFor(care)) {
    _ when brand != null => [brand!],
    _Care.unfinished => _begun,
    _Care.slips => _slipped,
    _ => const [],
  };
  late final _begun = _brandsWhere(3, (name) => name.startsWith(_joined));

  // Among short names, one letter is the difference between two medicines.
  late final _slipped = _brandsWhere(6, (name) => _isNear(_joined, name, most: 1));

  List<Brand> _brandsWhere(int least, bool Function(String name) test) => [
    if (_mayBeAnother(least))
      for (final MapEntry(key: name, value: brand) in knownBrands.entries)
        if (test(name)) brand,
  ];

  /// What the shelves call it when it is a word that people use at home: "fever" for "bukhar". As
  /// in [brands], one that begins like this counts too, and so does one with a slip in it.
  List<List<String>> others(_Care care) => switch (_careFor(care)) {
    _ when meant.isNotEmpty => meant,
    _Care.unfinished => _begunSaying,
    _Care.slips => _slippedSaying,
    _ => const [],
  };
  late final _begunSaying = _sayingsWhere(4, (said) => said.startsWith(_joined));
  late final _slippedSaying = _sayingsWhere(5, (said) => _isNear(_joined, said, most: 1));

  List<List<String>> _sayingsWhere(int least, bool Function(String said) test) => [
    if (_mayBeAnother(least))
      for (final MapEntry(key: said, value: meant) in sayings.entries)
        if (test(said)) meant.first,
  ];

  bool _mayBeAnother(int least) => _joined.length >= least && !exact && !asTyped.contains(_joined);

  /// How well it fits to what is [there] as it was typed.
  int typedIn(List<_Own> there, _Care care, {bool first = false}) =>
      _literal(there, words, _careFor(care), first: first);
}

/// The words of a product by how much a match on them says. Kept per product, because
/// this runs on every key press.
final class _Index {
  _Index(this.product);

  factory _Index.of(Product p) => _kept[p] ??= _Index(p);

  static final _kept = Expando<_Index>();

  final Product product;

  /// What it is called and what is in it.
  late final names = [
    ..._line(product.name, 100, 0),
    for (final (i, name) in product.alsoKnownAs.indexed) ..._line(name, 90, i + 2),
    ..._line(product.salt, 60, 1),
  ];

  /// And everything else that is written on it.
  late final all = [
    ...names,
    for (final word in amount) _Own(word, 45),
    for (final word in _words(product.uses.join(' '))) _Own(word, 30),
    for (final word in _words(product.maker)) _Own(word, 20),
    _Own(form, 15),
    // "75 mg, gastro-resistant" is an amount and a remark. Nobody means the remark with "gas".
    for (final word in _strength)
      if (!_isAmount.hasMatch(word)) _Own(word, 45, whole: true),
  ];

  late final _strength = _words(product.strength);
  late final amount = {..._strength.where(_isAmount.hasMatch)};
  late final form = product.form.label.toLowerCase();

  /// The label and every single use, for words that belong together.
  late final lines = [_words(product.name), for (final use in product.uses) _words(use)];

  late final kind = kindOf(product.salt);

  static Iterable<_Own> _line(String text, int weight, int line) =>
      _words(text).indexed.map((word) => _Own(word.$2, weight, line: line, leads: word.$1 == 0));

  static final _isAmount = RegExp(r'^\d|^(?:mcg|mg|ml|gm|g|iu|%)$');
}

/// A word on a product, and how much it says about it to have it there.
final class _Own {
  const _Own(this.text, this.weight, {this.line = -1, this.leads = false, this.whole = false});

  final String text;
  final int weight;

  /// Which of the names it is from. Below zero when it is from none of them.
  final int line;

  /// The first word of a name is usually the one people know it by.
  final bool leads;

  /// Whether half of it does not count.
  final bool whole;

  /// Whether it is what the product is called, and not what is in it.
  bool get isCalled => leads && line != 1;
}

/// How well a product fits what was asked for. Zero when it is no result.
///
/// Each want adds the weight of its best match: the word itself, a brand that it stands for, or
/// what the shelves call it. A want that matches nothing rules the product out, unless one of two
/// complaints is enough. So what has the name comes first, then what has the same in it, and then
/// what is for the same complaint.
int _score(_Index index, _Asked asked, _Care care) {
  if (care == _Care.either && !asked._allComplaints) return 0;
  var total = 0;
  // Asked for by its name, and not only as something for a complaint.
  var named = false;
  for (final (i, want) in asked.wants.indexed) {
    final name = want.typedIn(index.names, care, first: i == 0);
    final like = want.brands(care).any((brand) => _isLike(brand, index.product)) ? 70 : 0;
    var best = math.max(name, like);
    if (want.together) {
      final near = index.lines.any((line) => want.words.every((w) => line.any((o) => o == w)));
      best = near ? 100 : 0;
    } else if (want.exact) {
      final word = want.words.single;
      bool fits(String own) => own == word || care == _Care.unfinished && own.startsWith(word);
      best = index.amount.any(fits) || index.names.any((own) => fits(own.text)) ? 50 : 0;
    } else {
      best = math.max(best, want.typedIn(index.all, care));
      for (final (rank, words) in want.others(care).indexed) {
        final here = _literal(index.all, words, _Care.none);
        // Three words that stand for one are worth as much as the three.
        final worth = here * want.words.length * math.max(9 - 3 * rank, 3);
        best = math.max(best, worth ~/ (10 * words.length));
      }
    }
    if (best == 0 && care != _Care.either) return 0;
    total += best;
    named |= like > 0 || name > 0 && !want.words.contains(index.form);
  }
  final forYoung = _forYoung(index.product, asked.years, named: named);
  if (forYoung == null || total + forYoung == 0) return 0;
  for (final word in asked.soft) {
    if ([index.form, ...index.lines.first].any((own) => own.startsWith(word))) total += 15;
  }
  return total + forYoung;
}

/// What it adds to a product that it is asked for somebody of [years]. Null when it is not for
/// them, going by what is written on it.
int? _forYoung(Product p, int? years, {required bool named}) {
  if (years == null) return 0;
  if (p.forChildren) {
    final baby = p.uses.any((use) => use.contains('bab') || use.contains('infant'));
    return baby == years < 2 ? 30 : 15;
  }
  // A doctor may have prescribed it, but nobody should find it by a complaint.
  if (p.needsRx) return named ? 0 : null;
  return (p.fromYears ?? 0) > years ? null : 0;
}

/// How well [words] fit to what is [there]. Zero when one of them does not fit anywhere.
int _literal(List<_Own> there, List<String> words, _Care care, {bool first = false}) {
  var total = 0;
  for (final word in words) {
    final long = word.length > 4, itself = asTyped.contains(word);
    var best = 0, line = -1, twice = false;
    for (final own in there) {
      final int percent;
      if (own.text == word) {
        percent = 100;
      } else if (own.whole || itself && !(own.isCalled && own.text.startsWith(word))) {
        // "Sweet" may become "Sweetener", which everybody sees. Nothing else is made of it.
        continue;
      } else if (own.text.startsWith(word) || long && word == '${own.text}s') {
        percent = 80;
      } else if (care == _Care.slips && _isAlike(word, own.text)) {
        percent = 40;
      } else if (own.line >= 0 && long && own.text.contains(word)) {
        // A part from the middle of a name says something too.
        percent = 30;
      } else {
        continue;
      }
      best = math.max(best, own.weight * percent * (first && own.leads ? 12 : 10) ~/ 1000);
      if (own.line >= 0) {
        twice |= line >= 0 && line != own.line;
        line = own.line;
      }
    }
    if (best == 0) return 0;
    // Diaper pants are more of a diaper than a cream for diaper rash: they also have it in them.
    total += best + (twice ? 25 : 0);
  }
  return total;
}

/// Whether [p] is the same thing as [brand] under another name: with all of what is in it and
/// nothing else, or with its words on the label.
bool _isLike(Brand brand, Product p) {
  final index = _Index.of(p);
  if (brand.like.isNotEmpty) return _literal(index.names, brand.like, _Care.none) > 0;
  if (brand.forms.isNotEmpty && !brand.forms.contains(p.form)) return false;
  final has = _kinds[brand] ??= kindOf(brand.has);
  return has.length == index.kind.length &&
      has.containsAll(index.kind) &&
      (_boundTo[brand] ??= _saltIn(brand.has)).every(_words(p.salt).contains);
}

/// The salt that a brand is told apart by. Metoprolol tartrate works for hours and the succinate
/// for a day.
Set<String> _saltIn(String has) => {
  for (final word in _words(has))
    if (word == 'tartrate' || word == 'succinate') word,
};
final _boundTo = Expando<Set<String>>();

final _kinds = Expando<Set<String>>();

/// Somebody can paste a whole page, and this runs on every key press.
String _short(String query) => query.length > 200 ? query.substring(0, 200) : query;

final _digit = RegExp(r'\d');
final _unit = RegExp(r'(\d)(mcg|mg|ml|gm|g|iu)\b');

/// "Dolo650" is typed at least as often as "Dolo 650". "D3" and "60K" are names.
final _glued = RegExp(r'(\p{L}{3,})(\d{2,})', unicode: true);
final _gap = RegExp(r'[^\p{L}\p{M}\p{N}.%]+', unicode: true);

/// "B.P." is a word of two letters, "0.5" a number, and any other dot the end of something.
final _dotted = RegExp(r'(?<![\p{L}\p{N}])(\p{L})\.(?=\p{L}(?!\p{L}))', unicode: true);
final _dot = RegExp(r'(?<!\d)\.|\.(?!\d)');

List<String> _words(String text) {
  var spaced = comparable(text);
  if (spaced.contains(_digit)) {
    spaced = spaced
        .replaceAllMapped(_unit, (m) => '${m[1]} ${m[2]}')
        .replaceAllMapped(_glued, (m) => '${m[1]} ${m[2]}');
  }
  if (spaced.contains('.')) {
    spaced = spaced.replaceAllMapped(_dotted, (m) => m[1]!).replaceAll(_dot, ' ');
  }
  return [
    // Hay fever has nothing to do with a fever, and chest pain nothing with a painkiller.
    for (final word
        in spaced
            .replaceAll('hay fever', 'hayfever')
            .replaceAll('chest pain', 'chestpain')
            .split(_gap))
      if (word.isNotEmpty) word,
  ];
}

/// "paracetamol, phenylephrine and chlorpheniramine".
String _listed(String has) {
  final names = has.split(' + ');
  return names.length == 1
      ? has
      : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// What [_isNear] said about the words that were typed last. The same words stand on many
/// products.
final _alike = <String, Map<String, bool>>{};

bool _isAlike(String word, String own) {
  if (_alike.length > 20) _alike.clear();
  return (_alike[word] ??= {})[own] ??= _isNear(word, own);
}

/// One slip in a word of four letters or more, two in a long one if [most] allows it. Swapped
/// neighbours count as one. Words still being typed are compared with the start of [own]. A
/// number is what it is: 0.25 is not nearly 0.5.
bool _isNear(String word, String own, {int most = 2}) {
  if (word.length < 4 || word.contains(_digit)) return false;
  final allowed = word.length >= 10 ? most : 1;
  for (final target in {own, own.substring(0, math.min(own.length, word.length))}) {
    if ((target.length - word.length).abs() > allowed || slips(word, target) > allowed) continue;
    // Another letter in a word of four is another word: "acne" has nothing to do with "ache".
    if (word.length == 4 && target.length == 4 && !_sameLetters(word, target)) continue;
    return true;
  }
  return false;
}

bool _sameLetters(String a, String b) {
  String sorted(String s) => (s.split('')..sort()).join();
  return sorted(a) == sorted(b);
}
