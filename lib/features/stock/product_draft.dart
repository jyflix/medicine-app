import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';

// Everything behind the page on which a product is typed in: what was typed, whether it can be
// saved, and what its price is made of. Kept away from the screens, so that it can be checked on its
// own.

/// The parts of the page on which a product is typed in.
enum ProductPart {
  /// What it is: name, type, pack size, strength and category.
  basics,

  /// The MRP, the price of the shop, and the GST in it.
  price,

  /// When it runs low, how many one customer may take, and whether it belongs in the fridge.
  stock,

  /// Whether it needs one, the schedule it is on, and from which age it may be sold.
  prescription,

  /// Who makes it, what is in it, and its barcode.
  details,

  /// A photo, and the two colours of the pack.
  look,

  /// What customers read about it, and the other names they may search for.
  customers;

  /// What a product can do without is folded away until somebody opens it.
  static const more = [look, customers];
}

/// A product while somebody works on it: as it was, and as it stands on the page.
final class ProductDraft {
  ProductDraft(this.before) : now = before;

  /// A new product with nothing typed in. [number] is how many the shop has, so that packs next
  /// to each other come in different colours.
  factory ProductDraft.fresh(DateTime at, int number) => ProductDraft(
    Product(
      id: '',
      name: '',
      salt: '',
      maker: '',
      categoryId: '',
      form: DosageForm.tablet,
      pack: '',
      mrp: Money.zero,
      price: Money.zero,
      colorA: packColours[number % packColours.length].$1,
      colorB: trimColours[number * 5 % trimColours.length].$1,
      createdAt: at,
    ),
  );

  /// As it was when the page opened. Empty for a product that is being added.
  final Product before;

  /// As it stands on the page. What gets saved is [finished].
  Product now;

  bool get isNew => before.id.isEmpty;

  /// Which part of the page each stored field is on, by its name in the record.
  static const _parts = <String, ProductPart>{
    'name': ProductPart.basics,
    'form': ProductPart.basics,
    'strength': ProductPart.basics,
    'pack': ProductPart.basics,
    'categoryId': ProductPart.basics,
    'maker': ProductPart.details,
    'salt': ProductPart.details,
    'barcode': ProductPart.details,
    'colorA': ProductPart.look,
    'colorB': ProductPart.look,
    'photo': ProductPart.look,
    'mrp': ProductPart.price,
    'price': ProductPart.price,
    'gstPercent': ProductPart.price,
    'lowAt': ProductPart.stock,
    'maxPerOrder': ProductPart.stock,
    'cold': ProductPart.stock,
    'needsRx': ProductPart.prescription,
    'schedule': ProductPart.prescription,
    'fromYears': ProductPart.prescription,
    'alsoKnownAs': ProductPart.customers,
    'about': ProductPart.customers,
    'uses': ProductPart.customers,
    'howToUse': ProductPart.customers,
    'sideEffects': ProductPart.customers,
    'warnings': ProductPart.customers,
    'storage': ProductPart.customers,
  };

  /// What is typed, without stray spaces and with what follows from it.
  Product get finished {
    final code = now.barcode?.trim() ?? '';
    return now.copyWith(
      name: now.name.trim(),
      // Nobody is asked what a thermometer is made of.
      salt: now.form == DosageForm.device && before.form != DosageForm.device
          ? ''
          : now.salt.trim(),
      strength: now.strength.trim(),
      pack: now.pack.trim(),
      maker: now.maker.trim(),
      about: now.about.trim(),
      howToUse: now.howToUse.trim(),
      storage: now.storage.trim(),
      barcode: () => code.isEmpty ? null : code,
      // With a prescription the doctor decides.
      fromYears: now.needsRx ? () => null : null,
      // Prescription medicines may not be advertised.
      featured: now.featured && !now.needsRx,
    );
  }

  /// What is different, as it is written down.
  Iterable<String> get _changes {
    final was = before.toJson(), typed = finished.toJson();
    return {
      ...was.keys,
      ...typed.keys,
    }.where((key) => jsonEncode(was[key]) != jsonEncode(typed[key]));
  }

  /// The parts with something new in them.
  Set<ProductPart> get changed => {for (final key in _changes) ?_parts[key]};

  /// [latest] with what was changed here. What a colleague saved in the meantime stays.
  Product onto(Product latest) {
    final typed = finished.toJson(), merged = {...latest.toJson()};
    for (final key in _changes) {
      typed[key] == null ? merged.remove(key) : merged[key] = typed[key];
    }
    return Product.fromJson(merged);
  }

  /// Something the shop has already that looks like this new one.
  Product? twinIn(Iterable<Product> products) {
    String plain(String words) => words.trim().toLowerCase();
    if (!isNew || plain(now.name).isEmpty) return null;
    return products
        .where(
          (p) =>
              plain(p.name) == plain(now.name) &&
              (now.maker.trim().isEmpty || plain(p.maker) == plain(now.maker)) &&
              (now.pack.trim().isEmpty || plain(p.pack) == plain(now.pack)),
        )
        .firstOrNull;
  }
}

/// Says what is wrong with something typed in, in the words of a field. Null when it is fine.
abstract final class ProductChecks {
  static String? name(String typed) => typed.trim().isEmpty ? 'Enter the name' : null;

  static String? pack(String typed) => typed.trim().isEmpty ? 'Enter the pack size' : null;

  static String? category(String id, Iterable<Category> all) =>
      all.any((c) => c.id == id) ? null : 'Choose a category';

  static String? barcode(Product p, Iterable<Product> all) {
    final code = p.barcode?.trim() ?? '';
    if (code.isEmpty) return null;
    final holder = all.where((o) => o.id != p.id && o.barcode == code).firstOrNull;
    return holder == null ? null : 'Used by ${holder.name}';
  }

  // Two fields share a line, so these have to be short.

  static String? mrp(Money mrp) => !mrp.isPositive
      ? 'Add MRP'
      // A barcode scanned into this field is a very large number.
      : mrp > const Money(1000000000)
      ? 'Too high'
      : null;

  static String? price(Money price, Money mrp) => !price.isPositive
      ? 'Add price'
      : mrp.isPositive && price > mrp
      ? 'Too high'
      : null;

  static String? lowAt(int? packs) => packs == null ? '0 or more' : null;

  static String? maxPerOrder(int? packs) => packs == null || packs < 1 ? '1 or more' : null;

  /// Empty is for everybody.
  static String? fromYears(String typed) => switch (int.tryParse(typed)) {
    _ when typed.isEmpty => null,
    final years? when years >= 1 && years <= 21 => null,
    _ => 'Enter 1 to 21, or leave empty',
  };

  static String? names(List<String> names) => names.length > 20
      ? 'Up to 20 names'
      : names.any((n) => n.length > 60)
      ? 'Up to 60 letters per name'
      : null;

  /// For fields with one entry on each line.
  static String? lines(List<String> lines, int longest) => lines.length > 20
      ? 'Up to 20 lines'
      : lines.any((l) => l.length > longest)
      ? 'Up to $longest letters per line'
      : null;

  /// Whether something customers read has to be put right first.
  static bool wrongForCustomers(Product p) =>
      (names(p.alsoKnownAs) ??
          lines(p.uses, 200) ??
          lines(p.sideEffects, 200) ??
          lines(p.warnings, 300)) !=
      null;
}

/// One entry for each line that has something on it.
List<String> linesOf(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// The names in a line such as "Crocin, Dolo 650".
List<String> namesOf(String text) => [
  for (final name in text.split(','))
    if (name.trim().isNotEmpty) name.trim(),
];

/// The price that is [percent] below [mrp].
Money priceBelow(Money mrp, int percent) => mrp * ((100 - percent) / 100);

/// Where the MRP of a pack goes: what customers save, the tax, and what the shop keeps. That is only
/// known once a delivery came with its cost.
typedef PriceParts = ({Money discount, Money gst, Money? profit});

/// The parts of the price of [p]. Null while it has none that may be charged.
PriceParts? priceParts(Product p) => !p.price.isPositive || p.price > p.mrp
    ? null
    : (
        discount: p.mrp - p.price,
        gst: gstInside([(total: p.price, percent: p.gstPercent)]),
        profit: switch (p.lastCost) {
          final cost? => leftOf(p.price, cost: cost, gstPercent: p.gstPercent),
          null => null,
        },
      );

/// The strong colours of packs, for the larger part.
const packColours = [
  (0xFF087F5B, 'Green'),
  (0xFF0F9D84, 'Jade'),
  (0xFF0B7C93, 'Teal'),
  (0xFF1C84DB, 'Blue'),
  (0xFF2F52A8, 'Navy'),
  (0xFF7A4FD6, 'Violet'),
  (0xFF8A2C73, 'Plum'),
  (0xFFC92E7C, 'Pink'),
  (0xFFD0303F, 'Red'),
  (0xFFF0691B, 'Orange'),
  (0xFF9C4A1F, 'Brown'),
  (0xFF46607E, 'Slate'),
];

/// The light ones that go with them.
const trimColours = [
  (0xFFFFD45E, 'Yellow'),
  (0xFFFFB27A, 'Apricot'),
  (0xFFFFA3B5, 'Rose'),
  (0xFFFFC9E0, 'Light pink'),
  (0xFFD9C6FF, 'Lilac'),
  (0xFFA3DCFF, 'Sky'),
  (0xFFC5F1F2, 'Aqua'),
  (0xFFB8F2D8, 'Mint'),
  (0xFFE2EC86, 'Lime'),
  (0xFFFFE3D3, 'Peach'),
  (0xFFFFFFFF, 'White'),
  (0xFFD3DAE3, 'Silver'),
];

/// The name of the palette colour that is closest to [colour].
String colourName(
  int colour, {
  List<(int, String)> among = const [...packColours, ...trimColours],
}) {
  int part(int c, int shift) => (c >> shift) & 0xFF;
  int far(int other) => [16, 8, 0].fold(0, (sum, shift) {
    final d = part(colour, shift) - part(other, shift);
    return sum + d * d;
  });
  return among.reduce((a, b) => far(b.$1) < far(a.$1) ? b : a).$2;
}
