import 'enums.dart';
import 'models/catalog.dart';
import 'models/people.dart';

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
  final String title;
  final String text;
  final List<String> productIds;
}

/// Checks [items] against each other and against the allergies recorded for [patients].
///
/// Deliberately narrow. It only says what is certain from the ingredient names: the same
/// ingredient twice, or an ingredient from a family someone is allergic to.
List<SafetyNote> safetyNotes(Iterable<Product> items, {Iterable<Patient> patients = const []}) {
  final notes = <SafetyNote>[];

  final byIngredient = <String, List<(Product, String)>>{};
  for (final p in items.where((p) => _swallowed.contains(p.form))) {
    for (final name in ingredientsOf(p)) {
      (byIngredient[_halfOf[name] ?? name] ??= []).add((p, name));
    }
  }
  // Two products that share several ingredients get one note, not several.
  final shared = <String, (List<Product>, Set<String>)>{};
  for (final uses in byIngredient.values) {
    if (uses.length < 2) continue;
    final products = [for (final (p, _) in uses) p];
    (shared[products.map((p) => p.id).join('|')] ??= (
      products,
      {},
    )).$2.addAll([for (final (_, name) in uses) name]);
  }
  for (final (products, names) in shared.values) {
    final what = _join([...names]);
    final alike = names.any((n) => names.contains(_halfOf[n]));
    notes.add(
      SafetyNote(
        kind: SafetyKind.sameIngredient,
        title: alike ? 'Nearly the same medicine' : '${_capital(what)} twice',
        text:
            '${_join([for (final p in products) p.name])} '
            '${alike ? 'contain $what, which work in the same way.' : '${products.length == 2 ? 'both' : 'all'} contain $what.'} '
            'Ask the pharmacist before taking them together.',
        productIds: [for (final p in products) p.id],
      ),
    );
  }

  for (final patient in patients) {
    for (final allergy in patient.allergies) {
      final hits = [
        for (final p in items)
          if (ingredientsOf(p).any((i) => _triggers(allergy, i))) p,
      ];
      if (hits.isEmpty) continue;
      final names = _join([for (final p in hits) p.name]);
      notes.add(
        SafetyNote(
          kind: SafetyKind.allergy,
          title: '${allergy.trim()} allergy',
          text:
              '${patient.name} is allergic to ${allergy.trim().toLowerCase()}. '
              'Check $names with the pharmacist first.',
          productIds: [for (final p in hits) p.id],
        ),
      );
    }
  }
  return notes;
}

/// What is in a product, without strengths and salts. Empty for devices.
List<String> ingredientsOf(Product p) => p.form == DosageForm.device
    ? const []
    : [
        for (final part in p.salt.toLowerCase().split(_separator))
          if (part.replaceAll(_strength, '').trim().replaceFirst(_salts, '') case final name
              when name.length > 2)
            _knownAs[name] ?? name,
      ];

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

final _separator = RegExp(r'\s*(?:\+|,|/|&|\band\b|\bwith\b)\s*');
final _strength = RegExp(r'\d+(?:\.\d+)?\s*(?:mg|mcg|ml|g|iu|%)?(?:\b|$)|\(.*?\)');

/// What an ingredient is bound to. It does not change what the medicine is.
final _salts = RegExp(
  r'\s+(?:hydrochloride|hcl|succinate|tartrate|sodium|potassium|calcium|maleate|besylate|'
  r'besilate|diethylamine|mesylate|phosphate|sulphate|sulfate|trihydrate|dihydrate)$',
);

/// Other names for the same thing, and the one most people know.
const _knownAs = {
  'cholecalciferol': 'vitamin D3',
  'vitamin d3': 'vitamin D3',
  'ascorbic acid': 'vitamin C',
  'vitamin c': 'vitamin C',
  'acetaminophen': 'paracetamol',
  'acetylsalicylic acid': 'aspirin',
  'albuterol': 'salbutamol',
  'thyroxine': 'levothyroxine',
};

/// Medicines that are the active half of another one, sold on their own.
const _halfOf = {
  'levocetirizine': 'cetirizine',
  'esomeprazole': 'omeprazole',
  'dexrabeprazole': 'rabeprazole',
  'levofloxacin': 'ofloxacin',
  'levosalbutamol': 'salbutamol',
  'escitalopram': 'citalopram',
  'dexibuprofen': 'ibuprofen',
};

/// Families people name when they talk about an allergy, and the ingredients in them.
const _families = {
  'penicillin': ['amoxicillin', 'ampicillin', 'cloxacillin', 'benzylpenicillin', 'piperacillin'],
  'sulfa': ['sulfamethoxazole', 'sulfadiazine', 'cotrimoxazole', 'co-trimoxazole'],
  'macrolide': ['azithromycin', 'clarithromycin', 'erythromycin', 'roxithromycin'],
  'nsaid': _nsaids,
  'painkiller': _nsaids,
  'aspirin': _nsaids,
  'ibuprofen': _nsaids,
};

/// Someone who reacts to one of these often reacts to the others.
const _nsaids = [
  'aspirin',
  'aceclofenac',
  'diclofenac',
  'etoricoxib',
  'ibuprofen',
  'indomethacin',
  'ketorolac',
  'mefenamic acid',
  'naproxen',
  'nimesulide',
  'piroxicam',
];

bool _triggers(String allergy, String ingredient) {
  final said = allergy.toLowerCase().trim();
  if (said.length < 3) return false;
  final name = ingredient.toLowerCase();
  if (name.contains(said) || said.contains(name)) return true;
  return _families.entries.any(
    (family) =>
        (said.contains(family.key) || family.value.any(said.contains)) &&
        family.value.any(name.contains),
  );
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _join(List<String> words) => words.length < 2
    ? words.join()
    : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
