import 'dart:math';

import 'enums.dart';
import 'models/catalog.dart';
import 'models/people.dart';
import 'text.dart';

/// What a [SafetyNote] is about: one medicine twice, or one that somebody is allergic to.
enum SafetyKind { sameIngredient, allergy }

/// Something a pharmacist would point out about a basket. It never blocks an order: it
/// suggests a question worth asking.
final class SafetyNote {
  const SafetyNote({
    required this.kind,
    required this.title,
    required this.text,
    required this.productIds,
  });

  final SafetyKind kind;

  /// A few words, such as "Paracetamol twice".
  final String title;

  /// The whole of it in a sentence or two, written for the customer.
  final String text;

  /// The items of the basket that it is about.
  final List<String> productIds;
}

/// Checks [items] against each other and against the allergies recorded for [patients].
///
/// Deliberately narrow. It only says what is certain from the ingredient names: the same
/// ingredient twice, or an ingredient from a family someone is allergic to.
///
/// Many people know their medicine by its brand. The [catalogue] says what is in it, also when
/// it is not one of the [items].
List<SafetyNote> safetyNotes(
  Iterable<Product> items, {
  Iterable<Patient> patients = const [],
  Iterable<Product> catalogue = const [],
}) {
  final basket = items.toList();
  String named(List<Product> some) => _join([for (final p in some) nameAmong(basket, p)]);
  final notes = <SafetyNote>[];

  final byIngredient = <String, List<(Product, String)>>{};
  for (final p in basket.where(_isSwallowed)) {
    for (final name in ingredientsOf(p)) {
      final key = _spelled(name);
      (byIngredient[_halfOf[key] ?? key] ??= []).add((p, name));
    }
  }
  // Two products that share several ingredients get one note, not several.
  final shared = <String, (List<Product>, Map<String, String>)>{};
  for (final uses in byIngredient.values) {
    final products = {for (final (p, _) in uses) p}.toList();
    if (products.length < 2) continue;
    final (_, names) = shared[products.map((p) => p.id).join('|')] ??= (products, {});
    for (final (_, name) in uses) {
      names.putIfAbsent(_spelled(name), () => name);
    }
  }
  for (final (products, names) in shared.values) {
    final what = _join([...names.values]);
    final alike = names.keys.any((n) => names.containsKey(_halfOf[n]));
    final contain = alike
        ? 'contain $what, which work in the same way'
        : '${products.length == 2 ? 'both' : 'all'} contain $what';
    notes.add(
      SafetyNote(
        kind: SafetyKind.sameIngredient,
        title: alike ? 'Nearly the same medicine' : '${_capital(what)} twice',
        text: '${named(products)} $contain. Ask the pharmacist before taking them together.',
        productIds: [for (final p in products) p.id],
      ),
    );
  }

  for (final patient in patients) {
    for (final allergy in patient.allergies) {
      final hits = _concerning(allergy, basket, catalogue);
      if (hits.isEmpty) continue;
      notes.add(
        SafetyNote(
          kind: SafetyKind.allergy,
          title: '${allergy.trim()} allergy',
          text:
              '${patient.name} is allergic to ${allergy.trim().toLowerCase()}. '
              'Check ${named(hits)} with the pharmacist first.',
          productIds: [for (final p in hits) p.id],
        ),
      );
    }
  }
  return notes;
}

/// What to call [p] beside the others in [basket]. Its name is enough, unless another one has the
/// same: then the maker tells them apart, or the pack when they share that too.
String nameAmong(Iterable<Product> basket, Product p) {
  bool same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();
  final twins = basket.where((o) => o.id != p.id && same(o.name, p.name)).toList();
  final maker = p.maker.isNotEmpty && twins.any((o) => !same(o.maker, p.maker));
  final pack = twins.any((o) => same(o.maker, p.maker));
  return '${p.name}${maker ? ' by ${p.maker}' : ''}${pack ? ' (${_small(p.pack)})' : ''}';
}

/// What is in a product, without strengths and salts. Empty for devices.
List<String> ingredientsOf(Product p) =>
    p.form == DosageForm.device ? const [] : _labelOf(p).ingredients;

/// What [list] names, in one spelling for all, so that two lists can be compared.
Set<String> kindOf(String list) => {for (final name in _names(list)) _spelled(name)};

/// What the pack of a product says. Kept per product, because a basket is checked again with
/// every change, and read only when somebody asks, because a catalogue is long.
final class _Label {
  _Label(this._product);

  final Product _product;
  late final ingredients = List<String>.unmodifiable(_names(_product.salt));

  /// The ingredients once more, in the spelling for comparing and with what is in brackets.
  late final names = [for (final name in _names(_product.salt, inBrackets: true)) _spelled(name)];
  late final title = _spelled(_product.name);
}

final _labels = Expando<_Label>();
_Label _labelOf(Product p) => _labels[p] ??= _Label(p);

/// Forms that end up in the bloodstream, where a double dose matters. Drops are here for
/// the ones babies swallow.
const _swallowed = {
  DosageForm.tablet,
  DosageForm.capsule,
  DosageForm.syrup,
  DosageForm.drops,
  DosageForm.sachet,
  DosageForm.injection,
};

bool _isSwallowed(Product p) =>
    _swallowed.contains(p.form) &&
    (p.form != DosageForm.drops || !_forOutside.hasMatch('${p.name} ${p.salt}'));

final _forOutside = RegExp(r'\b(?:eye|ear|nasal|nose|ophthalmic|otic)\b', caseSensitive: false);

/// The [items] to ask about for somebody who wrote down [allergy], in their own words.
List<Product> _concerning(String allergy, List<Product> items, Iterable<Product> catalogue) {
  final said = {for (final name in _names(allergy, inBrackets: true)) _spelled(name)}..remove('');
  // What it may stand for: a well-known name with a letter wrong, or what is in a brand.
  final meant = {
    for (final name in _wellKnown)
      if (said.any((words) => words.split(' ').any((word) => _isNear(word, name)))) name,
  };
  for (final word in said) {
    final kinds = [
      for (final p in items.followedBy(catalogue))
        if (_labelOf(p) case final label when _isBrand(word, label.title)) label.names.toSet(),
    ];
    // "Calcium + D3" is no brand but says what is in it, and D3 is not what they mean.
    if (kinds.isEmpty || kinds.any((names) => names.any((n) => _isSame(word, n)))) continue;
    // One kind may have caffeine in it, but what makes the brand is in all of them.
    meant.addAll(kinds.reduce((a, b) => a.intersection(b)));
  }
  final words = {...said, ...meant};
  final relatives = [
    for (final MapEntry(key: family, value: members) in _families.entries)
      if (words.any((w) => family.hasMatch(w) || members.hasMatch(w))) members,
    if (words.any((w) => w.contains('antibiotic'))) _loneAntibiotics,
  ];
  bool concerns(Product p) {
    final _Label(:names, :title) = _labelOf(p);
    return said.any((word) => _isBrand(word, title)) ||
        names.any((name) => meant.contains(name) || said.any((word) => _isSame(word, name))) ||
        relatives.any((r) => r.hasMatch(title) || names.any(r.hasMatch));
  }

  return items.where(concerns).toList();
}

/// Whether people call the product with this [title] what they [said]. A short word has to be all
/// of it but the strength, or "cold" would be the brand of "Cold relief".
bool _isBrand(String said, String title) =>
    title.startsWith(said) &&
    title.startsWith(said.length > 4 ? _wordEnd : _onlyStrength, said.length);

final _wordEnd = RegExp(r'(?![a-z])');
final _onlyStrength = RegExp(r'[^a-z]*(?:m[gl])?$');

/// Whether two names mean the same. A long one can be part of another, as cetirizine is of
/// levocetirizine, and can have a letter wrong. A short one has to stand alone, or iron would
/// be in spironolactone.
bool _isSame(String a, String b) =>
    ' $a '.contains(' $b ') ||
    ' $b '.contains(' $a ') ||
    min(a.length, b.length) > 6 && (a.contains(b) || b.contains(a)) ||
    a.split(' ').any((one) => b.split(' ').any((two) => _isNear(one, two)));

/// Whether two long words are one slip apart. Two short ones like that are different medicines.
bool _isNear(String a, String b) =>
    min(a.length, b.length) > 7 && (a.length - b.length).abs() < 2 && slips(a, b) < 2;

/// The names in a list of ingredients, each the one most people know. Brackets hold a remark or
/// another name, which count only for what somebody is allergic to.
Set<String> _names(String list, {bool inBrackets = false}) {
  var text = comparable(list);
  text = inBrackets
      ? text.replaceAll(RegExp('[()]'), ' + ')
      : text.replaceAll(RegExp(r'\([^()]*\)'), ' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(_otherNames, _knownName);
  return {
    for (final part in text.split(_separator))
      if (part.replaceAll(_around, ' ').trim().replaceFirst(_salts, '') case final name
          when name.length > 2)
        name,
  };
}

final _separator = RegExp(r'\s*(?:[+,;/&]|\band\b|\bwith\b|\bor\b)\s*');

/// The strength, and what a label says around a name.
final _around = RegExp(
  r'(?<![a-zA-Z\d]|omega[ -])\d+(?:\.\d+)?\s*(?:mg|mcg|ml|g|iu|%(?: ?[wv]\b)?)?(?![a-z\d])|'
  r'^.*\bcontains\b:?|\b(?:ip|bp|usp)\b|\b(?:eq|equivalent)\b.*$',
);

/// What an ingredient is bound to. It does not change what the medicine is, unless a mineral is
/// all there is to it, as in potassium citrate.
final _salts = RegExp(
  '(?<!^(?:sodium|potassium|calcium|magnesium|aluminium|ammonium))'
  r'(?:\s+(?:(?:di|mono)?hydrochloride|hcl|hydrobromide|hbr|bromide|chloride|\w*sul(?:ph|f)ate|'
  r'\w*phosphate|nitrate|hydrogen|(?:di)?sodium|potassium|calcium|magnesium|\w*hydrate|anhydrous|'
  r'\w*tartrate|\w*fumarate|\w*succinate|\w*maleate|\w*propionate|\w*glycinate|acetate|ascorbate|'
  r'citrate|furoate|gluconate|oxalate|valerate|bes[yi]late|mes[yi]late|tos[yi]late|arginine|'
  r'benzathine|diethylamine|erbumine|hyclate|trometamol|tromethamine|axetil|proxetil|pivoxil|'
  r'medoxomil|cilexetil|etexilate))+$',
);

/// The names most people know, and what else says the same: an older name, one from another
/// country, a short one, or a slip that is as common as the word itself. What is in a brand is up
/// to its maker, so only the catalogue knows that.
const _knownAs = {
  'paracetamol': 'acetaminophen|pcm',
  'aspirin': 'acetyl ?salicylic acid|asprin',
  'ibuprofen': 'ibuprofin',
  'diclofenac': 'diclo',
  'metamizole': 'analgin|dipyrone',
  'cetirizine': 'cetrizine',
  'chlorpheniramine': 'chlorphenamine',
  'salbutamol': 'albuterol',
  'levosalbutamol': 'levalbuterol',
  'levothyroxine': '(?:l[ -])?thyroxine',
  'adrenaline': 'epinephrine',
  'noradrenaline': 'norepinephrine',
  'lidocaine': 'lignocaine',
  'furosemide': 'frusemide',
  'torsemide': 'torasemide',
  'glibenclamide': 'glyburide',
  'dicyclomine': 'dicycloverine',
  'rifampicin': 'rifampin',
  'phenobarbital': 'phenobarbitone',
  'mesalazine': 'mesalamine',
  'ciclosporin': 'cyclosporine',
  'methylcobalamin': 'mecobalamin',
  'nicotinamide': 'niacinamide',
  'glyceryl trinitrate': 'nitroglycerine?',
  'magnesium hydroxide': 'milk of magnesia',
  'cotton': 'cotton wool',
  'penicillin': 'pcn',
  'amoxicillin': 'amox[iy]?',
  'azithromycin': 'azithro',
  'erythromycin': 'erythro',
  'ciprofloxacin': 'cipro',
  'doxycycline': 'doxy',
  'clindamycin': 'clinda',
  'metronidazole': 'metro',
  'steroid': 'steriods?',
  'antibiotic': 'anti-?botics?',
  'soya': r'soy(?:a?[ -]?beans?)?',
  'clavulanic acid': '(?:potassium )?clavulanate',
  'valproic acid': '(?:sodium )?valproate|divalproex',
  'fusidic acid': '(?:sodium )?fusidate',
  'iron':
      '(?:carbonyl |elemental )iron|(?:ferrous|ferric|iron)(?: hydroxide)?(?: polymaltose)?'
      '(?: complex)?',
  'vitamin C': '(?:l[ -])?ascorbic acid|(?:sodium|calcium) ascorbate|vitamin c',
  'vitamin D3': 'chole?calciferol|colecalciferol|vitamin d3?',
  'amoxicillin + clavulanic acid': 'co-?amoxiclav|amoxy?clav',
  'sulfamethoxazole + trimethoprim': 'co-?trimoxazole',
  'codeine + paracetamol': 'co-?codamol',
};

final _wellKnown = {for (final name in _knownAs.keys) _spelled(name)};

/// What else they are called, each name in a group of its own.
final _otherNames = RegExp(
  '(?<![a-z-])(?:${_knownAs.values.map((others) => '($others)').join('|')})(?![a-z])',
);

String _knownName(Match m) {
  var i = 1;
  while (m[i] == null) {
    i++;
  }
  return _knownAs.keys.elementAt(i - 1);
}

/// Medicines that do the work of another one: its active half, or what the body makes of it.
final _halfOf = const {
  'levocetirizine': 'cetirizine',
  'desloratadine': 'loratadine',
  'desvenlafaxine': 'venlafaxine',
  'valaciclovir': 'aciclovir',
  'dexchlorpheniramine': 'chlorpheniramine',
  'esomeprazole': 'omeprazole',
  'dexrabeprazole': 'rabeprazole',
  'dexlansoprazole': 'lansoprazole',
  'levofloxacin': 'ofloxacin',
  'levosalbutamol': 'salbutamol',
  'escitalopram': 'citalopram',
  'dexibuprofen': 'ibuprofen',
  'dexketoprofen': 'ketoprofen',
  's-amlodipine': 'amlodipine',
  'levamlodipine': 'amlodipine',
  's-metoprolol': 'metoprolol',
  's-pantoprazole': 'pantoprazole',
  'levosulpiride': 'sulpiride',
  'eszopiclone': 'zopiclone',
}.map((half, whole) => MapEntry(_spelled(half), _spelled(whole)));

/// Families of related medicines: what people call them, and what the names of their members
/// have in common. Somebody who reacts to one member can react to the others.
///
/// Some are left out on purpose. Water tablets and tablets for diabetes are related to sulfa,
/// but hardly anybody reacts to both, and a sulphate is no relative at all. Paracetamol is what
/// people take who cannot take other painkillers.
final _families = const {
  'antibiotic|cephalosporin|beta ?lactam': r'cillin|\bcef|penem',
  'antibiotic|sulfonamide|sulfur': r'\bsulfa(?!te)|sulfisoxazole',
  'antibiotic|macrolide': 'thromycin',
  'antibiotic|quinolone': 'floxacin|nalidixic',
  'antibiotic|tetracycline': 'cyclin',
  'antibiotic|aminoglycoside':
      'gentamicin|tobramycin|amikacin|neomycin|framycetin|streptomycin|kanamycin',
  'antibiotic|lincosamide': 'clindamycin|lincomycin',
  'antibiotic|nitroimidazole': 'nidazole',
  'antibiotic|rifamycin': r'\brifa',
  r'antifungal|\bazole': 'conazole|clotrimazole',
  'nsaid|pain ?killer|antiinflammatory':
      r'aspirin|salicylate|profen|fenac\b|fenamic|oxicam|coxib|ketorolac|indometacin|naproxen|'
      'nimesulide|etodolac|metamizole',
  'salicylate': 'aspirin|mesalazine|sulfasalazine',
  // Most people who cannot take aspirin can use this one on their skin.
  r'\bsalicylate': 'salicylic',
  r'(?<!non )\bsteroid|corticosteroid':
      'corti|zacort|predn|metasone|cinolone|cinonide|betaso|ticasone|sonide|fluorometholone',
  'opioid|opiate': r'cod(?:e?ine|one)|morphine|tramadol|tapentadol|fentanyl|buprenorphine',
  'anaesthe': 'caine',
  'epilepsy|antiepileptic|anticonvulsant':
      'carbamazepine|carbazepine|phenytoin|phenobarbital|primidone|lamotrigine',
  'ace inhibitor': r'pril\b',
  'proton pump inhibitor': '(?<!pi)prazole',
  'h2 blocker': '(?:rani|famo|cime|niza)tidine',
  r'\bstatin': 'vastatin',
  'heparin': r'parin\b',
  'phenothiazine': '(?<!pi)perazine|promazine|promethazine|phenazine',
  'piperazine': 'cetirizine|hydroxyzine',
  'cobalamin': r'cobalamin|\bb ?12\b',
  'iodine|contrast': r'\biod|amiodarone',
  'latex': 'latex|rubber',
  r'plaster|adhesive|\btape\b': 'plaster(?! of)|adhesive',
  r'\bnut\b': 'peanut|ground ?nut|arachis|almond|walnut|cashew|hazelnut|pistachio',
  'milk|dairy': 'whey|casein|milk (?:protein|solid|powder)',
  'shell ?fish|prawn|shrimp|crab|sea ?food': 'glucosamine|chitosan|oyster|krill',
  r'sea ?food': r'(?<!shell )\bfish|cod liver|omega 3',
}.map((names, members) => MapEntry(RegExp(_folded(names)), RegExp(_folded(members))));

/// Antibiotics without relatives here. They only matter to somebody who reacts to all of them.
final _loneAntibiotics = RegExp(
  _folded(
    'chloramphenicol|mupirocin|fusidic|bacitracin|polymyxin|colistin|nitrofurantoin|fosfomycin|'
    'linezolid|vancomycin|trimethoprim',
  ),
);

/// One spelling for what people and packs write in several: sulphur and sulfur, cephalexin and
/// cefalexin, amoxycillin and amoxicillin, antifungal and anti-fungals.
String _spelled(String name) => _folded(comparable(name))
    .replaceAll(RegExp(r'\S+[ -]free\b'), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
    .replaceAll(RegExp(r'(?<=[a-z]{2}[^isu])s\b|(?<=\banti) '), '')
    .trim();

/// Letters that sound alike become the same one. Patterns go through this too, so that they fit.
String _folded(String text) => text
    .replaceAll('ph', 'f')
    .replaceAll('th', 't')
    .replaceAll('y', 'i')
    .replaceAll(RegExp('[ao]e'), 'e')
    .replaceAllMapped(RegExp(r'([cflmnprst])\1'), (m) => m[1]!);

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// For the middle of a sentence. What starts with an abbreviation stays as it is.
String _small(String s) =>
    RegExp('^[A-Z][a-z]').hasMatch(s) ? s[0].toLowerCase() + s.substring(1) : s;

String _join(List<String> words) => words.length < 2
    ? words.join()
    : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
