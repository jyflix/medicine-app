// What the demo pharmacy sells: its categories and products, the coupons, and the banners on the
// home page. Whoever adds a product finds the rules for it in the comment on [demoProducts].

import '../enums.dart';
import '../models/catalog.dart';
import '../money.dart';

/// The shelves of a neighbourhood pharmacy, most visited first.
///
/// The app paints each shelf's picture in the hue of its tint, so the hues are spread out.
List<Category> demoCategories() => const [
  Category(id: 'pain-fever', name: 'Pain & fever', art: 'tablet', tint: 0xFFFFDCD4, sort: 1),
  Category(id: 'cold-cough', name: 'Cold & cough', art: 'syrup', tint: 0xFFC6EEFE, sort: 2),
  Category(id: 'stomach', name: 'Stomach', art: 'stomach', tint: 0xFFFFEDBD, sort: 3),
  Category(id: 'diabetes', name: 'Diabetes & thyroid', art: 'drops', tint: 0xFFE0E4FF, sort: 4),
  Category(id: 'heart', name: 'Heart & blood pressure', art: 'heart', tint: 0xFFFFDBE1, sort: 5),
  Category(id: 'allergy', name: 'Allergy & asthma', art: 'inhaler', tint: 0xFFC6F1EC, sort: 6),
  Category(id: 'antibiotics', name: 'Antibiotics', art: 'capsule', tint: 0xFFEDE3FF, sort: 7),
  Category(id: 'skin', name: 'Skin & eyes', art: 'cream', tint: 0xFFFDDBEE, sort: 8),
  Category(id: 'vitamins', name: 'Vitamins', art: 'leaf', tint: 0xFFE1F1C5, sort: 9),
  Category(id: 'first-aid', name: 'First aid', art: 'firstaid', tint: 0xFFCBF1D9, sort: 10),
  Category(id: 'baby-mother', name: 'Baby & mother', art: 'baby', tint: 0xFFF6E0FD, sort: 11),
  Category(id: 'devices', name: 'Devices', art: 'device', tint: 0xFFD8E5F6, sort: 12),
];

/// What the pharmacy sells.
///
/// Medicines go by their generic names and every maker is invented. GST and prescription
/// status follow India in late 2026, and no printed price is above the government's ceiling of
/// April 2026. The advice is general: it sends people to the label, a pharmacist or a doctor,
/// and never gives a personal dose.
///
/// Dates count from [now]. Whenever the demo starts, four batches are close to their expiry
/// date, one has just passed it, four products run low and two are sold out. Ratings start
/// at zero because they come from reviews.
List<Product> demoProducts(DateTime now) => [
  ..._painAndFever(_Shelf('pain-fever', now)),
  ..._coldAndCough(_Shelf('cold-cough', now)),
  ..._stomach(_Shelf('stomach', now)),
  ..._diabetesAndThyroid(_Shelf('diabetes', now)),
  ..._heart(_Shelf('heart', now)),
  ..._allergyAndAsthma(_Shelf('allergy', now)),
  ..._antibiotics(_Shelf('antibiotics', now)),
  ..._skinAndEyes(_Shelf('skin', now)),
  ..._vitamins(_Shelf('vitamins', now)),
  ..._firstAid(_Shelf('first-aid', now)),
  ..._babyAndMother(_Shelf('baby-mother', now)),
  ..._devices(_Shelf('devices', now)),
];

/// The coupons of the pharmacy. Like the products, they go by the day of [now]: one ends in three
/// days, and one has been over for a while.
List<Coupon> demoCoupons(DateTime now) {
  DateTime starts(int daysAgo) => DateTime(now.year, now.month, now.day - daysAgo);
  // Offers run through the last evening, so the date on the card is a day they still work.
  DateTime ends(int inDays) => DateTime(now.year, now.month, now.day + inDays, 23, 59);
  return [
    Coupon(
      id: 'cpn_welcome',
      code: 'WELCOME20',
      title: 'Welcome offer',
      details: '20% off your first order of ${Money.of(199)} or more, up to ${Money.of(100)}.',
      kind: CouponKind.percent,
      value: 20,
      maxOff: Money.of(100),
      minOrder: Money.of(199),
      startsAt: starts(50),
      endsAt: ends(180),
      firstOrderOnly: true,
    ),
    Coupon(
      id: 'cpn_save50',
      code: 'SAVE50',
      title: '${Money.of(50)} off a bigger basket',
      details: 'On orders of ${Money.of(499)} or more. You can use it 3 times.',
      kind: CouponKind.flat,
      value: Money.of(50).minor,
      minOrder: Money.of(499),
      startsAt: starts(43),
      endsAt: ends(45),
      perUser: 3,
    ),
    Coupon(
      id: 'cpn_freeride',
      code: 'FREERIDE',
      title: 'Delivery on us',
      details: 'Free delivery on orders of ${Money.of(149)} or more, as often as you like.',
      kind: CouponKind.freeDelivery,
      minOrder: Money.of(149),
      startsAt: starts(30),
      endsAt: ends(60),
      perUser: 0,
    ),
    Coupon(
      id: 'cpn_care15',
      code: 'CARE15',
      title: 'Monthly care offer',
      details: '15% off orders of ${Money.of(299)} or more, up to ${Money.of(75)}. Use it twice.',
      kind: CouponKind.percent,
      value: 15,
      maxOff: Money.of(75),
      minOrder: Money.of(299),
      startsAt: starts(21),
      endsAt: ends(3),
      perUser: 2,
    ),
    Coupon(
      id: 'cpn_festive25',
      code: 'FESTIVE25',
      title: 'Festive offer',
      details: '25% off orders of ${Money.of(399)} or more, up to ${Money.of(120)}.',
      kind: CouponKind.percent,
      value: 25,
      maxOff: Money.of(120),
      minOrder: Money.of(399),
      startsAt: starts(40),
      endsAt: ends(-12),
    ),
  ];
}

/// Cards for the home carousel. They lead only to things sold without a prescription, because
/// prescription medicines may not be advertised to the public.
List<Promo> demoPromos() => [
  Promo(
    id: 'prm_delivery',
    title: 'Delivery is on us',
    body: 'On orders of ${Money.of(149)} or more. We take it off for you.',
    cta: 'See the offer',
    target: 'coupon:FREERIDE',
    art: 'scooter',
    colorA: 0xFF087F5B,
    colorB: 0xFFFFD45E,
    sort: 1,
  ),
  const Promo(
    id: 'prm_vitamins',
    title: 'Vitamins for every day',
    body: 'Vitamin C, B complex, calcium and a daily multivitamin, all on one shelf.',
    cta: 'Browse vitamins',
    target: 'category:vitamins',
    art: 'vitamins',
    colorA: 0xFFD4570F,
    colorB: 0xFFFFDB70,
    sort: 2,
  ),
  const Promo(
    id: 'prm_pressure',
    title: 'Check your pressure at home',
    body: 'An automatic monitor with big numbers that are easy to read.',
    cta: 'See the monitor',
    target: 'product:bp-monitor',
    art: 'device',
    colorA: 0xFF8A2C73,
    colorB: 0xFFFFB3D3,
    sort: 3,
  ),
];

const _kolvanta = 'Kolvanta Pharma';
const _suryanil = 'Suryanil Remedies';
const _quillbark = 'Quillbark Labs';
const _vellaroy = 'Vellaroy Healthcare';
const _brindaro = 'Brindaro Lifesciences';
const _merrowyn = 'Merrowyn Care';
const _ostrelle = 'Ostrelle Devices';

/// Two-tone pack colours, main colour first.
///
/// They follow habits people already know from the pharmacy counter: blue for a reliever
/// inhaler and brown for a preventer, brown for 30/70 insulin, pink for antacid and calamine,
/// red and yellow for an antibiotic capsule, blue paper around cotton wool.
///
/// Look-alike packs cause mix-ups. Tablets share looks only across shelves, and nothing else
/// of the same form shares one at all.
typedef _Look = (int, int);

const _Look _leaf = (0xFF0B8A5B, 0xFFFFD45E);
const _Look _cobalt = (0xFF2358D6, 0xFFFFA552);
const _Look _coral = (0xFFE5484D, 0xFFFFC9A8);
const _Look _tangerine = (0xFFF0691B, 0xFFFFDB70);
const _Look _honey = (0xFFDB9000, 0xFFFFE99A);
const _Look _olive = (0xFF5F8A1E, 0xFFE2EC86);
const _Look _jade = (0xFF0F9D84, 0xFFB8F2D8);
const _Look _teal = (0xFF0B7C93, 0xFFFFB27A);
const _Look _sky = (0xFF1C84DB, 0xFFA3DCFF);
const _Look _russet = (0xFF9C4A1F, 0xFFFFB877);
const _Look _navy = (0xFF2F52A8, 0xFF86D3FF);
const _Look _indigo = (0xFF4B3FCB, 0xFFFFA3B5);
const _Look _violet = (0xFF7A4FD6, 0xFFD9C6FF);
const _Look _plum = (0xFF8A2C73, 0xFFFFBE6B);
const _Look _magenta = (0xFFC92E7C, 0xFFFFB3D3);
const _Look _rose = (0xFFE0648F, 0xFFFFD6DF);
const _Look _maroon = (0xFFA3263C, 0xFFFFCF52);
const _Look _crimson = (0xFFD0303F, 0xFFFFE3D3);
const _Look _slate = (0xFF46607E, 0xFFFFC15A);
const _Look _aqua = (0xFF1295B5, 0xFFC5F1F2);

/// Fills one category. Prices are typed in rupees and dates count from today.
final class _Shelf {
  const _Shelf(this.categoryId, this.now);

  final String categoryId;
  final DateTime now;

  Product product({
    required String id,
    required String name,
    required String salt,
    required String maker,
    required DosageForm form,
    required String strength,
    required String pack,
    required num mrp,
    required num price,
    bool needsRx = false,
    Schedule? schedule,
    bool cold = false,
    int? fromYears,
    required List<StockBatch> batches,
    int lowAt = 10,

    /// About one course for anything that does harm in large amounts.
    int maxPerOrder = 10,

    /// Medicines and medical devices are taxed at 5 percent since September 2025.
    int gst = 5,
    required String about,
    required List<String> uses,
    required String howToUse,
    List<String> sideEffects = const [],
    required List<String> warnings,
    String storage = 'Store below 30°C, away from light and moisture.',
    required _Look look,
    required String barcode,
    required int sold,
    bool featured = false,
    required int daysOnSale,
  }) => Product(
    id: id,
    name: name,
    salt: salt,
    maker: maker,
    categoryId: categoryId,
    form: form,
    strength: strength,
    pack: pack,
    mrp: Money.of(mrp),
    price: Money.of(price),
    needsRx: needsRx,
    schedule: schedule,
    cold: cold,
    fromYears: fromYears,
    batches: batches,
    lowAt: lowAt,
    maxPerOrder: maxPerOrder,
    gstPercent: gst,
    about: about,
    uses: uses,
    howToUse: howToUse,
    sideEffects: sideEffects,
    warnings: warnings,
    storage: storage,
    colorA: look.$1,
    colorB: look.$2,
    barcode: barcode,
    sold: sold,
    featured: featured,
    createdAt: _daysAgo(daysOnSale),
  );

  /// The same salt, form, strength and pack from another maker, so the two prices compare.
  Product substitute(
    Product of, {
    required String id,
    required String maker,
    required num mrp,
    required num price,
    required List<StockBatch> batches,
    required _Look look,
    required String barcode,
    required int sold,
    required int daysOnSale,
  }) => of.copyWith(
    id: id,
    maker: maker,
    mrp: Money.of(mrp),
    price: Money.of(price),
    batches: batches,
    colorA: look.$1,
    colorB: look.$2,
    barcode: () => barcode,
    sold: sold,
    featured: false,
    createdAt: _daysAgo(daysOnSale),
  );

  /// Packs print a month and year, which means the last day of that month.
  StockBatch batch(String no, {required int months, required int qty}) =>
      StockBatch(batchNo: no, expiry: DateTime(now.year, now.month + months + 1, 0), qty: qty);

  /// A batch at, or past, the end of its life. Counted in days so it stays that way whatever
  /// the date is.
  StockBatch shortDated(String no, {required int days, required int qty}) =>
      StockBatch(batchNo: no, expiry: _daysAgo(-days), qty: qty);

  DateTime _daysAgo(int days) => DateTime(now.year, now.month, now.day - days, 10);
}

List<Product> _painAndFever(_Shelf shelf) {
  final paracetamol = shelf.product(
    id: 'paracetamol-650',
    name: 'Paracetamol 650',
    salt: 'Paracetamol',
    maker: _kolvanta,
    form: DosageForm.tablet,
    strength: '650 mg',
    pack: 'Strip of 15 tablets',
    mrp: 32,
    price: 28.8,
    fromYears: 12,
    batches: [
      shelf.batch('KVP9457', months: 13, qty: 46),
      shelf.batch('KVP8804', months: 22, qty: 160),
    ],
    lowAt: 40,
    maxPerOrder: 2,
    about:
        'Paracetamol brings down a fever and eases mild to moderate pain. '
        'It is gentle on the stomach when taken as the label says.',
    uses: ['Fever', 'Headache', 'Body ache', 'Toothache'],
    howToUse:
        'Swallow with water, with or without food. Keep to the amount and the gap between doses '
        'on the label, or what your doctor told you.',
    sideEffects: ['Nausea', 'Skin rash (rare)'],
    warnings: [
      'Too much can badly damage your liver. Never take more than the label says.',
      'If you take too much, get medical help at once, even if you feel well.',
      'Many cold and flu medicines also contain paracetamol. Do not take them together.',
      'Ask a doctor first if you have liver or kidney disease, or drink alcohol often.',
      'Not for children under 12. See a doctor if a fever lasts more than 3 days.',
    ],
    look: _cobalt,
    barcode: '8900412569091',
    sold: 1840,
    featured: true,
    daysOnSale: 84,
  );
  return [
    paracetamol,
    shelf.substitute(
      paracetamol,
      id: 'paracetamol-650-suryanil',
      maker: _suryanil,
      mrp: 28.5,
      price: 21.5,
      batches: [
        shelf.batch('SRM7331', months: 10, qty: 70),
        shelf.batch('SRM7916', months: 18, qty: 90),
      ],
      look: _leaf,
      barcode: '8900527563007',
      sold: 1120,
      daysOnSale: 82,
    ),
    shelf.substitute(
      paracetamol,
      id: 'paracetamol-650-quillbark',
      maker: _quillbark,
      mrp: 30.4,
      price: 25.8,
      batches: [shelf.batch('QLT8291', months: 16, qty: 110)],
      look: _coral,
      barcode: '8900638161772',
      sold: 690,
      daysOnSale: 70,
    ),
    shelf.product(
      id: 'ibuprofen-400',
      name: 'Ibuprofen 400',
      salt: 'Ibuprofen',
      maker: _kolvanta,
      form: DosageForm.tablet,
      strength: '400 mg',
      pack: 'Strip of 15 tablets',
      mrp: 19.3,
      price: 17.4,
      needsRx: true,
      batches: [
        shelf.batch('KVP7529', months: 11, qty: 45),
        shelf.batch('KVP9179', months: 20, qty: 60),
      ],
      lowAt: 20,
      maxPerOrder: 3,
      about:
          'Ibuprofen eases pain, swelling and fever. '
          'It is one of the anti-inflammatory painkillers, also called NSAIDs.',
      uses: ['Muscle and joint pain', 'Period pain', 'Toothache', 'Fever'],
      howToUse:
          'Take with food and a full glass of water. Use the lowest amount that helps, for as '
          'short a time as possible, as your doctor advises.',
      sideEffects: ['Heartburn', 'Stomach pain', 'Nausea', 'Dizziness'],
      warnings: [
        'Do not take it if you have had a stomach ulcer or bleed, or a reaction to aspirin.',
        'Do not take it with aspirin, a blood thinner or another anti-inflammatory painkiller.',
        'Ask your doctor first if you have kidney, heart or liver disease, or asthma.',
        'Avoid it in pregnancy unless your doctor says so, above all after 20 weeks.',
        'Never use it for a fever that could be dengue. It can make bleeding more likely.',
      ],
      look: _magenta,
      barcode: '8900412498612',
      sold: 410,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'paracetamol-syrup-60',
      name: 'Paracetamol syrup 250',
      salt: 'Paracetamol',
      maker: _vellaroy,
      form: DosageForm.syrup,
      strength: '250 mg/5 ml',
      pack: 'Bottle of 60 ml',
      mrp: 42.5,
      price: 36.1,
      batches: [
        shelf.shortDated('VHC4235', days: 47, qty: 9),
        shelf.batch('VHC5073', months: 17, qty: 36),
      ],
      lowAt: 12,
      maxPerOrder: 2,
      about:
          'A fruit-flavoured paracetamol syrup for children. It brings down fever and eases pain.',
      uses: ['Fever in children', 'Pain after a vaccine', 'Toothache', 'Headache'],
      howToUse:
          'Shake well and measure with the cup in the box, never a kitchen spoon. The right amount '
          "depends on your child's weight, so ask your doctor or pharmacist.",
      sideEffects: ['Nausea', 'Skin rash (rare)'],
      warnings: [
        'This syrup comes in more than one strength. Check the label before you measure.',
        'Too much can badly damage the liver. Do not give more than you were told.',
        'Do not give it with any other medicine that contains paracetamol.',
        'Take a baby under 3 months with a fever to a doctor straight away.',
        'See a doctor if a fever lasts more than 3 days.',
      ],
      storage: 'Store below 30°C, away from light. Do not freeze.',
      look: _violet,
      barcode: '8900764801016',
      sold: 380,
      daysOnSale: 80,
    ),
    shelf.product(
      id: 'diclofenac-gel-30',
      name: 'Diclofenac gel',
      salt: 'Diclofenac diethylamine',
      maker: _quillbark,
      form: DosageForm.cream,
      strength: '1.16%',
      pack: 'Tube of 30 g',
      mrp: 98,
      price: 83.3,
      fromYears: 14,
      batches: [
        shelf.shortDated('QLT7561', days: -10, qty: 4),
        shelf.batch('QLT9697', months: 15, qty: 38),
      ],
      maxPerOrder: 4,
      about: 'An anti-inflammatory gel that eases pain and swelling where you rub it in.',
      uses: ['Sprains', 'Muscle strain', 'Back pain', 'Knee pain'],
      howToUse:
          'Rub a thin layer gently into the sore area, as the label says, then wash your hands. '
          'Do not wrap it tightly or put a hot pack over it.',
      sideEffects: [
        'Redness or itching where applied',
        'Dry skin',
        'Skin that burns easily in the sun',
      ],
      warnings: [
        'For unbroken skin only. Keep it away from the eyes, mouth and open wounds.',
        'Do not use it if aspirin or ibuprofen has ever given you asthma or a rash.',
        'Not for children under 14. In pregnancy, use it only if a doctor says so.',
        'Ask a pharmacist before you also take a painkiller such as ibuprofen.',
        'See a doctor if the pain has not eased after a week.',
      ],
      look: _tangerine,
      barcode: '8900638872753',
      sold: 265,
      daysOnSale: 78,
    ),
    shelf.product(
      id: 'pain-relief-spray-55',
      name: 'Pain relief spray',
      salt: 'Menthol, camphor and methyl salicylate',
      maker: _quillbark,
      form: DosageForm.spray,
      strength: '55 g',
      pack: 'Can of 55 g',
      mrp: 215,
      price: 172,
      fromYears: 12,
      batches: [shelf.batch('QLT8414', months: 24, qty: 28)],
      lowAt: 8,
      maxPerOrder: 3,
      about: 'A cooling spray that takes the edge off muscle pain without rubbing the sore spot.',
      uses: ['Muscle pain', 'Sprains', 'Stiff neck', 'Back pain'],
      howToUse:
          'Shake the can and spray from the distance shown on the label. Let it dry, then wash '
          'your hands.',
      sideEffects: ['Mild burning or tingling', 'Skin redness'],
      warnings: [
        'For unbroken skin only. Keep it away from the eyes, nose and mouth.',
        'The can is flammable. Never spray it near a flame, a stove or a cigarette.',
        'Do not wrap the area tightly or put a hot pack over it.',
        'Do not use it if you are allergic to aspirin. Ask first if you take a blood thinner.',
        'Not for children under 12. Ask a doctor first if you are pregnant or breastfeeding.',
      ],
      storage: _can,
      look: _teal,
      barcode: '8900638819581',
      sold: 142,
      daysOnSale: 66,
    ),
  ];
}

List<Product> _coldAndCough(_Shelf shelf) => [
  shelf.product(
    id: 'cough-syrup-100',
    name: 'Herbal cough syrup',
    salt: 'Tulsi, mulethi and honey',
    maker: _vellaroy,
    form: DosageForm.syrup,
    strength: '100 ml',
    pack: 'Bottle of 100 ml',
    mrp: 118,
    price: 99.1,
    fromYears: 5,
    batches: [
      shelf.batch('VHC5911', months: 14, qty: 40),
      shelf.batch('VHC9092', months: 21, qty: 55),
    ],
    lowAt: 15,
    maxPerOrder: 4,
    about:
        'An ayurvedic syrup with tulsi, mulethi (liquorice) and honey that soothes a dry, '
        'scratchy throat. Nothing in it makes you sleepy.',
    uses: ['Dry cough', 'Sore throat', 'Throat irritation'],
    howToUse:
        'Shake well and measure with the cup in the box. Sip it slowly, and follow the amount for '
        'your age on the label.',
    sideEffects: ['Mild stomach upset'],
    warnings: [
      'Contains honey. Never give it to a baby under 1 year. Under 5, ask a doctor first.',
      'Contains sugar. Ask your doctor first if you have diabetes.',
      'Mulethi can raise blood pressure. Ask first if yours is high or you are pregnant.',
      'See a doctor for a cough of more than 2 weeks, or one with blood or trouble breathing.',
    ],
    look: _olive,
    barcode: '8900764643104',
    sold: 720,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'ambroxol-syrup-100',
    name: 'Ambroxol syrup',
    salt: 'Ambroxol',
    maker: _brindaro,
    form: DosageForm.syrup,
    strength: '30 mg/5 ml',
    pack: 'Bottle of 100 ml',
    mrp: 96,
    price: 81.6,
    needsRx: true,
    batches: [shelf.batch('BLS2010', months: 16, qty: 34)],
    maxPerOrder: 3,
    about: 'Ambroxol loosens thick mucus so it is easier to cough up.',
    uses: ['Wet cough', 'Chest congestion', 'Thick phlegm'],
    howToUse:
        'Measure with the cup in the box and take after food, as your doctor prescribed. Drinking '
        'plenty of water also helps.',
    sideEffects: ['Nausea', 'Upset stomach', 'Numb feeling in the mouth or throat'],
    warnings: [
      'Never give it to a child under 2. Under 5, only if a doctor prescribes it.',
      'Stop and get medical help if you get a skin rash or blisters.',
      'Tell your doctor if you have had a stomach ulcer, or are pregnant or breastfeeding.',
      'See a doctor again if the cough lasts more than 2 weeks.',
    ],
    look: _maroon,
    barcode: '8900851762787',
    sold: 186,
    daysOnSale: 76,
  ),
  shelf.product(
    id: 'nasal-spray-10',
    name: 'Decongestant nasal spray',
    salt: 'Xylometazoline',
    maker: _kolvanta,
    form: DosageForm.spray,
    strength: '0.1%',
    pack: 'Bottle of 10 ml',
    mrp: 55,
    price: 47.3,
    fromYears: 12,
    batches: [
      shelf.batch('KVP4033', months: 12, qty: 30),
      shelf.batch('KVP7678', months: 23, qty: 45),
    ],
    lowAt: 12,
    maxPerOrder: 2,
    about:
        'A fine mist that shrinks swollen blood vessels in the nose and clears it within minutes.',
    uses: ['Blocked nose', 'Common cold', 'Sinus congestion'],
    howToUse:
        'Blow your nose gently, then spray into each nostril as the label says. Keep one bottle '
        'for one person.',
    sideEffects: ['Stinging or dryness in the nose', 'Sneezing', 'Headache'],
    warnings: [
      'Do not use it for more than 5 days in a row. The blockage can come back worse.',
      'This strength is for adults and children over 12.',
      'Ask a doctor first if you have high blood pressure, heart disease or glaucoma.',
      'Ask a doctor first if you are pregnant or breastfeeding.',
      'If you take medicine for depression or another decongestant, ask a doctor first.',
    ],
    look: _aqua,
    barcode: '8900412367680',
    sold: 540,
    daysOnSale: 83,
  ),
  shelf.product(
    id: 'cold-relief-tablets-10',
    name: 'Cold relief tablets',
    salt: 'Paracetamol, phenylephrine and chlorpheniramine',
    maker: _kolvanta,
    form: DosageForm.tablet,
    strength: '500 mg + 10 mg + 2 mg',
    pack: 'Strip of 10 tablets',
    mrp: 56,
    price: 47.6,
    fromYears: 12,
    batches: [shelf.batch('KVP1800', months: 19, qty: 80)],
    lowAt: 20,
    maxPerOrder: 2,
    about:
        'Three medicines for a cold in one tablet. Paracetamol eases fever and aches, '
        'chlorpheniramine calms sneezing, and phenylephrine may help a stuffy nose a little.',
    uses: ['Runny nose', 'Sneezing', 'Fever with a cold', 'Body ache'],
    howToUse:
        'Take after food with water, as the label says. Stop when the cold settles, and see a '
        'doctor if it lasts more than a week.',
    sideEffects: ['Drowsiness', 'Dry mouth', 'Dizziness', 'Nausea'],
    warnings: [
      'Contains paracetamol. Do not take it with any other paracetamol medicine.',
      'It can make you sleepy. Do not drive or drink alcohol after taking it.',
      'Ask a doctor first if you have high blood pressure, heart or liver disease.',
      'Ask a doctor first if you have glaucoma or trouble passing urine, or are pregnant.',
      'Not for children under 12. If you take medicine for depression, ask a doctor first.',
    ],
    look: _slate,
    barcode: '8900412741169',
    sold: 610,
    daysOnSale: 81,
  ),
  shelf.product(
    id: 'throat-lozenges-8',
    name: 'Throat lozenges',
    salt: 'Amylmetacresol and dichlorobenzyl alcohol',
    maker: _vellaroy,
    form: DosageForm.tablet,
    strength: '0.6 mg + 1.2 mg',
    pack: 'Pack of 8 lozenges',
    mrp: 40,
    price: 36,
    fromYears: 6,
    batches: [
      shelf.shortDated('VHC3870', days: 33, qty: 14),
      shelf.batch('VHC9370', months: 20, qty: 60),
    ],
    lowAt: 15,
    maxPerOrder: 6,
    about: 'Honey and lemon lozenges with two mild antiseptics that soothe a sore throat.',
    uses: ['Sore throat', 'Throat irritation', 'Hoarse voice'],
    howToUse:
        'Let one dissolve slowly in the mouth, without chewing it. The label says how many you can '
        'have in a day.',
    sideEffects: ['Sore tongue (rare)', 'Mild stomach upset'],
    warnings: [
      'Not for children under 6, who could choke on them.',
      'Contains sugar. Ask your doctor first if you have diabetes.',
      'See a doctor if your throat still hurts after 3 days, or you get a high fever.',
    ],
    look: _honey,
    barcode: '8900764425298',
    sold: 450,
    daysOnSale: 79,
  ),
  shelf.product(
    id: 'vapour-rub-25',
    name: 'Vapour rub',
    salt: 'Menthol, camphor and eucalyptus oil',
    maker: _vellaroy,
    form: DosageForm.cream,
    strength: '25 g',
    pack: 'Tube of 25 g',
    mrp: 95,
    price: 80.75,
    fromYears: 2,
    batches: [shelf.batch('VHC5437', months: 26, qty: 42)],
    lowAt: 12,
    maxPerOrder: 4,
    about:
        'A warming balm with menthol, camphor and eucalyptus. The vapour makes a stuffy nose feel '
        'clearer.',
    uses: ['Stuffy nose', 'Chesty cough', 'Muscle aches'],
    howToUse:
        'Rub a thin layer on the chest, throat or back, as the label says, and keep clothing loose '
        'so the vapour can reach the nose.',
    sideEffects: ['Skin redness', 'Mild burning feeling'],
    warnings: [
      'Not for children under 2. The vapour can make it harder for them to breathe.',
      'Never put it in the nostrils, mouth or eyes, or on broken skin.',
      'Do not heat it or add it to hot water. It can splash and burn.',
      'Keep it away from children. Camphor is poisonous if swallowed.',
    ],
    look: _navy,
    barcode: '8900764174813',
    sold: 330,
    daysOnSale: 77,
  ),
];

List<Product> _stomach(_Shelf shelf) {
  final ors = shelf.product(
    id: 'ors-orange',
    name: 'ORS orange',
    salt: 'Oral rehydration salts',
    maker: _kolvanta,
    form: DosageForm.sachet,
    strength: '21 g',
    pack: 'Sachet for 1 litre',
    mrp: 22,
    price: 19.8,
    batches: [
      shelf.batch('KVP8620', months: 15, qty: 68),
      shelf.batch('KVP6522', months: 22, qty: 180),
    ],
    lowAt: 50,
    maxPerOrder: 20,
    about:
        'The WHO mix of salts and glucose, with an orange taste. It puts back the water and salts '
        'lost in diarrhoea, vomiting or heat.',
    uses: ['Diarrhoea (loose motions)', 'Vomiting', 'Dehydration', 'Heat exhaustion'],
    howToUse:
        'Stir the whole sachet into the amount of clean drinking water printed on the label, and '
        'sip often. Throw away what is left after 24 hours.',
    sideEffects: ['Mild nausea', 'Vomiting if drunk too fast'],
    warnings: [
      'Use exactly the amount of water on the sachet. A stronger mix can be harmful.',
      'Get help quickly for anyone very sleepy, unable to drink or passing little urine.',
      'See a doctor for blood in the stool, high fever, or no improvement in 2 days.',
      'Ask a doctor first if you have kidney or heart disease.',
    ],
    look: _tangerine,
    barcode: '8900412348887',
    sold: 2310,
    featured: true,
    daysOnSale: 84,
  );
  final pantoprazole = shelf.product(
    id: 'pantoprazole-40',
    name: 'Pantoprazole 40',
    salt: 'Pantoprazole',
    maker: _quillbark,
    form: DosageForm.tablet,
    strength: '40 mg',
    pack: 'Strip of 15 tablets',
    mrp: 154,
    price: 130.9,
    needsRx: true,
    batches: [
      shelf.batch('QLT6903', months: 14, qty: 60),
      shelf.batch('QLT5529', months: 24, qty: 50),
    ],
    lowAt: 20,
    maxPerOrder: 6,
    about:
        'Pantoprazole lowers the amount of acid your stomach makes. '
        'It is a proton pump inhibitor, or PPI.',
    uses: ['Acidity and acid reflux', 'Heartburn', 'Stomach ulcers'],
    howToUse:
        'Swallow whole with water before a meal, at the time your doctor chose. Do not crush or '
        'chew the tablet.',
    sideEffects: ['Headache', 'Loose stools', 'Stomach pain', 'Nausea'],
    warnings: [
      'Tell your doctor first about black stools, weight loss or trouble swallowing.',
      'Do not take it for longer than prescribed. Long use can weaken bones.',
      'Long use can also lower magnesium and vitamin B12. Ask about a blood test.',
      'Tell your doctor about your other medicines, liver disease or pregnancy.',
    ],
    look: _indigo,
    barcode: '8900638706584',
    sold: 780,
    daysOnSale: 84,
  );
  return [
    ors,
    shelf.substitute(
      ors,
      id: 'ors-orange-vellaroy',
      maker: _vellaroy,
      mrp: 20.4,
      price: 15.3,
      batches: [shelf.batch('VHC5604', months: 17, qty: 120)],
      look: _leaf,
      barcode: '8900764645221',
      sold: 860,
      daysOnSale: 62,
    ),
    shelf.product(
      id: 'antacid-gel-170',
      name: 'Antacid gel mint',
      salt: 'Aluminium hydroxide, magnesium hydroxide and simethicone',
      maker: _vellaroy,
      form: DosageForm.syrup,
      strength: '170 ml',
      pack: 'Bottle of 170 ml',
      mrp: 138,
      price: 117.3,
      batches: [
        shelf.batch('VHC2866', months: 13, qty: 36),
        shelf.batch('VHC2103', months: 20, qty: 40),
      ],
      lowAt: 12,
      maxPerOrder: 4,
      about: 'A mint gel that neutralises stomach acid and breaks up trapped gas.',
      uses: ['Acidity', 'Heartburn', 'Gas and bloating', 'Indigestion'],
      howToUse:
          'Shake the bottle and measure with the cap. It works best after meals or at bedtime, in '
          'the amount on the label.',
      sideEffects: ['Constipation', 'Loose stools'],
      warnings: [
        'Leave 2 hours between this and other medicines, or 4 hours for a thyroid tablet.',
        'Ask a doctor first if you have kidney disease.',
        'See a doctor if you need it for more than 2 weeks, or have black stools.',
        'Chest pain with sweating or breathlessness may be your heart. Get emergency help.',
      ],
      storage: 'Store below 30°C. Do not freeze. Keep the bottle tightly closed.',
      look: _rose,
      barcode: '8900764960461',
      sold: 590,
      daysOnSale: 84,
    ),
    pantoprazole,
    shelf.substitute(
      pantoprazole,
      id: 'pantoprazole-40-suryanil',
      maker: _suryanil,
      mrp: 96,
      price: 74.9,
      batches: [shelf.batch('SRM9859', months: 18, qty: 85)],
      look: _slate,
      barcode: '8900527406915',
      sold: 520,
      daysOnSale: 71,
    ),
    shelf.product(
      id: 'ondansetron-4',
      name: 'Ondansetron 4',
      salt: 'Ondansetron',
      maker: _brindaro,
      form: DosageForm.tablet,
      strength: '4 mg',
      pack: 'Strip of 10 tablets',
      mrp: 54.8,
      price: 46.6,
      needsRx: true,
      batches: [shelf.batch('BLS4949', months: 16, qty: 44)],
      lowAt: 12,
      maxPerOrder: 3,
      about: 'Ondansetron blocks the signal in the body that sets off nausea and vomiting.',
      uses: ['Nausea', 'Vomiting', 'Sickness after surgery or chemotherapy'],
      howToUse:
          'Take it as your doctor prescribed, with or without food. If you vomit soon after taking '
          'it, ask your doctor or pharmacist before taking more.',
      sideEffects: ['Headache', 'Constipation', 'Flushing', 'Tiredness'],
      warnings: [
        'Tell your doctor if you or your family have a heart rhythm problem.',
        'Tell your doctor if you have liver disease, or are pregnant or breastfeeding.',
        'Get help if vomiting comes with severe stomach pain, blood or confusion.',
        'Keep sipping ORS or water. This tablet does not replace lost fluids.',
      ],
      look: _jade,
      barcode: '8900851572393',
      sold: 240,
      daysOnSale: 75,
    ),
    shelf.product(
      id: 'probiotic-capsules-10',
      name: 'Probiotic capsules',
      salt: 'Lactobacillus, Bifidobacterium and Saccharomyces boulardii',
      maker: _quillbark,
      form: DosageForm.capsule,
      strength: '5 billion CFU',
      pack: 'Strip of 10 capsules',
      mrp: 168,
      price: 134.4,
      batches: [shelf.batch('QLT5584', months: 11, qty: 30)],
      lowAt: 8,
      maxPerOrder: 5,
      about:
          'Friendly bacteria and yeast that may help the gut settle after an upset or an antibiotic.',
      uses: ['Loose stools with antibiotics', 'Bloating'],
      howToUse:
          'Take with water, as the label says. If you are on an antibiotic, leave at least 2 hours '
          'between the two.',
      sideEffects: ['Mild gas', 'Bloating'],
      warnings: [
        'Do not take it if your immune system is very weak, or you have a central line.',
        'See a doctor if diarrhoea lasts more than 2 days, or there is blood or fever.',
        'It does not replace ORS or a prescribed medicine.',
      ],
      storage: 'Store below 25°C in a dry place.',
      look: _violet,
      barcode: '8900638863034',
      sold: 12,
      daysOnSale: 9,
    ),
    shelf.product(
      id: 'isabgol-husk-100',
      name: 'Isabgol husk',
      salt: 'Psyllium husk (isabgol)',
      maker: _vellaroy,
      form: DosageForm.sachet,
      strength: '100 g',
      pack: 'Pack of 100 g',
      mrp: 99,
      price: 84.15,
      batches: [shelf.batch('VHC4551', months: 21, qty: 26)],
      lowAt: 8,
      maxPerOrder: 4,
      about: 'A natural plant fibre that swells in water. It softens stools so they pass easily.',
      uses: ['Constipation', 'Irregular bowel habits', 'Adding fibre to your diet'],
      howToUse:
          'Stir the amount on the label into a full glass of water or milk and drink it straight '
          'away. Then drink another glass of water.',
      sideEffects: ['Gas', 'Bloating'],
      warnings: [
        'Always take it with plenty of water. Taken dry, it can swell and block the throat.',
        'Do not take it if you have trouble swallowing, stomach pain or a blocked bowel.',
        'Leave at least 2 hours between this and other medicines.',
        'See a doctor if constipation lasts more than a week, or there is blood.',
      ],
      storage: 'Keep dry, in a tightly closed pack.',
      look: _honey,
      barcode: '8900764658924',
      sold: 310,
      daysOnSale: 80,
    ),
  ];
}

List<Product> _diabetesAndThyroid(_Shelf shelf) {
  final metformin = shelf.product(
    id: 'metformin-500',
    name: 'Metformin 500',
    salt: 'Metformin',
    maker: _kolvanta,
    form: DosageForm.tablet,
    strength: '500 mg',
    pack: 'Strip of 15 tablets',
    mrp: 29.9,
    price: 25.7,
    needsRx: true,
    batches: [
      shelf.batch('KVP5764', months: 12, qty: 90),
      shelf.batch('KVP7996', months: 21, qty: 130),
    ],
    lowAt: 40,
    maxPerOrder: 8,
    about:
        'Metformin helps the body use insulin and lowers the sugar your liver releases. '
        'It is often the first medicine for type 2 diabetes.',
    uses: ['Type 2 diabetes', 'High blood sugar'],
    howToUse:
        'Take with or just after food, which is easier on the stomach, at the times your doctor '
        'set. Keep up your diet, exercise and sugar checks.',
    sideEffects: ['Nausea', 'Loose stools', 'Stomach pain', 'Metallic taste'],
    warnings: [
      'Tell your doctor if you have kidney, liver or heart disease.',
      'If you are vomiting or badly dehydrated, call your doctor before the next dose.',
      'Tell the doctor you take it before an operation or a scan with contrast dye.',
      'Avoid heavy drinking. It raises the risk of a rare but serious acid build-up.',
      'Long use can lower vitamin B12. Ask your doctor about a yearly test.',
    ],
    look: _leaf,
    barcode: '8900412582755',
    sold: 1560,
    daysOnSale: 84,
  );
  return [
    metformin,
    shelf.substitute(
      metformin,
      id: 'metformin-500-vellaroy',
      maker: _vellaroy,
      mrp: 19.8,
      price: 15.8,
      batches: [shelf.batch('VHC5790', months: 19, qty: 100)],
      look: _sky,
      barcode: '8900764401452',
      sold: 640,
      daysOnSale: 68,
    ),
    shelf.substitute(
      metformin,
      id: 'metformin-500-suryanil',
      maker: _suryanil,
      mrp: 25.2,
      price: 20.9,
      batches: [shelf.batch('SRM3185', months: 15, qty: 75)],
      look: _plum,
      barcode: '8900527989920',
      sold: 485,
      daysOnSale: 73,
    ),
    shelf.product(
      id: 'glimepiride-1',
      name: 'Glimepiride 1',
      salt: 'Glimepiride',
      maker: _brindaro,
      form: DosageForm.tablet,
      strength: '1 mg',
      pack: 'Strip of 15 tablets',
      mrp: 59.5,
      price: 50.6,
      needsRx: true,
      batches: [shelf.batch('BLS1251', months: 18, qty: 70)],
      lowAt: 15,
      maxPerOrder: 8,
      about: 'Glimepiride helps the pancreas release more insulin, which brings blood sugar down.',
      uses: ['Type 2 diabetes', 'High blood sugar'],
      howToUse:
          'Take with breakfast or your first main meal, as your doctor prescribed. Do not skip '
          'that meal.',
      sideEffects: ['Low blood sugar', 'Dizziness', 'Nausea', 'Weight gain'],
      warnings: [
        'It can cause low blood sugar. If you shake, sweat or feel confused, have sugar at once.',
        'Do not skip meals, and avoid alcohol.',
        'Not for type 1 diabetes. Tell your doctor if you are pregnant or breastfeeding.',
        'Tell your doctor about kidney or liver disease, or an allergy to sulfa medicines.',
      ],
      look: _teal,
      barcode: '8900851934252',
      sold: 430,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'insulin-30-70',
      name: 'Insulin 30/70',
      salt: 'Human insulin',
      maker: _brindaro,
      form: DosageForm.injection,
      strength: '40 IU/ml',
      pack: 'Vial of 10 ml',
      mrp: 178,
      price: 167.3,
      needsRx: true,
      cold: true,
      batches: [shelf.batch('BLS4702', months: 9, qty: 6)],
      lowAt: 8,
      maxPerOrder: 5,
      about:
          'A ready mix of 30% short-acting (soluble) and 70% longer-acting (isophane) human '
          'insulin. It controls blood sugar at meals and between them.',
      uses: ['Type 1 diabetes', 'Type 2 diabetes', 'Diabetes in pregnancy'],
      howToUse:
          'Roll the vial gently until it looks evenly cloudy, then inject under the skin exactly '
          'as your doctor or nurse showed you. Change the spot each time.',
      sideEffects: ['Low blood sugar', 'Redness or swelling where injected', 'Weight gain'],
      warnings: [
        'Use only 40 IU (U-40) syringes with this vial. Any other syringe gives a wrong dose.',
        'It can cause low blood sugar. Carry sugar, and act at once on shaking or sweating.',
        'Do not use it if it has been frozen, or stays clumpy after rolling.',
        'Never share needles or syringes. Drop used ones in a hard, closed container.',
      ],
      storage:
          'Keep in the fridge at 2 to 8°C and never freeze. '
          'The label says how long an open vial lasts.',
      look: _russet,
      barcode: '8900851654440',
      sold: 210,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'levothyroxine-50',
      name: 'Levothyroxine 50',
      salt: 'Levothyroxine',
      maker: _brindaro,
      form: DosageForm.tablet,
      strength: '50 mcg',
      pack: 'Strip of 15 tablets',
      mrp: 16.5,
      price: 14.9,
      needsRx: true,
      batches: [
        shelf.batch('BLS5437', months: 13, qty: 80),
        shelf.batch('BLS4126', months: 19, qty: 110),
      ],
      lowAt: 30,
      maxPerOrder: 8,
      about:
          'Levothyroxine replaces the hormone that an underactive thyroid does not make enough of.',
      uses: ['Underactive thyroid', 'After thyroid surgery'],
      howToUse:
          'Take on an empty stomach with plain water, at the same time each morning, before tea, '
          'coffee or breakfast. Your doctor sets the amount from blood tests.',
      sideEffects: ['Fast heartbeat', 'Sweating', 'Trouble sleeping', 'Weight loss'],
      warnings: [
        'Do not stop it or change the amount yourself, even when you feel well.',
        'Leave at least 4 hours between this and calcium, iron or antacids.',
        'Never use it to lose weight. That can seriously harm the heart.',
        'Stay with one maker if you can, and tell your doctor if it changes.',
        'Tell your doctor if you have heart disease, are pregnant or plan to be.',
      ],
      storage: 'Store below 25°C. Keep the tablets in the strip until you take them.',
      look: _violet,
      barcode: '8900851578463',
      sold: 1270,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'glucometer-strips-50',
      name: 'Glucose test strips',
      salt: 'Blood glucose test strips',
      maker: _ostrelle,
      form: DosageForm.device,
      strength: '50 strips',
      pack: 'Box of 50 strips',
      mrp: 899,
      price: 749,
      batches: [
        shelf.batch('OSD1393', months: 14, qty: 18),
        shelf.batch('OSD9812', months: 19, qty: 22),
      ],
      lowAt: 6,
      maxPerOrder: 4,
      about: 'Test strips for the Ostrelle glucometer. Each one needs only a small drop of blood.',
      uses: ['Checking blood sugar at home', 'Tracking diabetes'],
      howToUse:
          'Wash and dry your hands, put a strip in the meter and touch it to a small drop of '
          'blood. Write the reading down for your doctor.',
      warnings: [
        "They fit only the Ostrelle glucometer. In another maker's meter the reading is wrong.",
        'Do not use strips that are past their date or were left out of the container.',
        'Do not change your medicine because of one reading. Talk to your doctor.',
        'Use a new lancet every time and never share it.',
      ],
      storage: 'Store at 4 to 30°C in the closed container. Do not keep it in the fridge.',
      look: _navy,
      barcode: '8900375289494',
      sold: 265,
      daysOnSale: 84,
    ),
  ];
}

List<Product> _heart(_Shelf shelf) {
  final amlodipine = shelf.product(
    id: 'amlodipine-5',
    name: 'Amlodipine 5',
    salt: 'Amlodipine',
    maker: _kolvanta,
    form: DosageForm.tablet,
    strength: '5 mg',
    pack: 'Strip of 15 tablets',
    mrp: 40.2,
    price: 34.6,
    needsRx: true,
    batches: [
      shelf.batch('KVP8399', months: 14, qty: 110),
      shelf.batch('KVP5913', months: 23, qty: 90),
    ],
    lowAt: 30,
    maxPerOrder: 8,
    about:
        'Amlodipine relaxes the blood vessels, so blood flows more easily and the pressure comes '
        'down. It is a calcium channel blocker.',
    uses: ['High blood pressure (BP)', 'Chest pain (angina)'],
    howToUse:
        'Take at the same time every day, with or without food, as your doctor prescribed. Keep '
        'taking it even when you feel well.',
    sideEffects: ['Swollen ankles', 'Headache', 'Flushing', 'Tiredness'],
    warnings: [
      'Do not stop suddenly without asking your doctor. Your pressure can rise again.',
      'It can make you dizzy at first, so stand up slowly.',
      'Call your doctor if your ankles or feet swell a lot.',
      'Tell your doctor about heart or liver disease, or if you are pregnant.',
    ],
    look: _crimson,
    barcode: '8900412685395',
    sold: 1480,
    daysOnSale: 84,
  );
  final telmisartan = shelf.product(
    id: 'telmisartan-40',
    name: 'Telmisartan 40',
    salt: 'Telmisartan',
    maker: _quillbark,
    form: DosageForm.tablet,
    strength: '40 mg',
    pack: 'Strip of 15 tablets',
    mrp: 107.5,
    price: 91.4,
    needsRx: true,
    batches: [
      shelf.batch('QLT6197', months: 12, qty: 60),
      shelf.batch('QLT9727', months: 24, qty: 75),
    ],
    lowAt: 25,
    maxPerOrder: 8,
    about:
        'Telmisartan blocks a hormone that tightens the blood vessels. This lowers blood pressure '
        'and eases the load on the heart.',
    uses: ['High blood pressure (BP)', 'Lowering the risk of heart attack and stroke'],
    howToUse:
        'Take at the same time every day, with or without food, as your doctor prescribed. Keep '
        'taking it even when you feel well.',
    sideEffects: ['Dizziness', 'Back pain', 'Loose stools', 'Sinus pain'],
    warnings: [
      'Do not take it in pregnancy. Call your doctor at once if you become pregnant.',
      'Do not stop suddenly without asking your doctor. Your pressure can rise again.',
      'It can raise potassium. Ask before using salt substitutes or potassium.',
      'Tell your doctor about kidney or liver disease, or if you often take painkillers.',
    ],
    storage: 'Store below 30°C. Keep the tablets in the strip until you take them.',
    look: _plum,
    barcode: '8900638102713',
    sold: 1190,
    daysOnSale: 84,
  );
  final atorvastatin = shelf.product(
    id: 'atorvastatin-10',
    name: 'Atorvastatin 10',
    salt: 'Atorvastatin',
    maker: _vellaroy,
    form: DosageForm.tablet,
    strength: '10 mg',
    pack: 'Strip of 15 tablets',
    mrp: 79.8,
    price: 67.8,
    needsRx: true,
    batches: [
      shelf.batch('VHC7063', months: 15, qty: 70),
      shelf.batch('VHC4207', months: 22, qty: 60),
    ],
    lowAt: 20,
    maxPerOrder: 8,
    about:
        'Atorvastatin lowers LDL, the bad cholesterol, and helps protect against heart attack and '
        'stroke. It is a statin.',
    uses: ['High cholesterol', 'Lowering the risk of heart attack and stroke'],
    howToUse:
        'Take at the same time every day, with or without food, as your doctor prescribed. A '
        'low-fat diet and regular walks help it work.',
    sideEffects: ['Muscle ache', 'Headache', 'Nausea', 'Loose stools'],
    warnings: [
      'Call your doctor at once about muscle pain, weakness or dark urine.',
      'Do not take it if you are pregnant, breastfeeding or planning a baby.',
      'Tell your doctor if you have liver disease or drink a lot of alcohol.',
      'Some antibiotics and antifungals do not mix with it. Ask your pharmacist first.',
    ],
    look: _indigo,
    barcode: '8900764769231',
    sold: 960,
    daysOnSale: 84,
  );
  return [
    amlodipine,
    shelf.substitute(
      amlodipine,
      id: 'amlodipine-5-quillbark',
      maker: _quillbark,
      mrp: 31.5,
      price: 26.8,
      batches: [shelf.batch('QLT4677', months: 17, qty: 70)],
      look: _cobalt,
      barcode: '8900638959973',
      sold: 560,
      daysOnSale: 72,
    ),
    shelf.substitute(
      amlodipine,
      id: 'amlodipine-5-suryanil',
      maker: _suryanil,
      mrp: 23.8,
      price: 19,
      batches: [shelf.batch('SRM7838', months: 20, qty: 95)],
      look: _jade,
      barcode: '8900527198872',
      sold: 910,
      daysOnSale: 69,
    ),
    telmisartan,
    shelf.substitute(
      telmisartan,
      id: 'telmisartan-40-suryanil',
      maker: _suryanil,
      mrp: 78,
      price: 60.8,
      batches: [shelf.batch('SRM2556', months: 16, qty: 80)],
      look: _sky,
      barcode: '8900527905944',
      sold: 640,
      daysOnSale: 70,
    ),
    atorvastatin,
    shelf.substitute(
      atorvastatin,
      id: 'atorvastatin-10-suryanil',
      maker: _suryanil,
      mrp: 58.5,
      price: 46.8,
      batches: [shelf.batch('SRM9264', months: 18, qty: 66)],
      look: _tangerine,
      barcode: '8900527607411',
      sold: 415,
      daysOnSale: 70,
    ),
    shelf.product(
      id: 'aspirin-75',
      name: 'Aspirin 75',
      salt: 'Aspirin',
      maker: _suryanil,
      form: DosageForm.tablet,
      strength: '75 mg, gastro-resistant',
      pack: 'Strip of 14 tablets',
      mrp: 5.2,
      price: 4.7,
      needsRx: true,
      batches: [shelf.batch('SRM5729', months: 12, qty: 150)],
      lowAt: 30,
      maxPerOrder: 8,
      about:
          'Low-dose aspirin stops blood cells from clumping together. '
          'This helps prevent clots in people with heart disease.',
      uses: ['Preventing another heart attack', 'Preventing another stroke', 'After a heart stent'],
      howToUse:
          'Swallow whole with water after food, as your doctor prescribed. Do not crush or chew '
          'it, because the coating helps protect the stomach.',
      sideEffects: ['Heartburn', 'Easy bruising', 'Nosebleeds', 'Nausea'],
      warnings: [
        'Do not stop it without asking your doctor, above all after a stent. A clot can form.',
        'Get help for black stools, vomiting blood or bleeding that will not stop.',
        'If you get a fever that could be dengue, call your doctor before the next dose.',
        "Not for children under 16, because of a rare illness called Reye's syndrome.",
        'Tell your doctor about a past ulcer, asthma or any blood thinner you take.',
      ],
      look: _coral,
      barcode: '8900527785676',
      sold: 1340,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'metoprolol-25',
      name: 'Metoprolol 25',
      salt: 'Metoprolol succinate',
      maker: _quillbark,
      form: DosageForm.tablet,
      strength: '25 mg, slow release',
      pack: 'Strip of 15 tablets',
      mrp: 67,
      price: 57.6,
      needsRx: true,
      batches: [shelf.batch('QLT1569', months: 17, qty: 55)],
      lowAt: 15,
      maxPerOrder: 8,
      about:
          'Metoprolol slows the heartbeat and lowers blood pressure, so the heart has less work to '
          'do. It is a beta blocker.',
      uses: [
        'High blood pressure (BP)',
        'Chest pain (angina)',
        'Fast or uneven heartbeat',
        'Heart failure',
      ],
      howToUse:
          'Take at the same time every day, with or just after food, as your doctor prescribed. Do '
          'not crush or chew it, because it is made to release slowly.',
      sideEffects: ['Tiredness', 'Slow heartbeat', 'Cold hands and feet', 'Dizziness'],
      warnings: [
        'Never stop it suddenly. That can bring on chest pain or a heart attack.',
        'Tell your doctor if you have asthma, a slow heartbeat or poor circulation.',
        'If you have diabetes, it can hide the warning signs of low blood sugar.',
        'Do not drive until you know how it affects you.',
      ],
      look: _violet,
      barcode: '8900638478597',
      sold: 390,
      daysOnSale: 79,
    ),
  ];
}

List<Product> _allergyAndAsthma(_Shelf shelf) {
  final cetirizine = shelf.product(
    id: 'cetirizine-10',
    name: 'Cetirizine 10',
    salt: 'Cetirizine',
    maker: _vellaroy,
    form: DosageForm.tablet,
    strength: '10 mg',
    pack: 'Strip of 10 tablets',
    mrp: 19.8,
    price: 17.8,
    // Many counters hand it over without asking, but it is a Schedule H medicine.
    needsRx: true,
    batches: [
      shelf.batch('VHC2642', months: 14, qty: 110),
      shelf.batch('VHC2545', months: 25, qty: 120),
    ],
    lowAt: 35,
    maxPerOrder: 5,
    about: 'Cetirizine blocks histamine, the substance behind sneezing, itching and watery eyes.',
    uses: ['Sneezing and runny nose', 'Itchy or watery eyes', 'Hives', 'Itchy skin'],
    howToUse:
        'Swallow with water, with or without food, as your doctor prescribed. Many people take it '
        'in the evening because it can make them sleepy.',
    sideEffects: ['Drowsiness', 'Dry mouth', 'Tiredness', 'Headache'],
    warnings: [
      'It can make you sleepy. Do not drive until you know how it affects you.',
      'Do not drink alcohol while you are taking it.',
      'Tell your doctor if you have kidney disease or epilepsy, or are pregnant.',
      'If you itch badly in the days after stopping months of daily use, call your doctor.',
      'Get emergency help for a swollen face or throat, or trouble breathing.',
    ],
    look: _jade,
    barcode: '8900764127499',
    sold: 1390,
    daysOnSale: 84,
  );
  return [
    cetirizine,
    shelf.substitute(
      cetirizine,
      id: 'cetirizine-10-suryanil',
      maker: _suryanil,
      mrp: 17.5,
      price: 13.1,
      batches: [shelf.batch('SRM1761', months: 19, qty: 90)],
      look: _violet,
      barcode: '8900527958421',
      sold: 720,
      daysOnSale: 74,
    ),
    shelf.product(
      id: 'montelukast-levocetirizine',
      name: 'Montelukast + levocetirizine',
      salt: 'Montelukast and levocetirizine',
      maker: _quillbark,
      form: DosageForm.tablet,
      strength: '10 mg + 5 mg',
      pack: 'Strip of 10 tablets',
      mrp: 142,
      price: 117.9,
      needsRx: true,
      batches: [shelf.batch('QLT6300', months: 10, qty: 7)],
      maxPerOrder: 6,
      about:
          'An allergy tablet with two medicines. Montelukast calms swelling in the airways and '
          'levocetirizine eases sneezing and itching.',
      uses: ['Hay fever (allergic rhinitis)', 'Dust and pollen allergy', 'Sneezing and runny nose'],
      howToUse: 'Take in the evening, with or without food, as your doctor prescribed.',
      sideEffects: ['Drowsiness', 'Headache', 'Dry mouth', 'Stomach pain'],
      warnings: [
        'It can affect mood. Call your doctor about bad dreams, low mood or agitation.',
        'Get help at once for any thought of harming yourself.',
        'It does not treat a sudden asthma attack. Keep your reliever inhaler with you.',
        'It can make you sleepy. Do not drive or drink alcohol after taking it.',
        'Tell your doctor about kidney disease, or if you are pregnant or breastfeeding.',
      ],
      look: _magenta,
      barcode: '8900638407160',
      sold: 470,
      daysOnSale: 81,
    ),
    shelf.product(
      id: 'salbutamol-inhaler',
      name: 'Salbutamol inhaler',
      salt: 'Salbutamol',
      maker: _brindaro,
      form: DosageForm.inhaler,
      strength: '100 mcg/puff',
      pack: 'Inhaler of 200 puffs',
      mrp: 104,
      price: 93.6,
      needsRx: true,
      batches: [
        shelf.batch('BLS5742', months: 13, qty: 24),
        shelf.batch('BLS1350', months: 20, qty: 30),
      ],
      maxPerOrder: 3,
      about:
          'A reliever inhaler that opens the airways within minutes when you feel wheezy or short '
          'of breath. The counter shows how many puffs are left.',
      uses: ['Sudden wheezing', 'Asthma attacks', 'Breathlessness in COPD'],
      howToUse:
          'Shake it, breathe out, then press as you breathe in slowly, and hold your breath for a '
          'few seconds. Your pharmacist can show you how, and your doctor sets the number of '
          'puffs.',
      sideEffects: ['Shaky hands', 'Fast heartbeat', 'Headache', 'Muscle cramps'],
      warnings: [
        'If your usual puffs do not help, or do not last, get emergency help at once.',
        'Needing it more often means your asthma is not under control. See your doctor.',
        'Keep using your preventer inhaler if you were given one.',
        'Tell your doctor about heart disease, high blood pressure or an overactive thyroid.',
      ],
      storage: _can,
      look: _sky,
      barcode: '8900851875203',
      sold: 350,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'budesonide-inhaler',
      name: 'Budesonide inhaler',
      salt: 'Budesonide',
      maker: _brindaro,
      form: DosageForm.inhaler,
      strength: '200 mcg/puff',
      pack: 'Inhaler of 200 puffs',
      mrp: 432,
      price: 376,
      needsRx: true,
      batches: [shelf.batch('BLS1518', months: 16, qty: 19)],
      lowAt: 6,
      maxPerOrder: 3,
      about:
          'A preventer inhaler with a small amount of steroid. Used every day, it calms swelling '
          'in the airways and makes attacks less likely.',
      uses: ['Preventing asthma attacks', 'Long-term asthma control'],
      howToUse:
          'Use it every day as your doctor prescribed, even when you feel well. Rinse your mouth '
          'with water and spit it out after each use.',
      sideEffects: ['Hoarse voice', 'Sore throat', 'White patches in the mouth', 'Cough'],
      warnings: [
        'It does not work in a sudden attack. Keep your reliever inhaler with you.',
        'Do not stop it without asking your doctor, even if you feel better.',
        'Tell your doctor if you have a chest infection, or have ever had TB.',
        'Tell your doctor if you are pregnant or breastfeeding.',
      ],
      storage: _can,
      look: _russet,
      barcode: '8900851146860',
      sold: 160,
      daysOnSale: 78,
    ),
  ];
}

List<Product> _antibiotics(_Shelf shelf) {
  final azithromycin = shelf.product(
    id: 'azithromycin-500',
    name: 'Azithromycin 500',
    salt: 'Azithromycin',
    maker: _kolvanta,
    form: DosageForm.tablet,
    strength: '500 mg',
    pack: 'Strip of 5 tablets',
    mrp: 124.5,
    price: 108.3,
    needsRx: true,
    batches: [
      shelf.batch('KVP1214', months: 14, qty: 40),
      shelf.batch('KVP8408', months: 21, qty: 46),
    ],
    lowAt: 12,
    maxPerOrder: 3,
    about:
        'Azithromycin is an antibiotic for infections caused by bacteria. '
        'It keeps working in the body for some days after the course ends.',
    uses: ['Throat and sinus infections', 'Chest infections', 'Skin infections'],
    howToUse:
        'Take at the same time each day, exactly as your doctor prescribed, and finish the course. '
        'Taking it after food can ease an upset stomach.',
    sideEffects: ['Loose stools', 'Nausea', 'Stomach pain', 'Vomiting'],
    warnings: [
      'It does not work on colds or flu. Never use what is left from an earlier illness.',
      'Tell your doctor first if you have a heart rhythm problem or liver disease.',
      'Do not take it if you are allergic to azithromycin, erythromycin or clarithromycin.',
      'Leave at least 2 hours between this and an antacid.',
    ],
    look: _coral,
    barcode: '8900412485827',
    sold: 610,
    daysOnSale: 84,
  );
  final coAmoxiclav = shelf.product(
    id: 'amoxicillin-clavulanate-625',
    name: 'Amoxicillin + clavulanate 625',
    salt: 'Amoxicillin and clavulanic acid',
    maker: _quillbark,
    form: DosageForm.tablet,
    strength: '500 mg + 125 mg',
    pack: 'Strip of 10 tablets',
    mrp: 196,
    price: 166.6,
    needsRx: true,
    batches: [
      shelf.batch('QLT4400', months: 9, qty: 36),
      shelf.batch('QLT9814', months: 15, qty: 40),
    ],
    lowAt: 12,
    maxPerOrder: 3,
    about:
        'A penicillin antibiotic with clavulanic acid, which helps it work on bacteria that can '
        'resist amoxicillin alone.',
    uses: [
      'Sinus and ear infections',
      'Chest infections',
      'Skin and dental infections',
      'Urine infections',
    ],
    howToUse:
        'Take at the start of a meal, at evenly spaced times, exactly as your doctor prescribed. '
        'Finish the full course even if you feel better.',
    sideEffects: ['Loose stools', 'Nausea', 'Thrush', 'Skin rash'],
    warnings: [
      'Do not take it if you are allergic to penicillin or a similar antibiotic.',
      'Get emergency help for hives, a swollen face or trouble breathing.',
      'Tell your doctor if you have ever had jaundice or liver trouble.',
      'Call your doctor about severe or bloody diarrhoea, yellow skin or dark urine.',
      'Do not save or share leftover tablets. That helps bacteria become resistant.',
    ],
    storage: 'Store below 25°C in a dry place. Keep the tablets in the strip until you take them.',
    look: _leaf,
    barcode: '8900638398574',
    sold: 440,
    daysOnSale: 82,
  );
  return [
    shelf.product(
      id: 'amoxicillin-500',
      name: 'Amoxicillin 500',
      salt: 'Amoxicillin',
      maker: _brindaro,
      form: DosageForm.capsule,
      strength: '500 mg',
      pack: 'Strip of 10 capsules',
      mrp: 78.5,
      price: 70.6,
      needsRx: true,
      batches: [
        shelf.batch('BLS5425', months: 11, qty: 45),
        shelf.batch('BLS7616', months: 18, qty: 60),
      ],
      lowAt: 15,
      maxPerOrder: 4,
      about:
          'Amoxicillin is a penicillin antibiotic that kills the bacteria behind many common '
          'infections. It does not work on colds or flu.',
      uses: [
        'Throat and ear infections',
        'Chest infections',
        'Dental infections',
        'Urine infections',
      ],
      howToUse:
          'Take at evenly spaced times, with or without food, exactly as your doctor prescribed. '
          'Finish the full course even if you feel better.',
      sideEffects: ['Loose stools', 'Nausea', 'Skin rash', 'Vomiting'],
      warnings: [
        'Do not take it if you are allergic to penicillin or a similar antibiotic.',
        'Get emergency help for hives, a swollen face or trouble breathing.',
        'Call your doctor about severe or bloody diarrhoea.',
        'Do not save or share leftover capsules. That helps bacteria become resistant.',
      ],
      look: _maroon,
      barcode: '8900851104099',
      sold: 520,
      daysOnSale: 84,
    ),
    azithromycin,
    shelf.substitute(
      azithromycin,
      id: 'azithromycin-500-vellaroy',
      maker: _vellaroy,
      mrp: 104,
      price: 83.2,
      batches: [shelf.batch('VHC4174', months: 17, qty: 38)],
      look: _teal,
      barcode: '8900764880226',
      sold: 285,
      daysOnSale: 67,
    ),
    coAmoxiclav,
    shelf.substitute(
      coAmoxiclav,
      id: 'amoxicillin-clavulanate-625-suryanil',
      maker: _suryanil,
      mrp: 184,
      price: 132.5,
      batches: [shelf.batch('SRM9110', months: 13, qty: 48)],
      look: _cobalt,
      barcode: '8900527523049',
      sold: 330,
      daysOnSale: 65,
    ),
    shelf.product(
      id: 'cefixime-200',
      name: 'Cefixime 200',
      salt: 'Cefixime',
      maker: _brindaro,
      form: DosageForm.tablet,
      strength: '200 mg',
      pack: 'Strip of 10 tablets',
      mrp: 104.5,
      price: 88.8,
      schedule: Schedule.h1,
      batches: [
        shelf.shortDated('BLS2288', days: 18, qty: 8),
        shelf.batch('BLS3038', months: 14, qty: 42),
      ],
      maxPerOrder: 3,
      about:
          'Cefixime is a cephalosporin antibiotic for infections caused by bacteria. '
          'It does not work on colds or flu.',
      uses: ['Urine infections', 'Throat and ear infections', 'Typhoid'],
      howToUse:
          'Take with or without food, exactly as your doctor prescribed. Finish the full course '
          'even if you feel better.',
      sideEffects: ['Loose stools', 'Stomach pain', 'Nausea', 'Gas'],
      warnings: [
        'Tell your doctor if you have ever reacted to a cephalosporin or a penicillin.',
        'Get emergency help for hives, a swollen face or trouble breathing.',
        'Call your doctor about severe or bloody diarrhoea.',
        'Tell your doctor if you have kidney disease.',
        'Do not save or share leftover tablets. That helps bacteria become resistant.',
      ],
      look: _indigo,
      barcode: '8900851315631',
      sold: 255,
      daysOnSale: 80,
    ),
  ];
}

List<Product> _skinAndEyes(_Shelf shelf) => [
  shelf.product(
    id: 'clotrimazole-cream-15',
    name: 'Clotrimazole cream',
    salt: 'Clotrimazole',
    maker: _merrowyn,
    form: DosageForm.cream,
    strength: '1%',
    pack: 'Tube of 15 g',
    mrp: 48,
    price: 42.2,
    batches: [
      shelf.batch('MWC3846', months: 15, qty: 35),
      shelf.batch('MWC4918', months: 23, qty: 30),
    ],
    maxPerOrder: 4,
    about: 'An antifungal cream that clears common fungal skin infections and eases the itching.',
    uses: ['Ringworm', "Athlete's foot", 'Fungal rash in skin folds'],
    howToUse:
        'Wash and dry the area well, then rub in a thin layer as the label says. Keep going for '
        'the full time on the label, even after the rash clears.',
    sideEffects: ['Mild burning or stinging', 'Redness where applied'],
    warnings: [
      'For the skin only. Keep it away from the eyes and mouth.',
      'Do not add a steroid cream unless a doctor says so. It can make the rash spread.',
      'See a doctor if the rash is no better in 2 weeks, or keeps coming back.',
      'Ask a doctor first if you are pregnant, or want to use it on a baby.',
    ],
    look: _cobalt,
    barcode: '8900946568119',
    sold: 380,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'moisturiser-lotion-200',
    name: 'Moisturising lotion',
    salt: 'Glycerin and shea butter',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '200 ml',
    pack: 'Bottle of 200 ml',
    mrp: 295,
    price: 236,
    batches: [shelf.batch('MWC2467', months: 24, qty: 40)],
    maxPerOrder: 4,
    gst: 18,
    about: 'A light daily lotion that softens dry skin without feeling sticky.',
    uses: ['Dry skin', 'Rough elbows and heels', 'Everyday moisturiser'],
    howToUse:
        'Smooth onto clean skin, ideally just after a bath while it is still slightly damp. Use it '
        'as often as you like.',
    warnings: [
      'For the skin only. Keep it out of the eyes.',
      'Stop using it if your skin turns red or itchy.',
    ],
    storage: 'Store below 30°C, away from direct sunlight.',
    look: _jade,
    barcode: '8900946373942',
    sold: 470,
    featured: true,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'calamine-lotion-100',
    name: 'Calamine lotion',
    salt: 'Calamine and zinc oxide',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '100 ml',
    pack: 'Bottle of 100 ml',
    mrp: 102,
    price: 86.7,
    batches: [shelf.batch('MWC9867', months: 18, qty: 8)],
    lowAt: 8,
    maxPerOrder: 4,
    about: 'The familiar pink lotion that cools and calms itchy or irritated skin.',
    uses: ['Prickly heat', 'Insect bites', 'Mild sunburn', 'Itchy rashes'],
    howToUse:
        'Shake well and dab onto the skin with clean cotton. Let it dry, and repeat as the label '
        'says.',
    sideEffects: ['Dry skin'],
    warnings: [
      'For the skin only. Do not put it on open wounds, or in the eyes or mouth.',
      'See a doctor if a rash spreads, blisters or looks infected.',
    ],
    look: _rose,
    barcode: '8900946120485',
    sold: 195,
    daysOnSale: 76,
  ),
  shelf.product(
    id: 'sunscreen-spf50-50',
    name: 'Sunscreen SPF 50',
    salt: 'Zinc oxide and UV filters',
    maker: _merrowyn,
    form: DosageForm.cream,
    strength: 'SPF 50 PA+++',
    pack: 'Tube of 50 g',
    mrp: 425,
    price: 339,
    batches: [shelf.batch('MWC5019', months: 22, qty: 24)],
    lowAt: 6,
    maxPerOrder: 4,
    gst: 18,
    about: 'A light sunscreen that shields the skin from both UVA and UVB rays.',
    uses: ['Preventing sunburn', 'Preventing tanning', 'Everyday sun protection'],
    howToUse:
        'Put on a generous layer 15 to 20 minutes before you go out. Put on more every 2 hours, '
        'and after sweating or swimming.',
    warnings: [
      'Keep it out of the eyes. Rinse with water if it gets in.',
      'Stop using it if a rash appears.',
      'Keep babies under 6 months in the shade instead of using sunscreen.',
    ],
    storage: 'Store below 30°C. Do not leave it in a hot car.',
    look: _honey,
    barcode: '8900946504964',
    sold: 58,
    featured: true,
    daysOnSale: 26,
  ),
  shelf.product(
    id: 'eye-drops-10',
    name: 'Lubricating eye drops',
    salt: 'Carboxymethylcellulose',
    maker: _quillbark,
    form: DosageForm.drops,
    strength: '0.5%',
    pack: 'Bottle of 10 ml',
    mrp: 124,
    price: 102.9,
    batches: [
      shelf.batch('QLT6132', months: 12, qty: 28),
      shelf.batch('QLT7073', months: 19, qty: 30),
    ],
    maxPerOrder: 4,
    about: 'Artificial tears that moisten and soothe dry, tired eyes.',
    uses: ['Dry eyes', 'Dryness from long screen use', 'Irritation from dust or wind'],
    howToUse:
        'Wash your hands, tilt your head back and let a drop fall inside the lower eyelid, as the '
        'label says. Take out contact lenses first.',
    sideEffects: ['Blurred vision for a few minutes', 'Mild stinging'],
    warnings: [
      'Throw the bottle away 1 month after opening, even if some is left.',
      'Do not touch the tip to your eye, and never share the bottle.',
      'Do not drive until your sight is clear.',
      'See a doctor for eye pain, discharge, lasting redness or a change in vision.',
    ],
    storage: 'Store below 25°C, away from light. Keep the cap tightly closed.',
    look: _sky,
    barcode: '8900638786814',
    sold: 420,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'ketoconazole-shampoo-100',
    name: 'Ketoconazole shampoo',
    salt: 'Ketoconazole',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '2%',
    pack: 'Bottle of 100 ml',
    mrp: 238,
    price: 190.4,
    batches: [shelf.batch('MWC9170', months: 20, qty: 22)],
    lowAt: 6,
    maxPerOrder: 4,
    about: 'An antifungal shampoo that clears the yeast behind dandruff and a flaky, itchy scalp.',
    uses: ['Dandruff', 'Itchy, flaky scalp', 'Seborrhoeic dermatitis'],
    howToUse:
        'Massage into a wet scalp, leave it on for the time shown on the label, then rinse well. '
        'Use it on the days the label or your doctor says.',
    sideEffects: ['Scalp irritation', 'Dry hair'],
    warnings: [
      'Keep it out of the eyes. Rinse well with water if it gets in.',
      'Do not use it on broken or swollen skin.',
      'See a doctor if your scalp is no better in 4 weeks.',
    ],
    look: _violet,
    barcode: '8900946615004',
    sold: 135,
    daysOnSale: 58,
  ),
];

List<Product> _vitamins(_Shelf shelf) {
  final calcium = shelf.product(
    id: 'calcium-d3-500',
    name: 'Calcium + D3 500',
    salt: 'Calcium carbonate and cholecalciferol (vitamin D3)',
    maker: _quillbark,
    form: DosageForm.tablet,
    strength: '500 mg + 250 IU',
    pack: 'Strip of 15 tablets',
    mrp: 158,
    price: 134.3,
    batches: [],
    lowAt: 20,
    maxPerOrder: 8,
    about:
        'Calcium with vitamin D3, which helps the body take the calcium in. '
        'Both are needed for strong bones and teeth.',
    uses: ['Low calcium', 'Weak or thinning bones', 'Extra need in pregnancy or later life'],
    howToUse: 'Take with or just after food, as the label says or your doctor advises.',
    sideEffects: ['Constipation', 'Gas', 'Bloating'],
    warnings: [
      'Leave at least 4 hours between this and a thyroid tablet.',
      'Leave at least 2 hours between this and iron or an antibiotic.',
      'Ask a doctor first if you have kidney disease, kidney stones or high calcium.',
      'Count the calcium and vitamin D in your other supplements too.',
    ],
    look: _violet,
    barcode: '8900638281227',
    sold: 880,
    daysOnSale: 84,
  );
  return [
    shelf.product(
      id: 'vitamin-d3-60k',
      name: 'Vitamin D3 60K',
      salt: 'Cholecalciferol (vitamin D3)',
      maker: _vellaroy,
      form: DosageForm.capsule,
      strength: '60000 IU',
      pack: 'Strip of 4 capsules',
      mrp: 118,
      price: 94.4,
      fromYears: 18,
      batches: [
        shelf.batch('VHC6901', months: 13, qty: 55),
        shelf.batch('VHC6321', months: 21, qty: 60),
      ],
      lowAt: 15,
      maxPerOrder: 2,
      about:
          'High-strength vitamin D3 for people who are low in it. '
          'Vitamin D helps the body take in calcium and keep bones strong.',
      uses: ['Low vitamin D', 'Weak bones', 'Bone and muscle pain from low vitamin D'],
      howToUse:
          'This is a high strength, not a daily vitamin. Take it only on the days your doctor or '
          'pharmacist advises, after a meal with some fat in it.',
      sideEffects: ['Constipation', 'Nausea'],
      warnings: [
        'Never take it every day. Too much raises calcium and can harm the kidneys.',
        'Ask a doctor first if you have kidney disease, kidney stones or high calcium.',
        'Not for children, or in pregnancy, unless a doctor has prescribed it.',
        'Check your other supplements for vitamin D before you add this one.',
        'Thirst, vomiting or confusion can mean too much calcium. See a doctor at once.',
      ],
      look: _honey,
      barcode: '8900764147244',
      sold: 690,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'vitamin-c-500',
      name: 'Vitamin C 500',
      salt: 'Ascorbic acid (vitamin C)',
      maker: _kolvanta,
      form: DosageForm.tablet,
      strength: '500 mg',
      pack: 'Strip of 15 chewable tablets',
      mrp: 24.8,
      price: 21.8,
      batches: [
        shelf.batch('KVP9545', months: 14, qty: 120),
        shelf.batch('KVP2062', months: 20, qty: 130),
      ],
      lowAt: 35,
      maxPerOrder: 8,
      about:
          'An orange chewable tablet with vitamin C, which the body needs for healthy gums and skin.',
      uses: ['Low vitamin C', 'Healthy gums and skin', 'Everyday supplement'],
      howToUse:
          'Chew well after food, as the label says. Rinse your mouth with water afterwards, '
          'because it is acidic and can wear down teeth.',
      sideEffects: ['Upset stomach', 'Heartburn', 'Loose stools from large amounts'],
      warnings: [
        'Ask a doctor first if you have had kidney stones, or have too much iron in the blood.',
        'Large amounts can upset some blood sugar meters. Ask us if you have diabetes.',
        'Do not take more than the label says. A supplement does not replace fruit.',
      ],
      look: _tangerine,
      barcode: '8900412896210',
      sold: 1620,
      featured: true,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'multivitamin-30',
      name: 'Daily multivitamin',
      salt: 'Multivitamins and minerals',
      maker: _vellaroy,
      form: DosageForm.tablet,
      strength: '13 vitamins, 9 minerals',
      pack: 'Bottle of 30 tablets',
      mrp: 285,
      price: 228,
      batches: [
        shelf.batch('VHC6088', months: 16, qty: 35),
        shelf.batch('VHC2830', months: 23, qty: 40),
      ],
      maxPerOrder: 4,
      about: 'A month of tablets with 13 vitamins and 9 minerals, to fill small gaps in your diet.',
      uses: ['Filling gaps in your diet', 'Recovery after illness', 'Everyday supplement'],
      howToUse: 'Take with a meal and a glass of water, as the label says.',
      sideEffects: ['Mild nausea', 'Constipation', 'Bright yellow urine, which is harmless'],
      warnings: [
        'Do not take more than the label says. Too much of some vitamins is harmful.',
        'Keep it away from children. The iron in it can poison a small child.',
        'Ask a doctor first if you are pregnant or take a blood thinner.',
        'Leave at least 4 hours between this and a thyroid tablet.',
      ],
      look: _maroon,
      barcode: '8900764534396',
      sold: 560,
      featured: true,
      daysOnSale: 84,
    ),
    shelf.product(
      id: 'zinc-20',
      name: 'Zinc 20',
      salt: 'Zinc sulphate',
      maker: _brindaro,
      form: DosageForm.tablet,
      strength: '20 mg',
      pack: 'Strip of 10 dispersible tablets',
      mrp: 36,
      price: 30.6,
      batches: [
        shelf.batch('BLS8472', months: 15, qty: 60),
        shelf.batch('BLS8282', months: 22, qty: 50),
      ],
      lowAt: 15,
      maxPerOrder: 5,
      about:
          'Zinc tablets that dissolve in water. '
          'Given along with ORS, zinc helps children get over diarrhoea sooner.',
      uses: ['Diarrhoea in children, with ORS', 'Low zinc'],
      howToUse:
          'Dissolve in a spoon of clean water. Your doctor or pharmacist will tell you how much to '
          'give and for how many days, so finish the course even after the diarrhoea stops.',
      sideEffects: ['Nausea', 'Vomiting', 'Metallic taste'],
      warnings: [
        'Keep giving ORS as well. Zinc does not replace lost fluids.',
        'Take a child who is very sleepy, or has blood in the stool, to a doctor at once.',
        'Leave at least 2 hours between this and iron, calcium or an antibiotic.',
      ],
      look: _slate,
      barcode: '8900851374935',
      sold: 340,
      daysOnSale: 84,
    ),
    calcium,
    shelf.substitute(
      calcium,
      id: 'calcium-d3-500-vellaroy',
      maker: _vellaroy,
      mrp: 108,
      price: 84.2,
      batches: [shelf.batch('VHC2546', months: 18, qty: 64)],
      look: _magenta,
      barcode: '8900764680505',
      sold: 530,
      daysOnSale: 63,
    ),
    shelf.product(
      id: 'b-complex-20',
      name: 'Vitamin B complex',
      salt: 'B vitamins with vitamin C',
      maker: _vellaroy,
      form: DosageForm.capsule,
      strength: 'With vitamin C 150 mg',
      pack: 'Strip of 20 capsules',
      mrp: 52,
      price: 44.2,
      batches: [
        shelf.shortDated('VHC6327', days: 55, qty: 16),
        shelf.batch('VHC9278', months: 17, qty: 75),
      ],
      lowAt: 20,
      maxPerOrder: 6,
      about:
          'B vitamins help the body turn food into energy. '
          'They also help keep the mouth, skin and nerves healthy.',
      uses: ['Mouth ulcers', 'Low B vitamins', 'Weakness after illness'],
      howToUse: 'Swallow with water after a meal, as the label says.',
      sideEffects: ['Bright yellow urine, which is harmless', 'Mild nausea'],
      warnings: [
        'See a doctor about a mouth ulcer that lasts more than 2 weeks.',
        'Do not take more than the label says. Too much vitamin B6 can harm the nerves.',
        'Tell the lab that you take it. Biotin can change some blood test results.',
      ],
      look: _plum,
      barcode: '8900764447870',
      sold: 740,
      daysOnSale: 80,
    ),
  ];
}

List<Product> _firstAid(_Shelf shelf) => [
  shelf.product(
    id: 'bandage-roll',
    name: 'Crepe bandage',
    salt: 'Cotton crepe bandage',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '10 cm × 4 m',
    pack: '1 roll with clips',
    mrp: 210,
    price: 168,
    batches: [shelf.batch('MWC4224', months: 30, qty: 44)],
    maxPerOrder: 6,
    about:
        'A stretchy cotton bandage that supports a sprain and holds a dressing in place. It can be '
        'washed.',
    uses: [
      'Sprains and strains',
      'Holding a dressing in place',
      'Support for ankle, knee or wrist',
    ],
    howToUse:
        'Wrap from below the sore part upwards, each turn covering half of the last one. It should '
        'feel firm, not tight.',
    warnings: [
      'Loosen it at once if fingers or toes turn cold, blue, numb or swollen.',
      'Do not put it straight onto an open wound. Use a clean dressing first.',
      'See a doctor if you cannot put weight on it. It may be a fracture.',
    ],
    storage: 'Keep clean and dry. Wash by hand in cool water and dry flat.',
    look: _teal,
    barcode: '8900946946139',
    sold: 275,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'antiseptic-liquid-100',
    name: 'Antiseptic liquid',
    salt: 'Chlorhexidine and cetrimide',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '0.3% + 3%',
    pack: 'Bottle of 100 ml',
    mrp: 68,
    price: 59.8,
    batches: [
      shelf.batch('MWC3141', months: 18, qty: 40),
      shelf.batch('MWC8026', months: 27, qty: 36),
    ],
    lowAt: 12,
    maxPerOrder: 6,
    about:
        'An antiseptic for cleaning cuts and grazes. Always mix it with water before you use it.',
    uses: ['Cleaning cuts and grazes', 'Insect bites', 'Before a dressing'],
    howToUse:
        'Mix with clean water in the amount shown on the label. Dab it on with clean cotton and '
        'let the skin dry.',
    sideEffects: ['Skin irritation', 'Allergic rash (rare)'],
    warnings: [
      'Never use it on the skin without water, and keep it out of the eyes and ears.',
      'Do not swallow it. If someone does, get medical help at once.',
      'Wash an animal bite with soap and water for 15 minutes, then see a doctor that day.',
      'See a doctor for a deep or dirty wound, or a burn.',
    ],
    storage: 'Store below 30°C in its own bottle, out of reach of children.',
    look: _leaf,
    barcode: '8900946206103',
    sold: 640,
    featured: true,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'adhesive-bandages-20',
    name: 'Adhesive bandages',
    salt: 'Washproof adhesive bandages',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: 'Washproof',
    pack: 'Box of 20 strips',
    mrp: 58,
    price: 49.3,
    batches: [shelf.batch('MWC9589', months: 29, qty: 70)],
    lowAt: 15,
    about: 'Washproof strips with a soft pad that keep small cuts clean while they heal.',
    uses: ['Small cuts', 'Grazes', 'Shoe blisters'],
    howToUse:
        'Clean and dry the skin, then stick one on without touching the pad. Change it every day, '
        'or sooner if it gets dirty.',
    warnings: [
      'Not for deep, infected or heavily bleeding wounds. See a doctor for those.',
      'Take it off if the skin around it turns red or itchy.',
    ],
    storage: 'Store in a cool, dry place.',
    look: _coral,
    barcode: '8900946404219',
    sold: 510,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'povidone-iodine-ointment-20',
    name: 'Povidone iodine ointment',
    salt: 'Povidone iodine',
    maker: _kolvanta,
    form: DosageForm.cream,
    strength: '5%',
    pack: 'Tube of 20 g',
    mrp: 72,
    price: 61.2,
    batches: [shelf.batch('KVP1237', months: 16, qty: 33)],
    maxPerOrder: 5,
    about: 'An iodine antiseptic that kills germs on the skin and helps keep small wounds clean.',
    uses: ['Cuts and grazes', 'Minor burns', 'Small wounds'],
    howToUse:
        'Clean the wound and put on a thin layer. Cover it if you need to, and repeat as the label '
        'says.',
    sideEffects: ['Skin irritation', 'Brown stains on skin and clothes'],
    warnings: [
      'Do not use it if you are allergic to iodine or have a thyroid condition.',
      'Ask a doctor first in pregnancy, while breastfeeding or for a newborn.',
      'Do not use it on deep wounds or large burns. See a doctor.',
    ],
    look: _russet,
    barcode: '8900412574392',
    sold: 360,
    daysOnSale: 82,
  ),
  shelf.product(
    id: 'cotton-roll-100',
    name: 'Absorbent cotton',
    salt: 'Absorbent cotton wool',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '100 g',
    pack: 'Roll of 100 g',
    mrp: 82,
    price: 65.6,
    batches: [shelf.batch('MWC8802', months: 28, qty: 38)],
    maxPerOrder: 5,
    about: 'Soft cotton wool for cleaning the skin and padding a dressing.',
    uses: ['Cleaning around a wound', 'Applying antiseptic', 'Padding a dressing'],
    howToUse: 'Tear off what you need with clean, dry hands and throw it away after one use.',
    warnings: [
      'It is not sterile. Do not leave loose cotton in an open wound, where it can stick.',
      'Do not push it deep into the ear or nose.',
    ],
    storage: 'Keep in the closed pack in a clean, dry place.',
    look: _navy,
    barcode: '8900946977188',
    sold: 225,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'first-aid-kit',
    name: 'Home first aid kit',
    salt: 'First aid supplies',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '32 items',
    pack: 'Box of 32 items',
    mrp: 499,
    price: 399,
    batches: [shelf.batch('MWC1955', months: 20, qty: 3)],
    lowAt: 4,
    maxPerOrder: 3,
    about:
        'Bandages, gauze, tape, antiseptic wipes, scissors and tweezers in one box, for small '
        'injuries at home or on the road.',
    uses: ['Cuts and grazes', 'Sprains', 'Travel and the car'],
    howToUse:
        'Keep it where any adult can reach it quickly. Check it every few months and replace '
        'anything used or out of date.',
    warnings: [
      'It does not replace medical care. For a serious injury, get emergency help.',
      'Keep the scissors and tweezers away from small children.',
    ],
    storage: 'Store in a cool, dry place.',
    look: _crimson,
    barcode: '8900946928715',
    sold: 64,
    daysOnSale: 74,
  ),
];

// Infant formula and feeding bottles are missing on purpose: Indian law bans promoting them.
List<Product> _babyAndMother(_Shelf shelf) => [
  shelf.product(
    id: 'baby-wipes-72',
    name: 'Baby wipes',
    salt: 'Water-based wipes with aloe vera',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: '72 wipes',
    pack: 'Pack of 72 wipes',
    mrp: 199,
    price: 149,
    batches: [shelf.batch('MWC7782', months: 17, qty: 60)],
    lowAt: 15,
    maxPerOrder: 8,
    gst: 18,
    about:
        'Thick, soft wipes for delicate skin, made with water and aloe vera. No alcohol or '
        'perfume.',
    uses: ['Diaper changes', 'Cleaning hands and face', 'Travel'],
    howToUse:
        'Wipe gently from front to back and let the skin dry before a fresh diaper. Close the lid '
        'so the rest stay moist.',
    warnings: ['Stop using them if a rash appears.', 'Do not flush them. They block drains.'],
    storage: 'Store below 30°C with the lid closed.',
    look: _aqua,
    barcode: '8900946682051',
    sold: 830,
    featured: true,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'diaper-pants-m-34',
    name: 'Baby diaper pants',
    salt: 'Absorbent diaper pants',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: 'Medium, 7 to 12 kg',
    pack: 'Pack of 34',
    mrp: 499,
    price: 399,
    batches: [shelf.batch('MWC1411', months: 30, qty: 26)],
    lowAt: 8,
    maxPerOrder: 4,
    about:
        'Pull-up diapers with a soft waistband and a core that keeps wetness away from the skin.',
    uses: ['Day and night', 'Babies who crawl or walk'],
    howToUse:
        'Pull them up like pants, and tear the sides to take them off. Change every few hours and '
        'straight after a stool.',
    warnings: [
      'Change them often. A wet diaper left on can cause a rash.',
      'Keep the plastic pack away from babies. It can suffocate them.',
    ],
    storage: 'Store in a dry place.',
    look: _cobalt,
    barcode: '8900946201542',
    sold: 245,
    daysOnSale: 77,
  ),
  shelf.product(
    id: 'diaper-rash-cream-50',
    name: 'Diaper rash cream',
    salt: 'Zinc oxide',
    maker: _merrowyn,
    form: DosageForm.cream,
    strength: '10%',
    pack: 'Tube of 50 g',
    mrp: 185,
    price: 157.25,
    batches: [],
    lowAt: 6,
    maxPerOrder: 4,
    about: 'A zinc oxide cream that soothes sore skin and keeps wetness off it.',
    uses: ['Diaper rash', 'Chafed skin', 'Protecting delicate skin'],
    howToUse:
        'Clean and dry the skin, then spread a layer over the red area at each diaper change, as '
        'the label says.',
    sideEffects: ['Mild skin irritation (rare)'],
    warnings: [
      'For the skin only. Keep it away from the eyes and mouth.',
      'See a doctor if there are blisters or pus, or the rash is no better in 3 days.',
    ],
    look: _rose,
    barcode: '8900946174181',
    sold: 120,
    daysOnSale: 72,
  ),
  shelf.product(
    id: 'paracetamol-drops-15',
    name: 'Paracetamol drops',
    salt: 'Paracetamol',
    maker: _vellaroy,
    form: DosageForm.drops,
    strength: '100 mg/ml',
    pack: 'Bottle of 15 ml with dropper',
    mrp: 34,
    price: 30.6,
    batches: [shelf.batch('VHC6506', months: 12, qty: 32)],
    maxPerOrder: 2,
    about: 'Paracetamol for babies, measured in small drops. It brings down fever and eases pain.',
    uses: ['Fever in babies', 'Pain after a vaccine', 'Teething pain'],
    howToUse:
        "Use only the dropper in the pack. The right amount depends on your baby's weight, so ask "
        'your doctor or pharmacist before the first dose.',
    sideEffects: ['Nausea', 'Skin rash (rare)'],
    warnings: [
      'The drops are stronger than the syrup. Never measure one like the other.',
      'Too much can badly damage the liver. Do not give more than you were told.',
      'Do not give them with any other medicine that contains paracetamol.',
      'Take a baby under 3 months with a fever to a doctor straight away.',
    ],
    storage: 'Store below 30°C, away from light. Do not freeze.',
    look: _indigo,
    barcode: '8900764483922',
    sold: 305,
    daysOnSale: 82,
  ),
  shelf.product(
    id: 'saline-nasal-drops-10',
    name: 'Saline nasal drops',
    salt: 'Sodium chloride',
    maker: _vellaroy,
    form: DosageForm.drops,
    strength: '0.65%',
    pack: 'Bottle of 10 ml',
    mrp: 48,
    price: 40.8,
    batches: [shelf.batch('VHC5091', months: 19, qty: 45)],
    lowAt: 12,
    maxPerOrder: 6,
    about: 'Gentle salt water drops that loosen dried mucus in a small, blocked nose.',
    uses: ['Blocked nose in babies', 'Dry or crusty nose', 'Colds'],
    howToUse:
        'Lay your baby down, let the drops fall into each nostril as the label says, and wipe away '
        'the loosened mucus.',
    sideEffects: ['Sneezing', 'Mild stinging'],
    warnings: [
      'Keep one bottle for one person, and do not touch the nose with the tip.',
      'See a doctor if your baby breathes fast, feeds poorly or has a fever.',
      'Once open, use it within the time on the label.',
    ],
    look: _teal,
    barcode: '8900764326175',
    sold: 370,
    daysOnSale: 78,
  ),
  shelf.product(
    id: 'iron-folic-acid',
    name: 'Iron + folic acid',
    salt: 'Ferrous fumarate and folic acid',
    maker: _brindaro,
    form: DosageForm.tablet,
    strength: '152 mg + 1.5 mg',
    pack: 'Strip of 15 tablets',
    mrp: 105,
    price: 89.2,
    batches: [shelf.batch('BLS5774', months: 15, qty: 48)],
    lowAt: 12,
    maxPerOrder: 4,
    about:
        'Iron and folic acid, which the body uses to make red blood cells. Both matter more in '
        'pregnancy.',
    uses: ['Low iron (anaemia)', 'Pregnancy', 'After childbirth'],
    howToUse:
        'Take with water, after food if it upsets your stomach, as your doctor or the label says. '
        'Leave a gap between this and tea, coffee or milk.',
    sideEffects: ['Constipation', 'Black stools, which are harmless', 'Nausea', 'Stomach pain'],
    warnings: [
      'Keep it away from children. An iron overdose can kill a small child.',
      'If you are pregnant, take the amount your doctor or health worker advises.',
      'Leave at least 2 hours between this and calcium, antacids or an antibiotic.',
      'Leave at least 4 hours between this and a thyroid tablet.',
      'Do not take it if you have too much iron, or need regular blood transfusions.',
    ],
    look: _maroon,
    barcode: '8900851574182',
    sold: 18,
    daysOnSale: 12,
  ),
  shelf.product(
    id: 'sanitary-pads-xl-14',
    name: 'Sanitary pads XL',
    salt: 'Ultra-thin sanitary pads',
    maker: _merrowyn,
    form: DosageForm.care,
    strength: 'XL, 290 mm',
    pack: 'Pack of 14 pads',
    mrp: 180,
    price: 153,
    batches: [shelf.batch('MWC1594', months: 28, qty: 50)],
    lowAt: 12,
    maxPerOrder: 8,
    gst: 0,
    about: 'Thin, absorbent pads with wings and a soft cover, for heavier days and nights.',
    uses: ['Periods', 'Heavy flow', 'Overnight protection'],
    howToUse:
        'Stick the pad to your underwear and fold the wings under. Change it every 4 to 6 hours, '
        'even on lighter days.',
    warnings: [
      'Wrap used pads and put them in the bin. Do not flush them.',
      'See a doctor if you soak a pad every hour, or bleed for more than 7 days.',
    ],
    storage: 'Store in a clean, dry place.',
    look: _magenta,
    barcode: '8900946242118',
    sold: 620,
    daysOnSale: 84,
  ),
];

List<Product> _devices(_Shelf shelf) => [
  shelf.product(
    id: 'digital-thermometer',
    name: 'Digital thermometer',
    salt: 'Digital thermometer',
    maker: _ostrelle,
    form: DosageForm.device,
    strength: 'Flexible tip',
    pack: '1 thermometer with case',
    mrp: 245,
    price: 184,
    batches: [shelf.batch('OSD9701', months: 30, qty: 35)],
    lowAt: 8,
    maxPerOrder: 3,
    about:
        'A thermometer with a soft, flexible tip that beeps when the reading is ready. Battery '
        'included.',
    uses: ['Checking for fever', 'Following a fever at home'],
    howToUse:
        'Clean the tip, place it under the tongue or arm and wait for the beep. An underarm '
        'reading is usually a little lower than one from the mouth.',
    warnings: [
      'See a doctor for a fever above 39.4°C (103°F), or one that lasts more than 3 days.',
      'Take a baby under 3 months with 38°C (100.4°F) or more to a doctor straight away.',
      'Clean the tip after every use.',
    ],
    storage: 'Keep in its case, away from heat and water.',
    look: _cobalt,
    barcode: '8900375255512',
    sold: 290,
    featured: true,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'bp-monitor',
    name: 'BP monitor',
    salt: 'Upper-arm blood pressure monitor',
    maker: _ostrelle,
    form: DosageForm.device,
    strength: 'Cuff for 22 to 32 cm',
    pack: '1 monitor with arm cuff',
    mrp: 2290,
    price: 1649,
    batches: [shelf.batch('OSD2956', months: 30, qty: 12)],
    lowAt: 3,
    maxPerOrder: 2,
    about:
        'An automatic monitor for the upper arm. It shows blood pressure and pulse in big numbers '
        'and remembers past readings.',
    uses: ['Checking blood pressure at home', 'Seeing how treatment is working'],
    howToUse:
        'Sit quietly for 5 minutes, rest your arm at heart level and press start. Write the '
        'readings down for your doctor.',
    warnings: [
      'Do not change or stop a medicine because of a home reading. Talk to your doctor.',
      'Get emergency help for 180/120 or more with chest pain, weakness or breathlessness.',
      'It can be wrong if your heartbeat is irregular, or the cuff does not fit your arm.',
    ],
    storage:
        'Keep dry and away from heat. Take the batteries out if you will not use it for months.',
    look: _slate,
    barcode: '8900375652946',
    sold: 74,
    featured: true,
    daysOnSale: 84,
  ),
  shelf.product(
    id: 'glucometer-kit',
    name: 'Glucometer kit',
    salt: 'Blood glucose meter',
    maker: _ostrelle,
    form: DosageForm.device,
    strength: '10 strips included',
    pack: '1 meter with strips and lancets',
    mrp: 999,
    price: 739,
    batches: [shelf.batch('OSD7749', months: 18, qty: 14)],
    lowAt: 4,
    maxPerOrder: 2,
    about:
        'A meter that shows your blood sugar in seconds from a small drop of blood. '
        'The box has 10 strips, 10 lancets and a finger pricker.',
    uses: ['Checking blood sugar at home', 'Tracking diabetes'],
    howToUse:
        'Wash and dry your hands, fit a new lancet and strip, and prick the side of a fingertip. '
        'Write down the reading and the time for your doctor.',
    warnings: [
      'Use only Ostrelle test strips with this meter.',
      'Below 70 mg/dl is low. Have some sugar at once and check again in 15 minutes.',
      'Never share lancets or the finger pricker.',
      'Do not change your medicine because of one reading. Talk to your doctor.',
    ],
    storage: 'Store at 4 to 30°C, away from damp. Keep the strips in their closed container.',
    look: _tangerine,
    barcode: '8900375902461',
    sold: 92,
    daysOnSale: 83,
  ),
  shelf.product(
    id: 'pulse-oximeter',
    name: 'Pulse oximeter',
    salt: 'Fingertip pulse oximeter',
    maker: _ostrelle,
    form: DosageForm.device,
    strength: 'Fingertip',
    pack: '1 oximeter with lanyard',
    mrp: 1490,
    price: 1049,
    batches: [shelf.batch('OSD8137', months: 30, qty: 9)],
    lowAt: 3,
    maxPerOrder: 2,
    about:
        'A small clip for the fingertip that shows your blood oxygen and pulse in a few seconds.',
    uses: [
      'Checking oxygen during a chest illness',
      'Long-term lung conditions',
      'Checking your pulse',
    ],
    howToUse:
        'Warm your hands, sit still and clip it onto a finger without nail polish. Wait until the '
        'number settles.',
    warnings: [
      'If it stays below 94%, call a doctor at once, unless your doctor set a lower level.',
      'If you are short of breath, get help whatever the number says.',
      'Cold hands, movement, nail polish and darker skin can all affect the reading.',
    ],
    storage:
        'Keep dry and away from heat. Take the batteries out if you will not use it for months.',
    look: _plum,
    barcode: '8900375233091',
    sold: 4,
    daysOnSale: 6,
  ),
  shelf.product(
    id: 'nebuliser',
    name: 'Nebuliser',
    salt: 'Compressor nebuliser',
    maker: _ostrelle,
    form: DosageForm.device,
    strength: 'Compressor',
    pack: '1 machine with adult and child masks',
    mrp: 1990,
    price: 1492,
    batches: [shelf.batch('OSD5469', months: 29, qty: 8)],
    lowAt: 3,
    maxPerOrder: 2,
    about:
        'A compressor that turns liquid medicine into a fine mist you breathe in through a mask.',
    uses: ['Asthma', 'COPD', 'Wheezing in children'],
    howToUse:
        'Put in only the medicine your doctor prescribed, sit upright and breathe normally until '
        'the mist stops. Wash and air-dry the cup and mask after every use.',
    warnings: [
      'Never put in tap water, oils or home remedies.',
      'If breathing is no easier afterwards, get emergency help.',
      'Do not share the mask or cup.',
    ],
    storage: 'Keep clean, dry and covered.',
    look: _aqua,
    barcode: '8900375591184',
    sold: 31,
    daysOnSale: 60,
  ),
];

/// For inhalers and sprays, which hold their medicine under pressure.
const _can =
    'Store below 30°C, away from sunlight and flames. '
    'Do not pierce or burn the can, even when it is empty.';
