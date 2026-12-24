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

  final byIngredient = <String, List<Product>>{};
  for (final p in items.where((p) => _swallowed.contains(p.form))) {
    for (final ingredient in ingredientsOf(p)) {
      (byIngredient[ingredient] ??= []).add(p);
    }
  }
  // Two products that share several ingredients get one note, not several.
  final shared = <String, (List<Product>, List<String>)>{};
  byIngredient.forEach((ingredient, products) {
    if (products.length < 2) return;
    final key = products.map((p) => p.id).join('|');
    (shared[key] ??= (products, [])).$2.add(ingredient);
  });
  for (final (products, ingredients) in shared.values) {
    final what = _join(ingredients);
    notes.add(
      SafetyNote(
        kind: SafetyKind.sameIngredient,
        title: '${_capital(what)} twice',
        text:
            '${_join([for (final p in products) p.name])} '
            '${products.length == 2 ? 'both' : 'all'} contain $what. '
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

/// The active ingredients of a medicine, in lower case and without strengths. Empty for
/// devices and everyday care.
List<String> ingredientsOf(Product p) => p.form == DosageForm.device || p.form == DosageForm.care
    ? const []
    : [
        for (final part in p.salt.toLowerCase().split(_separator))
          if (part.replaceAll(_strength, '').trim() case final name when name.length > 2) name,
      ];

/// Forms that end up in the bloodstream, where a double dose matters.
const _swallowed = {
  DosageForm.tablet,
  DosageForm.capsule,
  DosageForm.syrup,
  DosageForm.sachet,
  DosageForm.injection,
};

final _separator = RegExp(r'\s*(?:\+|,|/|&|\band\b|\bwith\b)\s*');
final _strength = RegExp(r'\d+(?:\.\d+)?\s*(?:mg|mcg|ml|g|iu|%)?(?:\b|$)|\(.*?\)');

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
  if (ingredient.contains(said) || said.contains(ingredient)) return true;
  return _families.entries.any(
    (family) =>
        (said.contains(family.key) || family.value.any(said.contains)) &&
        family.value.any(ingredient.contains),
  );
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _join(List<String> words) => words.length < 2
    ? words.join()
    : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
