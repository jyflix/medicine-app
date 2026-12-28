import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

Product item(String name, String salt, [DosageForm form = DosageForm.tablet]) => Product(
  id: name,
  name: name,
  salt: salt,
  form: form,
  maker: 'Maker',
  categoryId: 'c',
  pack: 'Strip',
  mrp: Money.of(10),
  price: Money.of(9),
  createdAt: DateTime(2026),
);

/// What people write down as an allergy, the packs to `ask` about, and some that are `fine`.
const _allergies = <(String, {List<String> ask, List<String> fine})>[
  (
    'Penicillin',
    ask: [
      'Amoxycillin 500 mg',
      'Amoxicillin (as trihydrate) and potassium clavulanate',
      'Ampicillin + Cloxacillin',
      'Phenoxymethylpenicillin',
      // Near relatives: their leaflets ask about penicillin.
      'Cefixime 200 mg',
      'Cephalexin',
      'Faropenem sodium',
    ],
    fine: ['Azithromycin', 'Ciprofloxacin', 'Penicillamine'],
  ),
  ('pencillin injection', ask: ['Amoxicillin'], fine: ['Insulin glargine']),
  ('Amox', ask: ['Amoxycillin 250 mg', 'Cefixime'], fine: ['Azithromycin']),
  ('Cephalosporins', ask: ['Cefuroxime axetil', 'Amoxycillin'], fine: ['Doxycycline']),
  (
    'Sulfa',
    ask: [
      'Sulphamethoxazole 400 mg + Trimethoprim 80 mg',
      'Co-trimoxazole',
      'Silver sulphadiazine 1% w/w',
      'Sulfasalazine',
    ],
    fine: [
      // A sulphate, sulphur and a sulphite are something else.
      'Zinc sulphate 20 mg',
      'Salbutamol sulfate 2 mg',
      'Glucosamine sulphate potassium chloride 750 mg',
      'Magnesium sulphate',
      'Sulphur 5%',
      'Sodium metabisulphite',
      // Relatives on paper, but hardly anybody reacts to both.
      'Frusemide 40 mg',
      'Hydrochlorothiazide',
      'Glimepiride',
      'Busulfan',
    ],
  ),
  ('Sulpha drugs', ask: ['Sulfadiazine'], fine: ['Ferrous sulphate']),
  ('Sulphur', ask: ['Sulphacetamide', 'Sulphur 5%'], fine: ['Morphine sulphate']),
  ('Septran', ask: ['Sulfadiazine', 'Trimethoprim'], fine: ['Ofloxacin']),
  (
    'Aspirin',
    ask: [
      'Acetylsalicylic acid 75 mg',
      'Ibuprofen',
      'Diclofenac diethylamine',
      'Mefenamic acid',
      'Etoricoxib',
      'Naproxen sodium',
      'Indomethacin',
      'Menthol, camphor and methyl salicylate',
      'Mesalamine',
    ],
    fine: ['Paracetamol', 'Salicylic acid 2%', 'Darifenacin', 'Solifenacin succinate'],
  ),
  ('asprin', ask: ['Aspirin'], fine: ['Clopidogrel']),
  // Somebody who reacts to all salicylates cannot have this one on the skin either.
  ('Salicylates', ask: ['Salicylic acid 2%', 'Aspirin 75 mg'], fine: ['Ascorbic acid']),
  ('NSAIDs', ask: ['Aceclofenac', 'Ketorolac tromethamine', 'Meloxicam'], fine: ['Tramadol']),
  // Paracetamol is what people take who cannot take the others.
  ('Pain killers', ask: ['Diclofenac 50 mg', 'Nimesulide'], fine: ['Paracetamol']),
  // The catalogue below knows what is in these brands.
  ('Brufen', ask: ['Ibuprofen', 'Aceclofenac'], fine: ['Cetirizine']),
  ('Crocin', ask: ['Acetaminophen'], fine: ['Caffeine', 'Phenylephrine']),
  // One of them has a name that is no brand.
  ('Calcium', ask: ['Magnesium and calcium carbonate'], fine: ['Vitamin D3']),
  // With a letter wrong it still has all of its relatives.
  ('Ibuprofin', ask: ['Diclofenac'], fine: ['Baclofen']),
  ('Diclofenec', ask: ['Naproxen'], fine: ['Dicyclomine']),
  ('Paracitamol', ask: ['Paracetamol 650 mg'], fine: ['Ibuprofen']),
  (
    'Antibiotics',
    ask: ['Amoxycillin', 'Azithromycin', 'Levofloxacin', 'Mupirocin 2%', 'Chloramphenicol'],
    fine: ['Fluconazole'],
  ),
  ('Mupirocin', ask: ['Mupirocin 2% w/w'], fine: ['Chloramphenicol']),
  ('Erythromycin', ask: ['Azithromycin'], fine: ['Clindamycin', 'Streptomycin']),
  ('Ciprofloxacin', ask: ['Ofloxacin and ornidazole'], fine: ['Metronidazole']),
  ('Cipro', ask: ['Ciprofloxacin 500 mg', 'Norfloxacin'], fine: ['Cyproheptadine']),
  ('Metronidazole', ask: ['Ofloxacin and ornidazole'], fine: ['Ofloxacin', 'Omeprazole']),
  ('Tetracycline', ask: ['Doxycycline hyclate'], fine: ['Dicyclomine']),
  ('Neomycin', ask: ['Framycetin sulphate', 'Gentamycin'], fine: ['Clindamycin']),
  ('Fluconazole', ask: ['Clotrimazole', 'Ketoconazole 2% w/v'], fine: ['Pantoprazole']),
  ('Omeprazole', ask: ['Esomeprazole', 'Pantoprazole sodium'], fine: ['Aripiprazole']),
  ('Ranitidine', ask: ['Famotidine 20 mg'], fine: ['Omeprazole']),
  ('Prochlorperazine', ask: ['Promethazine'], fine: ['Piperazine citrate']),
  (
    'Steroids',
    ask: ['Prednisolone', 'Betamethasone valerate', 'Fluticasone furoate', 'Deflazacort'],
    fine: ['Spironolactone', 'Progesterone'],
  ),
  ('Non-steroidal anti-inflammatories', ask: ['Naproxen'], fine: ['Hydrocortisone']),
  ('Heparin', ask: ['Enoxaparin sodium 40 mg'], fine: ['Warfarin']),
  ('Statins', ask: ['Atorvastatin', 'Rosuvastatin calcium'], fine: ['Nystatin']),
  ('Phenytoin', ask: ['Carbamazepine', 'Phenobarbitone'], fine: ['Sodium valproate']),
  ('Enalapril', ask: ['Ramipril', 'Perindopril erbumine'], fine: ['Telmisartan']),
  ('Codeine', ask: ['Tramadol hydrochloride'], fine: ['Dextromethorphan']),
  ('Cetrizine', ask: ['Levocetirizine', 'Hydroxyzine'], fine: ['Cetrimide', 'Loratadine']),
  ('Lignocaine', ask: ['Lidocaine 2%'], fine: ['Caffeine']),
  ('Local anesthesia', ask: ['Lignocaine 2%'], fine: ['Tetanus vaccine']),
  ('Iodine', ask: ['Povidone iodine', 'Amiodarone'], fine: ['Levothyroxine', 'Period pads']),
  ('Isabgol', ask: ['Psyllium husk (isabgol)'], fine: ['Lactulose']),
  ('Iron', ask: ['Ferrous fumarate and folic acid'], fine: ['Spironolactone']),
  ('Vitamin B12', ask: ['Methylcobalamin 1500 mcg'], fine: ['Vitamin B6']),
  ('Peanuts', ask: ['Arachis oil', 'Sweet almond oil'], fine: ['Coconut oil']),
  ('Nuts', ask: ['Almond oil', 'Ground nut oil'], fine: ['Nutmeg']),
  ('Soy', ask: ['Soya protein isolate'], fine: ['Whey protein']),
  ('Eggs', ask: ['Egg albumin'], fine: ['Veggie wash']),
  ('Milk', ask: ['Whey protein', 'Skimmed milk powder'], fine: ['Milk of magnesia']),
  ('Latex', ask: ['Natural rubber latex'], fine: ['Latex-free gloves']),
  ('Shellfish', ask: ['Glucosamine and chondroitin'], fine: ['Cod liver oil']),
  ('Shell fish', ask: ['Glucosamine'], fine: ['Fish oil']),
  ('Sea food', ask: ['Glucosamine', 'Fish oil'], fine: ['Sea buckthorn']),
  ('Fish', ask: ['Cod liver oil', 'Omega 3 fatty acids'], fine: ['Glucosamine']),
  ('Adhesive tape', ask: ['Washproof adhesive bandages'], fine: ['Plaster of Paris bandage']),
  ('Wool', ask: ['Wool fat'], fine: ['Absorbent cotton wool']),
  ('Amoxycillin', ask: ['Amoxicillin 500 mg'], fine: ['Azithromycin']),
  ('Acetaminophen', ask: ['Paracetamol 650 mg'], fine: ['Aspirin']),
  ('Penicillin or sulfa', ask: ['Amoxicillin', 'Sulfadiazine'], fine: ['Paracetamol']),
  // With the hidden hyphen that web pages put into long words.
  ('Peni\u00ADcillin', ask: ['Penicillin V 250 mg'], fine: ['Paracetamol']),
  ('Cold', ask: [], fine: ['Paracetamol', 'Phenylephrine']),
  ('Dust', ask: [], fine: ['Paracetamol']),
  ('No known allergies', ask: [], fine: ['Paracetamol', 'Amoxicillin']),
  // Hydroquinone and vanillin have these in the middle.
  ('None', ask: [], fine: ['Hydroquinone']),
  ('Nil', ask: [], fine: ['Vanillin']),
];

Patient person(String name, String relation, List<String> allergies) =>
    Patient(id: name, name: name, relation: relation, allergies: allergies);

void main() {
  final paracetamol = item('Paracetamol 650', 'Paracetamol');
  final coldRelief = item('Cold relief', 'Paracetamol 500 mg + Phenylephrine 10 mg');
  final amoxicillin = item('Amoxicillin 500', 'Amoxicillin', DosageForm.capsule);
  final ibuprofen = item('Ibuprofen 400', 'Ibuprofen');
  final cetirizine = item('Cetirizine 10', 'Cetirizine');

  test('reads ingredients out of combined names', () {
    expect(ingredientsOf(coldRelief), ['paracetamol', 'phenylephrine']);
    expect(ingredientsOf(item('A', 'Amoxicillin (as trihydrate) and Clavulanic acid')), [
      'amoxicillin',
      'clavulanic acid',
    ]);
    expect(ingredientsOf(item('T', 'Digital thermometer', DosageForm.device)), isEmpty);
  });

  test('uses the name people know, and leaves out what an ingredient is bound to', () {
    expect(ingredientsOf(item('D3', 'Cholecalciferol (vitamin D3) 60000 IU')), ['vitamin D3']);
    expect(ingredientsOf(item('Zinc', 'Zinc sulphate 20 mg')), ['zinc']);
    expect(ingredientsOf(item('Eno', 'Sodium bicarbonate')), ['sodium bicarbonate']);
    expect(
      safetyNotes([item('A', 'Metoprolol succinate'), item('B', 'Metoprolol tartrate')]),
      hasLength(1),
    );
  });

  test('the same ingredient in two medicines', () {
    final notes = safetyNotes([paracetamol, coldRelief, cetirizine]);
    expect(notes, hasLength(1));
    expect(notes.single.kind, SafetyKind.sameIngredient);
    expect(notes.single.title, 'Paracetamol twice');
    expect(
      notes.single.text,
      'Paracetamol 650 and Cold relief both contain paracetamol. '
      'Ask the pharmacist before taking them together.',
    );
    expect(notes.single.productIds, ['Paracetamol 650', 'Cold relief']);
  });

  test('two products sharing two ingredients give one note', () {
    final notes = safetyNotes([coldRelief, item('Flu', 'Phenylephrine + Paracetamol')]);
    expect(notes.single.title, 'Paracetamol and phenylephrine twice');
  });

  test('two forms of one medicine', () {
    final note = safetyNotes([cetirizine, item('Monty LC', 'Montelukast + Levocetirizine')]).single;
    expect(note.title, 'Nearly the same medicine');
    expect(
      note.text,
      'Cetirizine 10 and Monty LC contain cetirizine and levocetirizine, which work in the same '
      'way. Ask the pharmacist before taking them together.',
    );
  });

  test('one medicine under two names', () {
    String? about(String one, String other) =>
        safetyNotes([item('One', one), item('Other', other)]).firstOrNull?.title;
    const pairs = [
      ('Paracetamol 650 mg', 'Acetaminophen 500 mg', 'Paracetamol twice'),
      ('Amoxycillin 500 mg', 'Amoxicillin trihydrate', 'Amoxycillin twice'),
      ('Cephalexin 500 mg', 'Cefalexin monohydrate', 'Cephalexin twice'),
      ('Frusemide 40 mg', 'Furosemide and spironolactone', 'Furosemide twice'),
      ('Vitamin D3 60,000 IU', 'Calcium carbonate and cholecalciferol', 'Vitamin D3 twice'),
      ('Ferrous ascorbate and folic acid', 'Carbonyl iron 100 mg', 'Iron twice'),
      ('Clopidogrel bisulphate', 'Aspirin + Clopidogrel hydrogen sulphate', 'Clopidogrel twice'),
      ('Paracetamol 325 mg', 'Each 5 ml contains: Paracetamol IP 125 mg', 'Paracetamol twice'),
      (
        'Amoxycillin 500 mg and Potassium clavulanate 125 mg',
        'Co-amoxiclav',
        'Amoxycillin and clavulanic acid twice',
      ),
      ('S(-)Amlodipine besylate 2.5 mg', 'Amlodipine 5 mg', 'Nearly the same medicine'),
      ('Dexibuprofen', 'Ibuprofen and paracetamol', 'Nearly the same medicine'),
    ];
    for (final (one, other, title) in pairs) {
      expect(about(one, other), title, reason: '$one with $other');
    }
    const different = [
      ('Vitamin B6 10 mg', 'Vitamin B12 500 mcg'),
      ('Potassium citrate', 'Potassium chloride'),
      ('Zinc sulphate', 'Magnesium sulphate'),
      ('Clotrimazole', 'Co-trimoxazole'),
      ('Prednisone', 'Primidone'),
    ];
    for (final (one, other) in different) {
      expect(about(one, other), isNull, reason: '$one with $other');
    }
    // One product can name the same vitamin twice.
    expect(about('Ascorbic acid 100 mg and sodium ascorbate 450 mg', 'Zinc'), isNull);
  });

  test('tells products of one name apart, and only those', () {
    final ours = paracetamol.copyWith(id: 'a', maker: 'Cipla');
    final theirs = paracetamol.copyWith(id: 'b', maker: 'Micro Labs');
    expect(
      safetyNotes([ours, theirs]).single.text,
      'Paracetamol 650 by Cipla and Paracetamol 650 by Micro Labs both contain paracetamol. '
      'Ask the pharmacist before taking them together.',
    );
    final small = ours.copyWith(pack: 'Strip of 10 tablets');
    final large = ours.copyWith(id: 'c', pack: 'Strip of 15 tablets');
    expect(
      safetyNotes([small, large, coldRelief]).single.text,
      startsWith(
        'Paracetamol 650 (strip of 10 tablets), Paracetamol 650 (strip of 15 tablets) and '
        'Cold relief all contain paracetamol.',
      ),
    );
    expect(
      safetyNotes(
        [small, theirs, cetirizine],
        patients: [
          person('Asha', 'Self', ['Paracetamol']),
        ],
      ).last.text,
      'Asha is allergic to paracetamol. Check Paracetamol 650 by Cipla and Paracetamol 650 by '
      'Micro Labs with the pharmacist first.',
    );
  });

  test('a cream is not a second dose, but baby drops are', () {
    expect(
      safetyNotes([item('Gel', 'Diclofenac', DosageForm.cream), item('Tab', 'Diclofenac')]),
      isEmpty,
    );
    final eye = item('Ofloxacin eye drops', 'Ofloxacin 0.3%', DosageForm.drops);
    expect(safetyNotes([eye, item('Tab', 'Ofloxacin 200 mg')]), isEmpty);
    final drops = item('Baby drops', 'Paracetamol', DosageForm.drops);
    expect(safetyNotes([drops, paracetamol]).single.title, 'Paracetamol twice');
  });

  test('allergies match by family, not only by name', () {
    final notes = safetyNotes(
      [amoxicillin, cetirizine],
      patients: [
        person('Meera', 'Mother', ['Penicillin']),
      ],
    );
    expect(notes.single.kind, SafetyKind.allergy);
    expect(notes.single.title, 'Penicillin allergy');
    expect(
      notes.single.text,
      'Meera is allergic to penicillin. Check Amoxicillin 500 with the pharmacist first.',
    );
    expect(
      safetyNotes(
        [ibuprofen],
        patients: [
          person('Asha', 'Self', ['aspirin']),
        ],
      ).single.text,
      'Asha is allergic to aspirin. Check Ibuprofen 400 with the pharmacist first.',
    );
  });

  test('an antiseptic can cause an allergy too', () {
    final liquid = item('Antiseptic', 'Chlorhexidine and cetrimide', DosageForm.care);
    final family = [
      person('Ravi', 'Self', ['Chlorhexidine']),
    ];
    expect(safetyNotes([liquid], patients: family).single.productIds, ['Antiseptic']);
  });

  group('somebody who writes down', () {
    for (final (allergy, :ask, :fine) in _allergies) {
      test(allergy, () {
        final notes = safetyNotes(
          [
            for (final pack in [...ask, ...fine]) item(pack, pack, DosageForm.care),
          ],
          patients: [
            person('Asha', 'Self', [allergy]),
          ],
          catalogue: [
            item('Brufen 400', 'Ibuprofen'),
            item('Septran DS', 'Sulphamethoxazole 800 mg + Trimethoprim 160 mg'),
            item('Crocin Advance', 'Paracetamol'),
            item('Crocin Cold & Flu', 'Paracetamol, caffeine and phenylephrine'),
            item('Cold relief', 'Paracetamol and phenylephrine'),
            item('Calcium + D3', 'Calcium carbonate and vitamin D3'),
          ],
        );
        expect(notes.expand((n) => n.productIds), ask);
      });
    }
  });

  group('a medicine for older people', () {
    final now = DateTime(2026, 3, 1);
    Patient born(int? year) =>
        Patient(id: 'p', name: 'Vihaan Rao', relation: 'Son', birthYear: year);

    test('is a question for the pharmacist when somebody is too young', () {
      final tablets = paracetamol.copyWith(fromYears: () => 12);
      expect(
        ageWarning(tablets, born(2019), now),
        'Paracetamol 650 is for people from 12 years. Vihaan is 7. Ask the pharmacist first.',
      );
      expect(
        ageWarning(tablets, born(2026), now),
        'Paracetamol 650 is for people from 12 years. Vihaan is not a year old yet. '
        'Ask the pharmacist first.',
      );
      for (final fine in [2014, 1950, null]) {
        expect(ageWarning(tablets, born(fine), now), isNull, reason: '$fine');
      }
      expect(ageWarning(paracetamol, born(2024), now), isNull, reason: 'The pack names no age');
    });

    test('is another one than a medicine for children', () {
      Product pack(String use) => paracetamol.copyWith(uses: ['Pain', use]);
      for (final use in ['Fever in children', 'Teething in babies', 'For a child', 'Infants']) {
        expect(pack(use).forChildren, isTrue, reason: use);
      }
      for (final use in ['After childbirth', 'Fever', 'Kidney stones']) {
        expect(pack(use).forChildren, isFalse, reason: use);
      }
    });
  });

  test('stays quiet when there is nothing certain to say', () {
    final family = [
      person('Meera', 'Mother', ['Penicillin', 'Peanuts', 'x']),
    ];
    expect(safetyNotes([paracetamol, cetirizine, ibuprofen], patients: family), isEmpty);
    expect(safetyNotes([], patients: family), isEmpty);
    expect(safetyNotes([amoxicillin]), isEmpty);
  });
}
