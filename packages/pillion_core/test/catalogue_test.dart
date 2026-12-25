import 'dart:convert';
import 'dart:math';

import 'package:pillion_core/pillion_core.dart';
import 'package:pillion_core/src/seed/catalogue.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Products that the demo's orders, baskets and prescriptions ask for by id.
const usedElsewhere = {
  'paracetamol-650',
  'ibuprofen-400',
  'cetirizine-10',
  'amlodipine-5',
  'telmisartan-40',
  'metformin-500',
  'glimepiride-1',
  'atorvastatin-10',
  'levothyroxine-50',
  'vitamin-d3-60k',
  'ors-orange',
  'amoxicillin-500',
  'azithromycin-500',
  'pantoprazole-40',
  'salbutamol-inhaler',
  'cough-syrup-100',
  'antacid-gel-170',
  'vitamin-c-500',
  'multivitamin-30',
  'bandage-roll',
  'antiseptic-liquid-100',
  'digital-thermometer',
  'glucometer-strips-50',
  'bp-monitor',
  'baby-wipes-72',
  'clotrimazole-cream-15',
  'moisturiser-lotion-200',
  'eye-drops-10',
  'nasal-spray-10',
  'zinc-20',
};

/// Artwork the app can draw.
const categoryArt = {
  'tablet',
  'capsule',
  'syrup',
  'cream',
  'drops',
  'inhaler',
  'sachet',
  'spray',
  'device',
  'care',
  'baby',
  'heart',
  'stomach',
  'shield',
  'leaf',
  'firstaid',
};
const promoArt = {'scooter', 'prescription', 'capsule', 'vitamins', 'device', 'heart'};

/// Days the demo might start on. Month ends and leap days are where date sums go wrong.
final moments = [
  DateTime(2026, 12, 24, 19),
  DateTime(2026, 10, 31, 0, 1),
  DateTime(2027, 1, 31, 23, 59),
  DateTime(2028, 2, 29, 12),
];

/// Where a colour sits on the colour wheel, in degrees.
double hue(int color) {
  final [r, g, b] = [
    for (final shift in const [16, 8, 0]) color >> shift & 0xFF,
  ];
  final top = max(r, max(g, b));
  final spread = top - min(r, min(g, b));
  final sixth = switch (top) {
    _ when top == r => (g - b) / spread % 6,
    _ when top == g => (b - r) / spread + 2,
    _ => (r - g) / spread + 4,
  };
  return sixth * 60;
}

/// WCAG contrast between two opaque colours.
double contrast(int a, int b) {
  double light(int color) {
    double channel(int shift) {
      final v = (color >> shift & 0xFF) / 255;
      return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0) + 0.05;
  }

  final x = light(a), y = light(b);
  return max(x, y) / min(x, y);
}

void main() {
  final now = moments.first;
  final categories = demoCategories();
  final products = demoProducts(now);
  final coupons = demoCoupons(now);
  final promos = demoPromos();

  Product byId(String id) => products.firstWhere((p) => p.id == id);
  Set<String> idsWhere(bool Function(Product) test) => {
    for (final p in products)
      if (test(p)) p.id,
  };
  // Cosmetics such as sunscreen come in tubes too, but are taxed at 18 percent.
  bool isMedicine(Product p) =>
      p.form != DosageForm.care && p.form != DosageForm.device && p.gstPercent < 18;

  group('range', () {
    test('ids are unique, readable and include the ones used elsewhere', () {
      final ids = [for (final p in products) p.id];
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.toSet(), containsAll(usedElsewhere));
      for (final id in [...ids, for (final c in categories) c.id]) {
        expect(id, matches(RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$')));
      }
    });

    test('is what a small pharmacy stocks, on well filled shelves', () {
      expect(products.length, inInclusiveRange(70, 80));
      expect(categories.length, inInclusiveRange(10, 12));
      expect({for (final p in products) p.form}, DosageForm.values.toSet());
      expect({for (final p in products) p.categoryId}, {for (final c in categories) c.id});
      for (final c in categories) {
        expect(
          products.where((p) => p.categoryId == c.id).length,
          greaterThanOrEqualTo(4),
          reason: c.id,
        );
      }
      expect({for (final p in products) p.maker}.length, inInclusiveRange(6, 8));
    });

    test('some products are featured and some are new', () {
      final featured = products.where((p) => p.featured);
      expect(featured.length, inInclusiveRange(8, 12));
      expect(featured.where((p) => p.needsRx || p.stockOn(now) <= p.lowAt), isEmpty);

      final lately = now.subtract(const Duration(days: 14));
      expect(products.where((p) => p.createdAt.isAfter(lately)).length, inInclusiveRange(2, 5));
      expect(products.where((p) => !p.createdAt.isBefore(now)), isEmpty);
      // Ratings are worked out from reviews, never typed in.
      expect(products.where((p) => p.rating != 0 || p.ratingCount != 0), isEmpty);
      expect(products.where((p) => p.sold <= 0), isEmpty);
    });

    test('people find things by the words they use', () {
      List<String> find(String query) => [for (final p in searchProducts(products, query)) p.id];
      expect(find('paracetamol').first, 'paracetamol-650');
      expect(find('bp'), containsAll(['bp-monitor', 'amlodipine-5', 'telmisartan-40']));
      expect(find('sugar'), containsAll(['metformin-500', 'glucometer-strips-50']));
      expect(find('acidity'), containsAll(['antacid-gel-170', 'pantoprazole-40']));
      expect(find('loose motions'), contains('ors-orange'));
      expect(find('moisturizer'), contains('moisturiser-lotion-200'));
      expect(find('vitamin d3 60000'), ['vitamin-d3-60k']);
      expect(find(byId('zinc-20').barcode!), ['zinc-20']);
    });
  });

  group('packs', () {
    test('cost no more than the printed price, with sensible discounts', () {
      for (final p in products) {
        expect(p.price.isPositive, isTrue, reason: p.id);
        expect(p.price <= p.mrp, isTrue, reason: p.id);
        expect((p.mrp.minor - p.price.minor) / p.mrp.minor, lessThanOrEqualTo(0.3), reason: p.id);
        expect(p.maxPerOrder, greaterThan(0), reason: p.id);
      }
    });

    test('cost no more than the government allows', () {
      // The ceiling in paise for one tablet, ml, gram or puff, and how many are in a pack. From
      // the price order S.O. 1575(E) of 25 March 2026. GST comes on top.
      const ceilings = {
        'paracetamol-650': (205, 15),
        'ibuprofen-400': (123, 15),
        'paracetamol-syrup-60': (68, 60),
        'nasal-spray-10': (524, 10),
        'ors-orange': (102, 21),
        'ondansetron-4': (526, 10),
        'isabgol-husk-100': (97, 100),
        'metformin-500': (207, 15),
        'glimepiride-1': (378, 15),
        'insulin-30-70': (1740, 10),
        'levothyroxine-50': (106, 15),
        'amlodipine-5': (256, 15),
        'telmisartan-40': (692, 15),
        'atorvastatin-10': (509, 15),
        'aspirin-75': (36, 14),
        'metoprolol-25': (435, 15),
        'cetirizine-10': (192, 10),
        'salbutamol-inhaler': (50, 200),
        'budesonide-inhaler': (208, 200),
        'amoxicillin-500': (754, 10),
        'azithromycin-500': (2414, 5),
        'amoxicillin-clavulanate-625': (1874, 10),
        'cefixime-200': (1001, 10),
        'clotrimazole-cream-15': (307, 15),
        'calamine-lotion-100': (98, 100),
        'eye-drops-10': (1259, 10),
        'vitamin-d3-60k': (3152, 4),
        'vitamin-c-500': (158, 15),
        'zinc-20': (349, 10),
      };
      ceilings.forEach((id, ceiling) {
        final (paise, units) = ceiling;
        final sold = products.where((p) => p.id == id || p.id.startsWith('$id-'));
        expect(sold, isNotEmpty, reason: id);
        for (final p in sold) {
          final most = paise * units * (100 + p.gstPercent);
          expect(p.mrp.minor * 100, lessThanOrEqualTo(most), reason: p.id);
        }
      });
    });

    test('never add up to a dangerous amount in one order', () {
      // Paracetamol in mg per pack. An adult may take 4 g a day at most, so this is 5 days.
      const inOnePack = {
        'paracetamol-650': 15 * 650,
        'paracetamol-syrup-60': 60 * 50,
        'paracetamol-drops-15': 15 * 100,
        'cold-relief-tablets-10': 10 * 500,
      };
      final sold = products.where((p) => ingredientsOf(p).contains('paracetamol'));
      expect(sold.length, greaterThanOrEqualTo(inOnePack.length));
      for (final p in sold) {
        final mg = inOnePack.entries.singleWhere((e) => p.id.startsWith(e.key)).value;
        expect(mg * p.maxPerOrder, lessThanOrEqualTo(5 * 4000), reason: p.id);
      }
      // The usual course is one capsule a week for 8 weeks, and a strip has 4.
      expect(byId('vitamin-d3-60k').maxPerOrder * 4, lessThanOrEqualTo(8));
    });

    test('carry unique barcodes that scan', () {
      final codes = [for (final p in products) p.barcode!];
      expect(codes.toSet(), hasLength(products.length));
      for (final code in codes) {
        expect(code, matches(RegExp(r'^890\d{10}$')));
        var sum = 0;
        for (final (i, digit) in code.split('').indexed) {
          sum += int.parse(digit) * (i.isEven ? 1 : 3);
        }
        expect(sum % 10, 0, reason: code);
      }
    });

    test('are taxed at the GST rates in force since September 2025', () {
      expect(idsWhere((p) => p.gstPercent == 0), {'sanitary-pads-xl-14'});
      expect(idsWhere((p) => p.gstPercent == 18), {
        'baby-wipes-72',
        'moisturiser-lotion-200',
        'sunscreen-spf50-50',
      });
      expect({for (final p in products) p.gstPercent}, {0, 5, 18});
    });

    test('come in colours that stand out on white and on a dark screen', () {
      expect({for (final p in products) (p.colorA, p.colorB)}.length, greaterThanOrEqualTo(12));
      for (final p in products) {
        expect(p.colorA >> 24, 0xFF, reason: p.id);
        expect(p.colorB >> 24, 0xFF, reason: p.id);
        expect(contrast(p.colorA, 0xFFFFFFFF), greaterThan(2.5), reason: p.id);
        expect(contrast(p.colorA, 0xFF101A16), greaterThan(1.9), reason: p.id);
        expect(contrast(p.colorA, p.colorB), greaterThan(2), reason: p.id);
      }
    });

    test('do not look alike where they could be mixed up', () {
      final seen = <(DosageForm, String, int, int), String>{};
      for (final p in products) {
        // There are too many tablets for that, so they only have to differ on one shelf.
        final shelf = p.form == DosageForm.tablet ? p.categoryId : '';
        final twin = seen[(p.form, shelf, p.colorA, p.colorB)];
        expect(twin, isNull, reason: '${p.id} looks like $twin');
        seen[(p.form, shelf, p.colorA, p.colorB)] = p.id;
      }
    });
  });

  group('categories', () {
    test('have artwork on a light tint of their own', () {
      expect({for (final c in categories) c.name.toLowerCase()}, hasLength(categories.length));
      expect({for (final c in categories) c.tint}, hasLength(categories.length));
      expect({for (final c in categories) c.sort}, hasLength(categories.length));
      for (final c in categories) {
        expect(categoryArt, contains(c.art), reason: c.id);
        expect(c.tint >> 24, 0xFF, reason: c.id);
        expect(contrast(c.tint, 0xFFFFFFFF), inInclusiveRange(1.08, 1.4), reason: c.id);
      }
    });

    test('are told apart by hue', () {
      final hues = [for (final c in categories) hue(c.tint)]..sort();
      for (final (i, h) in hues.indexed) {
        final next = i + 1 < hues.length ? hues[i + 1] : hues.first + 360;
        expect(next - h, greaterThan(14), reason: '$h and ${next % 360}');
      }
    });
  });

  group('substitutes', () {
    final pairs = [
      for (final a in products)
        for (final b in products)
          if (a.isSubstituteFor(b)) (a, b),
    ];

    test('are the same medicine from another maker at another price', () {
      expect({for (final (a, _) in pairs) a.salt}.length, greaterThanOrEqualTo(8));
      for (final (a, b) in pairs) {
        expect(a.maker, isNot(b.maker), reason: a.id);
        expect(a.price, isNot(b.price), reason: a.id);
        // With another pack size, the lower price might not be the better one.
        expect(a.pack, b.pack, reason: a.id);
        expect(a.name, b.name, reason: a.id);
        expect(a.needsRx, b.needsRx, reason: a.id);
        expect(a.categoryId, b.categoryId, reason: a.id);
      }
    });

    test('save money on the medicines people take every month', () {
      for (final id in [
        'paracetamol-650',
        'amlodipine-5',
        'telmisartan-40',
        'atorvastatin-10',
        'metformin-500',
        'pantoprazole-40',
        'calcium-d3-500',
      ]) {
        final cheaper = pairs.where(
          (pair) => pair.$2.id == id && pair.$1.price < pair.$2.price && pair.$1.stockOn(now) > 0,
        );
        expect(cheaper, isNotEmpty, reason: id);
      }
    });
  });

  group('stock', () {
    test('gives the shopkeeper something to do whenever the demo starts', () {
      for (final at in moments) {
        final shelf = demoProducts(at);
        Set<String> ids(bool Function(Product) test) => {
          for (final p in shelf)
            if (test(p)) p.id,
        };
        final out = ids((p) => p.stockOn(at) == 0);
        final low = ids((p) => p.stockOn(at) > 0 && p.stockOn(at) <= p.lowAt);
        final expiring = ids((p) => p.batches.any((b) => b.expiresWithin(at, 60)));
        final expired = ids((p) => p.batches.any((b) => b.expiredOn(at)));

        expect(out, hasLength(2), reason: '$at');
        expect(low, hasLength(4), reason: '$at');
        expect(expiring, hasLength(4), reason: '$at');
        expect(expired, hasLength(1), reason: '$at');
        expect({...out, ...low, ...expiring, ...expired}, hasLength(11), reason: '$at');
        // The demo's own orders sell these, so they must not run out.
        expect(usedElsewhere.intersection({...out, ...low, ...expired}), isEmpty);
      }
    });

    test('never counts an expired batch', () {
      final gel = products.singleWhere((p) => p.batches.any((b) => b.expiredOn(now)));
      final good = gel.batches.where((b) => !b.expiredOn(now));
      expect(gel.batches.length, greaterThan(good.length));
      expect(gel.stockOn(now), good.single.qty);
      expect(gel.stockOn(now), greaterThan(gel.lowAt));
    });

    test('comes in batches like the ones printed on packs', () {
      for (final at in moments) {
        final numbers = <String>{};
        for (final p in demoProducts(at)) {
          if (p.stockOn(at) > 0) expect(p.batches.length, inInclusiveRange(1, 3), reason: p.id);
          for (final b in p.batches) {
            expect(b.batchNo, matches(RegExp(r'^[A-Z]{3}\d{4}$')));
            expect(numbers.add(b.batchNo), isTrue, reason: 'batch ${b.batchNo} is there twice');
            expect(b.qty, greaterThan(0), reason: p.id);
            if (b.expiredOn(at) || b.expiresWithin(at, 60)) continue;
            final months = (b.expiry.year - at.year) * 12 + b.expiry.month - at.month;
            expect(months, inInclusiveRange(8, 30), reason: p.id);
          }
        }
      }
    });
  });

  group('medicines', () {
    test('need a prescription where Indian rules ask for one', () {
      expect(
        {
          for (final p in products)
            if (p.needsRx) p.salt,
        },
        {
          'Ibuprofen',
          'Ambroxol',
          'Pantoprazole',
          'Ondansetron',
          'Metformin',
          'Glimepiride',
          'Human insulin',
          'Levothyroxine',
          'Amlodipine',
          'Telmisartan',
          'Atorvastatin',
          'Aspirin',
          'Metoprolol succinate',
          'Cetirizine',
          'Montelukast and levocetirizine',
          'Salbutamol',
          'Budesonide',
          'Amoxicillin',
          'Azithromycin',
          'Amoxicillin and clavulanic acid',
          'Cefixime',
        },
      );
    });

    test('are on the list the law puts them on, and in the fridge if they need it', () {
      List<String> on(Schedule list) => [
        for (final p in products)
          if (p.schedule == list) p.id,
      ];
      expect(on(Schedule.h1), ['cefixime-200']);
      expect(on(Schedule.x), isEmpty);
      final cold = [
        for (final p in products)
          if (p.cold) p.id,
      ];
      expect(cold, ['insulin-30-70']);
      for (final p in products) {
        expect(p.cold, p.storage.contains('2 to 8°C'), reason: p.id);
      }
    });

    test('that people misuse are not on sale, and no real brand is named', () {
      final unwanted = RegExp(
        r'\b(codeine|tramadol|tapentadol|morphine|fentanyl|buprenorphine|oxycodone|pentazocine|'
        r'pregabalin|gabapentin|zolpidem|\w+azepam|\w+azolam|etizolam|phenobarbit\w+|ketamine|'
        r'dextromethorphan|diphenoxylate|ephedrine|pseudoephedrine|promethazine|'
        r'mifepristone|misoprostol|clomiphene|letrozole|'
        r'dolo|crocin|calpol|combiflam|brufen|disprin|ecosprin|glycomet|thyronorm|eltroxin|'
        r'asthalin|budecort|cetzine|benadryl|vicks|strepsils|otrivin|electral|digene|gelusil|'
        r'shelcal|becosules|limcee|savlon|dettol|betadine|volini|moov|augmentin|azithral|pampers)\b',
        caseSensitive: false,
      );
      for (final p in products) {
        expect(jsonEncode(p.toJson()), isNot(matches(unwanted)), reason: p.id);
      }
    });

    test('come with the warnings a pharmacist would insist on', () {
      const wanted = {
        'paracetamol-650': ['your liver', 'also contain paracetamol', 'alcohol', 'under 12'],
        'paracetamol-syrup-60': [
          'more than one strength',
          'liver',
          'contains paracetamol',
          'baby under 3 months',
        ],
        'paracetamol-drops-15': ['stronger than the syrup', 'liver'],
        'cold-relief-tablets-10': [
          'contains paracetamol',
          'sleepy',
          'children under 12',
          'depression',
        ],
        'ibuprofen-400': ['ulcer', 'kidney', '20 weeks', 'dengue', 'aspirin', 'blood thinner'],
        'diclofenac-gel-30': ['aspirin or ibuprofen', 'under 14', 'pregnancy'],
        'pain-relief-spray-55': ['flammable', 'allergic to aspirin', 'blood thinner', 'under 12'],
        'aspirin-75': ['do not stop', 'dengue', 'children under 16', 'bleeding'],
        'cough-syrup-100': ['under 1 year', 'diabetes'],
        'ambroxol-syrup-100': ['under 2', 'rash'],
        'nasal-spray-10': ['5 days in a row', 'over 12', 'depression or another decongestant'],
        'antacid-gel-170': ['kidney', 'thyroid tablet'],
        'probiotic-capsules-10': ['immune system', 'central line'],
        'cetirizine-10': ['sleepy', 'drive', 'alcohol', 'itch badly'],
        'montelukast-levocetirizine': ['mood', 'harming yourself', 'asthma attack'],
        'salbutamol-inhaler': ['emergency help', 'preventer'],
        'budesonide-inhaler': ['sudden attack', 'do not stop'],
        'metformin-500': ['kidney', 'contrast', 'drinking'],
        'glimepiride-1': ['low blood sugar', 'skip meals'],
        'insulin-30-70': ['u-40', 'low blood sugar', 'frozen', 'never share'],
        'levothyroxine-50': ['do not stop', 'calcium, iron or antacids', 'lose weight'],
        'amlodipine-5': ['do not stop suddenly'],
        'telmisartan-40': ['do not stop suddenly', 'pregnancy', 'potassium'],
        'metoprolol-25': ['never stop it suddenly', 'asthma'],
        'atorvastatin-10': ['muscle pain', 'pregnant'],
        'amoxicillin-500': ['allergic to penicillin', 'leftover'],
        'amoxicillin-clavulanate-625': ['allergic to penicillin', 'jaundice'],
        'azithromycin-500': ['heart rhythm', 'colds or flu'],
        'cefixime-200': ['penicillin', 'leftover'],
        'eye-drops-10': ['1 month after opening'],
        'vitamin-d3-60k': ['never take it every day', 'kidney', 'not for children', 'pregnancy'],
        'calcium-d3-500': ['thyroid tablet', 'kidney'],
        'multivitamin-30': ['away from children', 'thyroid tablet'],
        'iron-folic-acid': ['away from children', 'overdose', 'thyroid tablet'],
        'ors-orange': ['exactly the amount of water', 'blood in the stool'],
        'zinc-20': ['ors'],
        'antiseptic-liquid-100': ['without water', 'swallow'],
        // People with long-term lung disease often live with less oxygen than others.
        'pulse-oximeter': ['94%', 'unless your doctor set a lower level'],
      };
      wanted.forEach((id, phrases) {
        final said = byId(id).warnings.join(' ').toLowerCase();
        for (final phrase in phrases) {
          expect(said, contains(phrase), reason: id);
        }
      });
      for (final p in products.where((p) => p.categoryId == 'antibiotics')) {
        expect(p.howToUse.toLowerCase(), contains('finish the'), reason: p.id);
      }
    });

    test('promise no more than their labels and the evidence do', () {
      const tooMuch = {
        'metformin-500': 'insulin resistance',
        'montelukast-levocetirizine': 'allergy with mild asthma',
        'probiotic-capsules-10': 'gut balance',
        'vitamin-c-500': 'immunity',
        'eye-drops-10': 'eye strain',
        // Phenylephrine does very little for a blocked nose when it is swallowed.
        'cold-relief-tablets-10': 'blocked',
      };
      tooMuch.forEach((id, claim) {
        final p = byId(id);
        expect([p.about, ...p.uses].join(' ').toLowerCase(), isNot(contains(claim)), reason: id);
      });
    });

    test('are stored as their own labels ask', () {
      const wanted = {
        'insulin-30-70': ['2 to 8°C', 'never freeze'],
        'levothyroxine-50': ['below 25°C', 'in the strip'],
        'telmisartan-40': ['in the strip'],
        'amoxicillin-clavulanate-625': ['below 25°C', 'dry', 'in the strip'],
        'probiotic-capsules-10': ['below 25°C', 'dry'],
        'eye-drops-10': ['below 25°C'],
        'paracetamol-syrup-60': ['Do not freeze'],
        'paracetamol-drops-15': ['Do not freeze'],
        'salbutamol-inhaler': ['Do not pierce or burn'],
        'budesonide-inhaler': ['Do not pierce or burn'],
        'pain-relief-spray-55': ['Do not pierce or burn'],
      };
      wanted.forEach((id, phrases) {
        for (final p in products.where((p) => p.id == id || p.id.startsWith('$id-'))) {
          for (final phrase in phrases) {
            expect(p.storage, contains(phrase), reason: p.id);
          }
        }
      });
    });

    test('leave the dose to the label, the pharmacist or the doctor', () {
      final dose = RegExp(
        r'\b(\d+|one|two|three|half) (mg|mcg|ml|iu|units?|tablets?|capsules?|puffs?|drops?|'
        r'sprays?|sachets?|spoons?|times)\b|\b(once|twice|thrice)\b|\bevery \d',
        caseSensitive: false,
      );
      for (final p in products.where(isMedicine)) {
        expect(p.howToUse, matches(RegExp('label|pharmacist|doctor|dropper')), reason: p.id);
        expect(p.howToUse, isNot(matches(dose)), reason: p.id);
        expect(p.sideEffects, isNotEmpty, reason: p.id);
      }
    });

    test('name their ingredients so that the basket check can read them', () {
      for (final p in products.where(isMedicine)) {
        expect(ingredientsOf(p), isNotEmpty, reason: p.id);
        for (final ingredient in ingredientsOf(p)) {
          expect(ingredient, matches(RegExp(r'^[a-z][a-zA-Z0-9 ]+$')), reason: p.id);
        }
      }
      List<Set<String>> notes(List<String> ids, [List<Patient> patients = const []]) => [
        for (final n in safetyNotes(ids.map(byId), patients: patients)) n.productIds.toSet(),
      ];
      expect(notes(['paracetamol-650', 'cold-relief-tablets-10', 'ors-orange']), [
        {'paracetamol-650', 'cold-relief-tablets-10'},
      ]);
      expect(notes(['vitamin-d3-60k', 'calcium-d3-500-vellaroy']), hasLength(1));
      expect(notes(['paracetamol-650', 'cetirizine-10', 'vitamin-c-500', 'zinc-20']), isEmpty);
      const mother = Patient(
        id: 'pat',
        name: 'Lakshmi Rao',
        relation: 'Mother',
        allergies: ['Penicillin'],
      );
      expect(
        notes(['amoxicillin-clavulanate-625', 'azithromycin-500', 'metformin-500'], [mother]),
        [
          {'amoxicillin-clavulanate-625'},
        ],
      );
    });
  });

  test('every text is filled in, fits its place and stays plain', () {
    final odd = RegExp(r'[µμ!—–"]|\s\s|^\s|\s$');
    for (final p in products) {
      void text(String value, int max, {int min = 1, bool sentences = false}) {
        final why = '${p.id}: $value';
        expect(value.length, inInclusiveRange(min, max), reason: why);
        expect(value, isNot(matches(odd)), reason: why);
        expect(value[0], value[0].toUpperCase(), reason: why);
        expect(value.endsWith('.'), sentences, reason: why);
      }

      text(p.name, 32);
      text(p.salt, 64);
      text(p.maker, 24);
      text(p.strength, 24);
      text(p.pack, 36);
      text(p.about, 200, min: 40, sentences: true);
      text(p.howToUse, 200, min: 40, sentences: true);
      text(p.storage, 120, sentences: true);
      expect(p.uses.length, inInclusiveRange(2, 4), reason: p.id);
      expect(p.sideEffects.length, lessThanOrEqualTo(4), reason: p.id);
      expect(p.warnings.length, inInclusiveRange(2, 5), reason: p.id);
      for (final t in [...p.uses, ...p.sideEffects]) {
        text(t, 48);
      }
      for (final t in p.warnings) {
        text(t, 90, min: 20, sentences: true);
      }
      for (final list in [p.uses, p.sideEffects, p.warnings]) {
        expect(list.toSet(), hasLength(list.length), reason: p.id);
      }
      expect('. '.allMatches(p.about).length, lessThan(3), reason: p.id);
    }
    for (final t in [
      for (final c in coupons) ...[c.title, c.details],
      for (final p in promos) ...[p.title, p.body, p.cta],
      for (final c in categories) c.name,
    ]) {
      expect(t, isNotEmpty);
      expect(t, isNot(matches(odd)));
    }
  });

  group('coupons', () {
    Coupon code(String code) => coupons.singleWhere((c) => c.code == code);
    Quote basket(Coupon coupon, num rupees, {bool firstOrder = false, int uses = 0}) => quote(
      shop: World(at: now).db.shop,
      items: [
        (product: byId('zinc-20').copyWith(price: Money.of(rupees), mrp: Money.of(rupees)), qty: 1),
      ],
      now: now,
      coupon: coupon,
      firstOrder: firstOrder,
      couponUses: uses,
    );

    test('cover every kind, and one of them is over', () {
      expect(coupons, hasLength(5));
      expect({for (final c in coupons) c.kind}, CouponKind.values.toSet());
      expect({for (final c in coupons) c.id}, hasLength(5));
      expect({for (final c in coupons) c.code}, hasLength(5));
      for (final at in moments) {
        final over = demoCoupons(at).where((c) => !c.liveOn(at));
        expect([for (final c in over) c.code], ['FESTIVE25'], reason: '$at');
        expect(over.single.endsAt.isBefore(at), isTrue);
      }
    });

    test('take off what their text promises', () {
      expect(basket(code('WELCOME20'), 200, firstOrder: true).bill.couponOff, Money.of(40));
      expect(basket(code('WELCOME20'), 900, firstOrder: true).bill.couponOff, Money.of(100));
      expect(basket(code('WELCOME20'), 900).couponProblem, isNotNull);
      expect(basket(code('SAVE50'), 499).bill.couponOff, Money.of(50));
      expect(basket(code('SAVE50'), 499, uses: 2).couponProblem, isNull);
      expect(basket(code('SAVE50'), 499, uses: 3).couponProblem, isNotNull);
      expect(basket(code('CARE15'), 300).bill.couponOff, Money.of(45));
      expect(basket(code('CARE15'), 900).bill.couponOff, Money.of(75));
      expect(basket(code('FREERIDE'), 149, uses: 50).bill.deliveryFee, Money.zero);
      expect(basket(code('FESTIVE25'), 900).couponProblem, isNotNull);
      for (final c in coupons) {
        expect(basket(c, c.minOrder.major - 1, firstOrder: true).couponProblem, isNotNull);
        expect(c.details, contains('${c.minOrder}'), reason: c.code);
        if (c.maxOff case final cap?) expect(c.details, contains('$cap'), reason: c.code);
      }
    });
  });

  test('banners lead somewhere, and never to a prescription medicine', () {
    expect(promos, hasLength(4));
    expect({for (final p in promos) p.id}, hasLength(4));
    expect({for (final p in promos) p.art}, hasLength(4));
    expect([for (final p in promos) p.sort], [1, 2, 3, 4]);
    for (final p in promos) {
      expect(promoArt, contains(p.art), reason: p.id);
      expect(p.title.length, lessThanOrEqualTo(32), reason: p.id);
      expect(p.body.length, lessThanOrEqualTo(80), reason: p.id);
      expect(p.cta.length, lessThanOrEqualTo(18), reason: p.id);
      // White text sits on the main colour.
      expect(contrast(p.colorA, 0xFFFFFFFF), greaterThan(4), reason: p.id);
      final [kind, to] = p.target.split(':');
      switch (kind) {
        case 'category':
          final shelf = products.where((i) => i.categoryId == to);
          expect(shelf, isNotEmpty);
          expect(shelf.where((i) => i.needsRx), isEmpty);
        case 'product':
          expect(byId(to).needsRx, isFalse);
          expect(byId(to).stockOn(now), greaterThan(byId(to).lowAt));
        case 'coupon':
          final coupon = coupons.singleWhere((c) => c.code == to);
          expect(coupon.liveOn(now.add(const Duration(days: 30))), isTrue, reason: 'ends too soon');
          expect(coupon.firstOrderOnly, isFalse, reason: 'most people have ordered before');
        case 'route':
          expect(Paths.allowed(Role.customer, to), isTrue);
        default:
          fail('Unknown target ${p.target}');
      }
    }
    // One is taken once a week and the other is for children with diarrhoea.
    final daily = promos.singleWhere((p) => p.art == 'vitamins').body;
    expect(daily, isNot(matches(RegExp('D3|zinc', caseSensitive: false))));
  });

  test('every record survives being saved and read back', () {
    void check<T extends Entity>(Iterable<T> rows, T Function(Json) read) {
      for (final row in rows) {
        final saved = jsonEncode(row.toJson());
        expect(jsonEncode(read(asJson(jsonDecode(saved))).toJson()), saved);
      }
    }

    check(categories, Category.fromJson);
    check(products, Product.fromJson);
    check(coupons, Coupon.fromJson);
    check(promos, Promo.fromJson);
  });

  test('the shop can edit every record and sell from the shelf', () async {
    final w = World(at: now);
    void fill(Col<Entity> col, Iterable<Entity> rows) {
      for (final row in rows) {
        w.db.put(col, row);
      }
    }

    fill(Col.categories, categories);
    fill(Col.products, products);
    fill(Col.coupons, coupons);
    fill(Col.promos, promos);

    for (final p in products) {
      expect((await w.as('shop1').saveProduct(p)).toJson(), p.toJson());
    }
    for (final c in categories) {
      await w.as('shop1').saveCategory(c);
    }
    for (final c in coupons) {
      await w.as('boss').saveCoupon(c);
    }
    for (final p in promos) {
      await w.as('boss').savePromo(p);
    }

    final placed = await w
        .as('cust')
        .placeOrder(w.draft({'multivitamin-30': 1, 'ors-orange': 4}, coupon: 'FREERIDE'));
    expect(placed.bill.subtotal, byId('multivitamin-30').price + byId('ors-orange').price * 4);
    expect(placed.bill.deliveryFee, Money.zero);
    expect(w.product('ors-orange').stockOn(now), byId('ors-orange').stockOn(now) - 4);
    await expectLater(
      w.as('cust').placeOrder(w.draft({'amlodipine-5': 1})),
      throwsA(isA<AppFault>().having((f) => f.code, 'code', 'needs-rx')),
    );
  });
}
