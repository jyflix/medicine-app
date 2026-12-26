import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_core/src/names.dart';
import 'package:pharmacy_core/src/safety.dart';
import 'package:pharmacy_core/src/seed/catalogue.dart';
import 'package:pharmacy_core/src/text.dart';
import 'package:test/test.dart';

Product item(
  String name, {
  String salt = '',
  String strength = '',
  String maker = 'Maker',
  DosageForm form = DosageForm.tablet,
  List<String> uses = const [],
  String? barcode,
  int sold = 0,
}) => Product(
  id: name,
  name: name,
  salt: salt,
  strength: strength,
  maker: maker,
  form: form,
  uses: uses,
  barcode: barcode,
  sold: sold,
  categoryId: 'c',
  pack: 'Strip',
  mrp: Money.of(10),
  price: Money.of(9),
  createdAt: DateTime(2026),
);

void main() {
  final shelf = [
    item('Paracetamol 650', salt: 'Paracetamol', strength: '650 mg', uses: ['Fever', 'Headache']),
    item('Paracetamol 500', salt: 'Paracetamol', strength: '500 mg', uses: ['Fever'], sold: 90),
    item('Cold relief', salt: 'Paracetamol + Cetirizine', uses: ['Runny nose', 'Fever']),
    item('Metformin 500', salt: 'Metformin', strength: '500 mg', maker: 'Nilgiri Labs'),
    item(
      'Honey cough syrup',
      salt: 'Dextromethorphan',
      form: DosageForm.syrup,
      uses: ['Dry cough'],
    ),
    item('Vitamin D3', salt: 'Cholecalciferol', strength: '60000 IU', barcode: '8901234567890'),
  ];
  List<String> find(String query) => [for (final p in searchProducts(shelf, query)) p.name];

  test('the name wins, then what sells', () {
    expect(find('para'), ['Paracetamol 500', 'Paracetamol 650', 'Cold relief']);
    expect(find('paracetamol 650').first, 'Paracetamol 650');
    expect(find('650mg'), ['Paracetamol 650']);
  });

  test('finds by ingredient, use, maker and form', () {
    expect(find('cetirizine'), ['Cold relief']);
    expect(find('fever'), containsAll(['Paracetamol 650', 'Paracetamol 500', 'Cold relief']));
    expect(find('nilgiri'), ['Metformin 500']);
    expect(find('syrup cough'), ['Honey cough syrup']);
  });

  test('forgives slips only when nothing matches', () {
    expect(find('paracetmol'), containsAll(['Paracetamol 500', 'Paracetamol 650']));
    expect(find('metfromin'), ['Metformin 500']);
    expect(find('vitamn d3'), ['Vitamin D3']);
    expect(find('cough'), ['Honey cough syrup']);
  });

  test('a slip in a number is another number', () {
    final shelf = [
      item('Alprazolam', strength: '0.5 mg'),
      item('Vitamin C', strength: '100 mg'),
      item('Metformin SR', strength: '1000 mg'),
    ];
    for (final typed in ['alprazolam 0.25', 'vitamin c 1000', 'metformin 1500', 'metformn 100.0']) {
      expect(searchProducts(shelf, typed), isEmpty, reason: typed);
    }
    expect([for (final p in searchProducts(shelf, 'metformn 1000')) p.name], ['Metformin SR']);
  });

  test('every word has to match', () {
    expect(find('paracetamol syrup'), isEmpty);
    expect(find('zzzz'), isEmpty);
    expect(find('   '), isEmpty);
    expect(find('?!'), isEmpty);
  });

  test('a barcode finds exactly one product', () {
    expect(find('8901234567890'), ['Vitamin D3']);
    expect(find('\u200B8901234567890\n'), ['Vitamin D3']);
  });

  test('reads every script, with or without the marks that join letters', () {
    final shelf = [
      for (final name in ['ಅರಿಶಿನ ಪುಡಿ', 'हल्दी पाउडर', 'ರಾಜ್\u200Cಕುಮಾರ್ ತೈಲ', 'Dolo 650'])
        item(name),
    ];
    for (final (typed, name) in [
      for (final p in shelf) (p.name, p.name),
      ('ಅರಿ', 'ಅರಿಶಿನ ಪುಡಿ'),
      ('हलदी', 'हल्दी पाउडर'),
      ('ರಾಜ್ಕುಮಾರ್', 'ರಾಜ್\u200Cಕುಮಾರ್ ತೈಲ'),
    ]) {
      expect([for (final p in searchProducts(shelf, typed)) p.name], [name], reason: typed);
    }
  });

  test('a letter that keyboards write in two ways is one letter', () {
    for (final (one, other) in [
      ('\u095bहर', 'ज\u093cहर'),
      ('ज\u093cहर', 'जहर'),
      ('साँप', 'सांप'),
      ('\u0972सिडिटी', 'अॅसिडिटी'),
      ('ডা\u09dfরি\u09dfা', 'ডা\u09af\u09bcরি\u09af\u09bcা'),
      ('ചൊറിച്ചി\u0d32\u0d4d\u200d', 'ചൊറിച്ചി\u0d7d'),
    ]) {
      expect(comparable(one), comparable(other), reason: one);
    }
    expect(comparable('ব\u09dc'), isNot(comparable('বড')), reason: 'These are two letters.');
  });

  test('a pasted page takes no longer than a few words', () {
    final shelf = [for (var i = 0; i < 500; i++) item('Lotion $i')];
    int quickest(String query) => Iterable.generate(5, (_) {
      final watch = Stopwatch()..start();
      searchProducts(shelf, query);
      return watch.elapsedMicroseconds;
    }).reduce(min);
    final words = quickest('lotion lotion lotion');
    expect(quickest('lotion ' * 4000), lessThan(words * 20 + 5000), reason: 'In µs');
  });

  group('on the shelves of the demo', () {
    final all = demoProducts(DateTime(2026, 12, 25, 9));

    /// What [query] finds, one maker of each, with a star on what needs a prescription.
    List<String> found(String query) =>
        {for (final p in searchProducts(all, query)) '${p.name}${p.needsRx ? '*' : ''}'}.toList();

    void finds(Map<String, List<String>> asked) => asked.forEach((query, names) {
      expect(found(query), names, reason: 'Searching for "$query"');
    });

    /// The first is the best answer, and the others are there as well.
    void starts(Map<String, List<String>> asked) => asked.forEach((query, names) {
      expect(found(query).firstOrNull, names.first, reason: 'Searching for "$query"');
      expect(found(query), containsAll(names), reason: 'Searching for "$query"');
    });

    const paracetamol = ['Paracetamol 650', 'Paracetamol syrup 250', 'Paracetamol drops'];

    test('a brand finds what has the same in it, and nothing else', () {
      finds({
        for (final brand in ['Crocin', 'dolo', 'CALPOL', 'croc', 'crosin']) brand: paracetamol,
        'Dolo650': ['Paracetamol 650'],
        'crocin syrup': ['Paracetamol syrup 250'],
        'ecosprin 75': ['Aspirin 75*'],
        'thyronom 50': ['Levothyroxine 50*'],
        'telma 4': ['Telmisartan 40*'],
        'montair lc': ['Montelukast + levocetirizine*'],
        'augmentin 625': ['Amoxicillin + clavulanate 625*'],
        'Met XL 25': ['Metoprolol 25*'],
        'digene': ['Antacid gel mint'],
        'electral': ['ORS orange'],
        'becosules': ['Vitamin B complex'],
        'band aid': ['Adhesive bandages'],
        'Band-Aid': ['Adhesive bandages'],
        'pampers medium': ['Baby diaper pants'],
        // Two medicines, one of them alone, or a word that makes it another one.
        'combiflam': [],
        'montair': [],
        'telma h': [],
        'glycomet gp': [],
        'crocin cold and flu': [],
        'calpol t': [],
      });
    });

    test('what must not be swapped is not looked up', () {
      finds({
        // Insulins that work for hours or for a day, and vitamin D from 1,000 to 600,000 units.
        for (final brand in ['mixtard', 'huminsulin', 'insugen', 'lantus']) brand: [],
        for (final brand in ['uprise d3', 'calcirol', 'd rise', 'arachitol']) brand: [],
        // One name for a medicine and for salt water, and one for a mixture of four.
        for (final brand in ['otrivin', 'nasivion s', 'volini']) brand: [],
        // Another medicine under nearly the same name.
        'taxim': [],
        'taxim o': ['Cefixime 200*'],
        's-amlong': [],
        'amlong': ['Amlodipine 5*'],
        // The tartrate works for hours, and the shop has the succinate.
        'metolar': [],
        'betaloc': [],
        'met xl': ['Metoprolol 25*'],
      });
    });

    test('a strength or a form that is not there is not replaced', () {
      finds({
        'thyronorm 25': [],
        'levothyroxine 25': [],
        'telma 80': [],
        'crocin 500': [],
        'paracetamol syrup': ['Paracetamol syrup 250'],
        'metformin syrup': [],
        'aspirin syrup': [],
      });
    });

    test('words from home are understood', () {
      for (final said in [
        'fever medicine', 'medicine for fever', 'temperature', 'high fever', 'bukhar ki dawa', //
        'बुखार की दवा', 'ಜ್ವರ', 'காய்ச்சல்', 'జ్వరం', 'പനി', 'জ্বর',
      ]) {
        expect(found(said), found('fever'), reason: said);
      }
      starts({
        'fever tablet': ['Paracetamol 650'],
        'head ache': ['Paracetamol 650'],
        'ತಲೆನೋವು': ['Paracetamol 650'],
        'loose motion': ['ORS orange', 'Zinc 20'],
        'dast': ['ORS orange'],
        'khansi': ['Herbal cough syrup'],
        'jukham': ['Cold relief tablets'],
        'cough and cold': ['Herbal cough syrup', 'Cold relief tablets'],
        'bp machine': ['BP monitor'],
        'sugar machine': ['Glucometer kit'],
        'b.p. tablet': ['BP monitor', 'Amlodipine 5*'],
        'diaper': ['Baby diaper pants', 'Diaper rash cream'],
        'pain relief': ['Pain relief spray'],
        'vitamin c': ['Vitamin C 500'],
        'tablets': ['Cold relief tablets', 'Metformin 500*'],
      });
    });

    test('a few letters do not find something else', () {
      finds({
        // "Gastro-resistant" once made aspirin the only answer.
        'gas tablet': ['Antacid gel mint'],
        'gas': ['Antacid gel mint'],
        'burn': ['Povidone iodine ointment'],
        'tan': ['Sunscreen SPF 50'],
        'hay fever': ['Montelukast + levocetirizine*'],
        for (final nothing in ['ear pain', 'acne', 'age', 'sleeping pills', 'medicine for']) //
          nothing: [],
        // What lowers the pressure is about the last thing for them.
        for (final low in ['low bp', 'bp low', 'low sugar', 'sugar low']) low: [],
        'low vitamin d': ['Vitamin D3 60K'],
      });
      expect(found('fever'), isNot(contains(startsWith('Montelukast'))));
    });

    test('for a child there is only what suits one', () {
      finds({
        'paracetamol for my son': ['Paracetamol syrup 250', 'Paracetamol drops'],
        'fever syrup for kids': ['Paracetamol syrup 250'],
        'azithral for my daughter': ['Azithromycin 500*'],
        'cough syrup for 3 year old': [],
        'vapour rub for a baby': [],
        'band aid for kids': ['Adhesive bandages'],
      });
      starts({
        'fever for child': ['Paracetamol syrup 250', 'Paracetamol drops'],
        'fever 4 years old': ['Paracetamol syrup 250'],
        'baby fever': ['Paracetamol drops'],
        'cough 6 year old': ['Herbal cough syrup'],
        'ors for kids': ['ORS orange'],
        'for my son': ['Paracetamol syrup 250'],
        'diaper 8 kg': ['Baby diaper pants'],
      });
      for (final asked in ['fever for child', 'fever age 7', 'fever 8 months old']) {
        expect(found(asked), isNot(anyElement(anyOf(endsWith('650'), endsWith('*')))));
      }
      expect(found('fever aged 40'), found('fever'));
    });

    test('it says why these are there', () {
      String? why(String query) => whyThese(query, searchProducts(all, query));
      expect(why('Crocin'), 'Crocin has paracetamol in it. So do these 5. Compare the strength.');
      expect(
        why('crocin syrup'),
        'Crocin has paracetamol in it. So does this one. Compare the strength.',
      );
      expect(
        why('thyronorm'),
        'Thyronorm has levothyroxine in it. So does this one. '
        'The pharmacist compares it with your prescription first.',
      );
      expect(
        why('sinarest'),
        'Sinarest has paracetamol, phenylephrine and chlorpheniramine in it. So does this one. '
        'Compare the strength.',
      );
      expect(why('huggies'), 'This is what we have in place of Huggies.');
      expect(why('gelusil'), 'This is what we have in place of Gelusil.');
      for (final plain in ['paracetamol', 'fever', 'bukhar', 'paracetmol', 'zzzz', '']) {
        expect(why(plain), isNull, reason: plain);
      }
    });

    test('a word is not taken for another one', () {
      finds({
        for (final nothing in [
          // Honey, a stone, "came", to burn, months, a rose, ointment, and pills for not getting
          // pregnant. Each of them looks like a complaint in some language.
          'madhu', 'modhu', 'kallu', 'vanthu', 'jalan', 'manta', 'mahine', 'gulab', 'malam', //
          'mala', 'mala d', 'panty',
          // For swallowing, and for having a child.
          'khane ki dawa', 'bachcha hone ki dawa',
          // It empties the bowels in Hindi, and in Marathi it is what comes of that.
          'julab', 'जुलाब', 'julab ki goli',
          // The opposite of what helps.
          'sugar kam', 'शुगर कम', 'बीपी लो', 'बुखार नहीं है', 'period nahi aaya', //
          'dast karne ki dawa', 'ulti karne ki dawa', 'dast band karne ki dawa',
          // A syrup or a powder for something else, and a lotion for rough elbows.
          'itching syrup', 'vomiting syrup', 'उल्टी सिरप', 'itching powder', 'baby cough',
          // Only the beginning: it may be a pain in the chest.
          'सीने', 'छातीत', 'நெஞ்சு', 'గుండె', 'ఛాతీ', 'നെഞ്ച്', 'रक्त', 'ರಕ್ತ',
        ])
          nothing: [],
        for (final bandage in ['patti', 'पट्टी']) bandage: ['Crepe bandage', 'Adhesive bandages'],
        for (final cold in ['thanda', 'jukham', 'जुकाम']) cold: found('cold'),
        for (final fever in ['juram', 'ஜுரம்', 'jwarakke']) fever: found('fever'),
        'sali': ['Saline nasal drops', 'Cold relief tablets', 'Decongestant nasal spray'],
        'कफ सिरप': ['Herbal cough syrup', 'Ambroxol syrup*'],
        // A tablet for loose motions, or one that causes them: whoever asks sees both.
        'bhedi': ['ORS orange', 'Zinc 20'],
        'ಭೇದಿ ಮಾತ್ರೆ': ['ORS orange', 'Zinc 20', 'Isabgol husk'],
        'pet saaf karne ki dawa': ['Isabgol husk'],
      });
      // What is for the chest pain of a weak heart is no painkiller.
      for (final pain in ['pain', 'pain tablet', 'pain relief', 'दर्द', 'ನೋವು']) {
        expect(found(pain), isNotEmpty, reason: pain);
        for (final heart in ['Amlodipine 5*', 'Metoprolol 25*']) {
          expect(found(pain), isNot(contains(heart)), reason: pain);
        }
      }
    });

    test('whole sentences are understood', () {
      starts({
        'mujhe bukhar hai': ['Paracetamol 650'],
        'ಜ್ವರಕ್ಕೆ ಮಾತ್ರೆ': ['Paracetamol 650'],
        'জ্বরের ওষুধ': ['Paracetamol 650'],
        'പനിക്ക് മരുന്ന്': ['Paracetamol 650'],
        'bukhar aur sir dard': ['Paracetamol 650'],
        'लहान मुलांसाठी तापावर औषध': ['Paracetamol syrup 250', 'Paracetamol drops'],
        'పిల్లలకు జ్వరానికి మందు': ['Paracetamol syrup 250', 'Paracetamol drops'],
        'குழந்தைக்கு காய்ச்சல்': ['Paracetamol drops', 'Paracetamol syrup 250'],
        'ಮಕ್ಕಳಿಗೆ ಕೆಮ್ಮಿನ ಔಷಧ': ['Herbal cough syrup'],
      });
    });

    test('every word from home shows what is for it, and nothing else', () {
      for (final MapEntry(key: said, value: meant) in sayings.entries) {
        final hits = searchProducts(all, said);
        // Nothing here is for a stomach ache, and a painkiller can make it worse.
        expect(hits.isEmpty, meant.first.join(' ') == 'stomach ache', reason: said);
        for (final p in hits) {
          final label = comparable('${p.name} ${p.salt} ${p.form.label} ${p.uses.join(' ')}');
          // One or several, "periods" and "period pain".
          bool says(String word) =>
              RegExp('\\b${word.replaceFirst(RegExp(r's$'), '')}').hasMatch(label);
          // "Teeth pain" finds "Teething pain" by itself.
          expect(
            [...meant, said.split(' ')].any((words) => words.every(says)),
            isTrue,
            reason: '"$said" found ${p.name}',
          );
        }
      }
      for (final MapEntry(key: young, value: years) in youngAt.entries) {
        expect(found('$young fever'), found(years > 1 ? 'child fever' : 'baby fever'));
      }
      for (final word in fillers) {
        expect(found('$word fever'), found('fever'), reason: word);
      }
    });

    test('for what cannot wait there is a number and no list of medicines', () {
      for (final (words, number) in [(urgent, '112'), (despair, '14416')]) {
        for (final said in words.expand((some) => some.split('|'))) {
          final typed = said.replaceAll('~', '');
          expect(helpFor(typed)?.number, number, reason: typed);
          expect(helpFor('$typed!')?.number, number, reason: typed);
          expect(found(typed), isEmpty, reason: typed);
        }
      }
    });
  });

  test('the shop can say what else a product is called', () {
    final shelf = [
      item('Nilgiri plain 650', salt: 'Paracetamol').copyWith(alsoKnownAs: ['Kaapi tablet']),
      item('Kaapi mug'),
    ];
    expect(
      [for (final p in searchProducts(shelf, 'kaapi')) p.id],
      ['Kaapi mug', 'Nilgiri plain 650'],
    );
    expect(whyThese('kaapi tablet', [shelf.first]), isNull);
  });

  test('what cannot wait for a pharmacy is recognised, and nothing else', () {
    for (final said in [
      'chest pain', "can't breathe", 'CANNOT BREATHE', 'took poison', 'snake bite', 'snakebite', //
      'sleeping tablet overdose', 'seene me dard', 'सीने में दर्द', 'ಎದೆ ನೋವು', 'நெஞ்சு வலி',
      // However it is spaced, and with the endings that some languages have.
      'chestpain', 'pain in my chest', 'heart-attack', 'साँप ने काटा', 'साँस नहीं आ रही', //
      'ಹಾವು ಕಚ್ಚಿತು', 'ಎದೆನೋವಿಗೆ', 'நெஞ்சு வலிக்குது', 'గుండెపోటుకు', 'ഹൃദയാഘാതത്തിന്',
    ]) {
      expect(helpFor(said)?.number, '112', reason: said);
    }
    for (final said in [
      'pain',
      'chest cold',
      'poisonous',
      'heartburn',
      'keystroke',
      'tooth pain',
      // Two words that only spell "visham", which is poison, when they are read as one.
      'vi sham',
      // "Subject", which begins like "poison".
      for (final subject in ['विषय', 'ವಿಷಯ', 'விஷயம்', 'విషయం', 'വിഷയം', 'বিষয়']) subject,
    ]) {
      expect(helpFor(said), isNull, reason: said);
    }
  });

  test('the words that were looked for are known, for showing them', () {
    expect(wordsLookedFor('bukhar tablet'), ['bukhar', 'fever']);
    expect(wordsLookedFor('Dolo 650'), ['dolo', 'paracetamol', '650']);
    expect(wordsLookedFor('pampers'), ['pampers', 'diaper', 'pants']);
    expect(wordsLookedFor('fever for my son'), ['fever', 'children', 'babies']);
    expect(wordsLookedFor('medicine for my'), isEmpty);
    expect(wordsLookedFor('q ' * 5000).length, 1);
  });

  group('the list of names', () {
    test('has every brand once, with ingredients that the allergy check knows as well', () {
      expect(knownBrands.length, greaterThan(150));
      for (final MapEntry(key: name, value: brand) in knownBrands.entries) {
        expect(name, matches(RegExp(r'^[a-z0-9]{3,}$')));
        // Either what is in it or what it says on the shelf, never both.
        expect(brand.has.isEmpty, brand.like.isNotEmpty, reason: name);
        final parts = brand.has.isEmpty ? 0 : brand.has.split(' + ').length;
        expect(kindOf(brand.has), hasLength(parts), reason: name);
        expect(name, comparable(brand.name).replaceAll(RegExp('[ -]'), ''));
      }
    });

    test('does not give one word two meanings', () {
      final words = [...sayings.keys, ...fillers, ...softWords, ...youngAt.keys];
      expect(words.toSet(), hasLength(words.length));
      expect(knownBrands.keys.where(words.contains), isEmpty);
      for (final said in sayings.keys) {
        expect(said.split(' ').length, lessThanOrEqualTo(longestName), reason: said);
      }
    });

    test('does not leave out what turns a search around', () {
      for (final word in [
        // Not, less, stopped, do not want, and to cause.
        'nahi', 'नहीं', 'नाही', 'illa', 'ಇಲ್ಲ', 'இல்லை', 'ledu', 'లేదు', 'ഇല്ല', 'না', //
        'kam', 'कम', 'ಕಡಿಮೆ', 'குறைவு', 'తక్కువ', 'কম', 'band', 'बंद', //
        'vendam', 'venam', 'வேண்டாம்', 'വേണ്ട', 'ಬೇಡ', 'వద్దు', 'karne', 'करने', 'hone', 'होने',
      ]) {
        expect(fillers, isNot(contains(comparable(word))), reason: word);
      }
    });

    test('is compared the way it is typed', () {
      for (final word in asTyped) {
        expect(comparable(word), word);
      }
    });
  });
}
