import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/category_art.dart';
import 'package:pharmacy/core/art/medicine_art.dart';
import 'package:pharmacy/core/art/prescription_art.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
// ignore: implementation_imports, the handwriting has to match this table, which is not public.
import 'package:pharmacy_core/src/seed/demo_people.dart' show samplePrescriptions;

import '../support/shots.dart';

Widget host(Widget child, {Key? key, bool still = false, Brightness mode = Brightness.light}) =>
    MaterialApp(
      key: key,
      theme: buildTheme(Role.customer, mode),
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: page!,
      ),
      home: Scaffold(body: Center(child: child)),
    );

Product product({
  String id = 'paracetamol-650',
  String name = 'Paracetamol 650',
  DosageForm form = DosageForm.tablet,
  String pack = 'Strip of 15 tablets',
  int a = 0xFF087F5B,
  int b = 0xFFFFD45E,
  int stock = 20,
  bool rx = false,
}) => Product(
  id: id,
  name: name,
  salt: name,
  maker: 'Quillbark Labs',
  categoryId: 'pain-fever',
  form: form,
  pack: pack,
  mrp: Money.of(50),
  price: Money.of(45),
  colorA: a,
  colorB: b,
  needsRx: rx,
  batches: [StockBatch(batchNo: 'QB1', expiry: DateTime(2099), qty: stock)],
  createdAt: DateTime(2026),
);

/// The pixels of [art] on its own.
Future<Uint8List> pixels(
  WidgetTester tester,
  Widget art, {
  Brightness mode = Brightness.light,
}) async {
  await tester.pumpWidget(
    host(
      key: ValueKey(mode),
      mode: mode,
      RepaintBoundary(key: const ValueKey('art'), child: art),
    ),
  );
  return snap(tester);
}

Future<Uint8List> snap(WidgetTester tester) async {
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('art')));
  return (await tester.runAsync(() async {
    final image = await box.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

/// Share of pixels a person would see change between two pictures.
double apart(Uint8List one, Uint8List other) {
  var changed = 0;
  for (var i = 0; i < one.length; i += 4) {
    var most = 0;
    for (var c = 0; c < 4; c++) {
      most = math.max(most, (one[i + c] - other[i + c]).abs());
    }
    if (most > 32) changed++;
  }
  return changed * 4 / one.length;
}

/// Share of the outline that can hardly be told from the [card] behind it.
double lost(Uint8List rgba, Color card) {
  final side = math.sqrt(rgba.length / 4).round();
  final outline = <int>{};
  for (var line = 0; line < side; line++) {
    final across = [for (var i = 0; i < side; i++) line * side + i];
    final down = [for (var i = 0; i < side; i++) i * side + line];
    for (final run in [across, down]) {
      final solid = run.where((at) => rgba[at * 4 + 3] > 250);
      if (solid.isNotEmpty) outline.addAll([solid.first, solid.last]);
    }
  }
  bool faint(int at) => [
    (rgba[at * 4], card.r),
    (rgba[at * 4 + 1], card.g),
    (rgba[at * 4 + 2], card.b),
  ].every((channel) => (channel.$1 - channel.$2 * 255).abs() < 14);
  return outline.where(faint).length / outline.length;
}

/// Share of pixels that are not see-through.
double inked(Uint8List rgba) {
  var seen = 0;
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] > 0) seen++;
  }
  return seen * 4 / rgba.length;
}

/// A form and a name for every picture there is.
const everything = [
  (DosageForm.tablet, 'Paracetamol 650, strip of 15'),
  (DosageForm.tablet, 'Multivitamin, bottle of 30'),
  (DosageForm.capsule, 'Omeprazole 20, strip of 10'),
  (DosageForm.capsule, 'Fish oil, jar of 60'),
  (DosageForm.syrup, 'Cough syrup'),
  (DosageForm.cream, 'Clotrimazole cream'),
  (DosageForm.drops, 'Eye drops'),
  (DosageForm.injection, 'Insulin pen'),
  (DosageForm.injection, 'Vitamin B12 vial'),
  (DosageForm.inhaler, 'Salbutamol inhaler'),
  (DosageForm.sachet, 'Oral rehydration salts'),
  (DosageForm.spray, 'Nasal spray'),
  (DosageForm.device, 'Digital thermometer'),
  (DosageForm.device, 'BP monitor'),
  (DosageForm.device, 'Glucometer kit'),
  (DosageForm.device, 'Pulse oximeter'),
  (DosageForm.device, 'Nebuliser'),
  (DosageForm.device, 'Walking stick'),
  (DosageForm.care, 'Hand wash'),
  (DosageForm.care, 'Crepe bandage'),
  (DosageForm.care, 'Baby wipes'),
  (DosageForm.care, 'Adhesive plasters'),
  (DosageForm.care, 'Antiseptic liquid'),
  (DosageForm.care, 'Home first aid kit'),
  (DosageForm.care, 'Baby diaper pants'),
  (DosageForm.care, 'Sanitary pads'),
];

/// The "Rx" that a tile wears, as large as it is drawn.
final _mark = find.ancestor(of: find.text('Rx'), matching: find.byType(Container));

void main() {
  setUpAll(loadFonts);
  setUp(() => imageCache.clear());

  Widget art(DosageForm form, {String? hint, int seed = 0, double size = 80, bool alive = false}) =>
      MedicineArt(
        form: form,
        a: const Color(0xFF2554D0),
        b: const Color(0xFFFFB899),
        hint: hint,
        seed: seed,
        size: size,
        alive: alive,
      );

  group('MedicineArt', () {
    testWidgets('every product in the shop has a picture at every size', (tester) async {
      final shelf = buildDemoWorld(DateTime.now()).db.all(Col.products);
      expect(shelf.length, greaterThan(50));
      for (final size in const [16.0, 40.0, 72.0]) {
        for (final p in shelf) {
          final seen = inked(await pixels(tester, MedicineArt.product(p, size: size)));
          expect(seen, inInclusiveRange(0.12, 0.95), reason: '${p.name} at $size');
        }
      }
    });

    testWidgets('a name decides which picture, and each is its own', (tester) async {
      final looks = {
        for (final (form, name) in everything) name: await pixels(tester, art(form, hint: name)),
      };
      for (final MapEntry(key: one, value: look) in looks.entries) {
        for (final MapEntry(key: other, value: second) in looks.entries) {
          if (one == other) continue;
          expect(apart(look, second), greaterThan(0.05), reason: '$one and $other');
        }
      }
      expect(
        await pixels(tester, art(DosageForm.device, hint: 'Fever thermometer')),
        looks['Digital thermometer'],
      );
    });

    testWidgets('a name that gives no clue gets a plain box', (tester) async {
      final stick = await pixels(tester, art(DosageForm.device, hint: 'Walking stick'));
      final brace = await pixels(tester, art(DosageForm.care, hint: 'Knee cap'));
      expect(stick, brace);
    });

    testWidgets('an order line and a reminder look like the product', (tester) async {
      final p = product();
      final line = OrderLine(
        productId: p.id,
        name: p.name,
        pack: p.pack,
        form: p.form,
        colorA: p.colorA,
        colorB: p.colorB,
        qty: 1,
        price: p.price,
        mrp: p.mrp,
      );
      final reminder = Reminder(
        id: 'rem_1',
        userId: 'usr_1',
        medicine: p.name,
        form: p.form,
        times: const [480],
        startsOn: DateTime(2026),
        productId: p.id,
        colorA: p.colorA,
        colorB: p.colorB,
        createdAt: DateTime(2026),
      );
      final look = await pixels(tester, MedicineArt.product(p));
      expect(await pixels(tester, MedicineArt.line(line)), look);
      expect(await pixels(tester, MedicineArt.reminder(reminder)), look);
    });

    testWidgets('neighbours differ, and nothing runs over the edge', (tester) async {
      for (final (form, name) in everything) {
        final looks = <Uint8List>[];
        for (var seed = 0; seed < 8; seed++) {
          final look = await pixels(tester, art(form, hint: name, seed: seed));
          for (var i = 0; i < 80; i++) {
            for (final at in [i, 79 * 80 + i, i * 80, i * 80 + 79]) {
              expect(look[at * 4 + 3], lessThan(60), reason: '$name, seed $seed, is cut off');
            }
          }
          if (looks.every((other) => apart(look, other) > 0.012)) looks.add(look);
        }
        expect(looks.length, greaterThan(3), reason: '$name looks the same too often');
      }
    });

    testWidgets('white and black packs do not melt into a card', (tester) async {
      for (final mode in Brightness.values) {
        final card = Pal.of(Role.customer, mode).surface;
        for (final (form, name) in everything) {
          for (final pack in const [Color(0xFFFFFFFF), Color(0xFF000000)]) {
            final look = await pixels(
              tester,
              MedicineArt(form: form, a: pack, b: pack, hint: name, size: 80),
              mode: mode,
            );
            expect(lost(look, card), lessThan(0.04), reason: '$name in $pack, ${mode.name}');
          }
        }
      }
    });

    testWidgets('the same product always looks the same', (tester) async {
      final once = await pixels(tester, art(DosageForm.syrup, seed: 2));
      await tester.pumpWidget(const SizedBox());
      imageCache.clear();
      expect(await pixels(tester, art(DosageForm.syrup, seed: 2)), once);
    });

    test('the seed of an id is the same on every phone', () {
      expect(MedicineArt.seedOf('paracetamol-650'), 988080152);
      expect(MedicineArt.seedOf(''), 7);
    });

    testWidgets('a shelf draws each pack once', (tester) async {
      await tester.pumpWidget(
        host(Wrap(children: [for (var i = 0; i < 9; i++) MedicineTile(product: product())])),
      );
      expect(imageCache.currentSize, 1);
    });

    testWidgets('it moves once, comes to rest where it began, then waits', (tester) async {
      for (final (form, name) in everything) {
        final rest = await pixels(
          tester,
          KeyedSubtree(
            key: ValueKey(name),
            child: art(form, hint: name, seed: 1, alive: true),
          ),
        );
        var moved = 0.0;
        for (var i = 0; i < 9; i++) {
          await tester.pump(Duration(milliseconds: i == 0 ? 1100 : 200));
          moved = math.max(moved, apart(rest, await snap(tester)));
        }
        expect(moved, greaterThan(0.003), reason: '$name should move');
        await tester.pump(const Duration(milliseconds: 400));
        expect(await snap(tester), rest, reason: '$name should be back at rest');
        await tester.pump(const Duration(milliseconds: 3100));
        expect(await snap(tester), rest, reason: '$name should still be resting');
      }
    });

    testWidgets('it holds still when motion is reduced', (tester) async {
      await tester.pumpWidget(host(art(DosageForm.drops, alive: true), still: true));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('MedicineTile', () {
    testWidgets('says when a prescription is needed', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(MedicineTile(product: product(rx: true))));
      expect(find.bySemanticsLabel('Prescription needed'), findsOneWidget);
      await tester.pumpWidget(host(MedicineTile(product: product())));
      expect(find.bySemanticsLabel('Prescription needed'), findsNothing);
      semantics.dispose();
    });

    testWidgets('says when it is out of stock', (tester) async {
      await tester.pumpWidget(host(MedicineTile(product: product(stock: 0))));
      expect(find.text('Out of stock'), findsOneWidget);
      await tester.pumpWidget(host(MedicineTile(product: product())));
      expect(find.text('Out of stock'), findsNothing);
    });

    testWidgets('fits its marks at any size and any text size', (tester) async {
      for (final text in const [1.0, 2.0, 3.0]) {
        usePhone(tester, text: text);
        for (final size in const [40.0, 56.0, 96.0, 160.0, 300.0]) {
          await tester.pumpWidget(
            host(MedicineTile(product: product(stock: 0, rx: true), size: size)),
          );
          expect(tester.takeException(), isNull, reason: '$size at text scale $text');
          final tile = tester.getRect(find.byType(MedicineTile));
          expect(tile.size, Size.square(size));
          final badge = tester.getRect(_mark.first);
          expect(tile.contains(badge.topLeft) && tile.contains(badge.bottomRight), isTrue);
          expect(badge.width, lessThan(size * 0.62), reason: 'the pack must stay visible');
        }
      }
    });

    testWidgets('sits in a list that measures its children', (tester) async {
      await tester.pumpWidget(
        host(
          IntrinsicHeight(
            child: Row(
              children: [
                MedicineTile(product: product()),
                MedicineArt.product(product()),
                CategoryArt(CategoryArt.keys.first),
                const RxBadge(),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    test('its well is always pale in light and deep in dark', () {
      for (var hue = 0; hue < 360; hue += 15) {
        for (final (saturation, lightness) in const [
          (1.0, 0.5), (0.7, 0.2), (0.9, 0.9), (0.0, 0.0), (0.0, 1.0), //
        ]) {
          final colour = HSLColor.fromAHSL(1, hue.toDouble(), saturation, lightness).toColor();
          final p = product(a: colour.toARGB32(), b: colour.toARGB32());
          expect(MedicineTile.wellOf(p, Brightness.light).computeLuminance(), greaterThan(0.55));
          expect(MedicineTile.wellOf(p, Brightness.dark).computeLuminance(), lessThan(0.13));
        }
      }
    });

    testWidgets('flies as a square and settles where it should', (tester) async {
      final p = product(rx: true);
      Widget page(double size, Alignment at) => Scaffold(
        body: Align(
          alignment: at,
          child: MedicineTile(product: p, size: size, hero: true),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Role.customer, Brightness.light),
          home: page(80, Alignment.bottomLeft),
        ),
      );
      expect(tester.widget<Hero>(find.byType(Hero)).tag, 'product-paracetamol-650');

      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => page(240, Alignment.topCenter)));
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final flying = tester.getSize(_mark.first);
        final well = tester.getSize(
          find.ancestor(of: _mark.first, matching: find.byType(DecoratedBox)).first,
        );
        expect(flying.isEmpty, isFalse);
        expect(well.width, moreOrLessEquals(well.height, epsilon: 0.01));
      }
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(MedicineTile)), const Size.square(240));
      // One print for each end of the flight and none for the sizes in between.
      expect(imageCache.currentSize, 2);
    });

    testWidgets('does not fly when motion is reduced', (tester) async {
      await tester.pumpWidget(host(MedicineTile(product: product(), hero: true), still: true));
      expect(find.byType(Hero), findsNothing);
      expect(find.byType(MedicineArt), findsOneWidget);
    });
  });

  testWidgets('RxBadge is easy to read in every role and theme', (tester) async {
    for (final mode in Brightness.values) {
      for (final role in Role.values) {
        final pal = Pal.of(role, mode);
        for (final (front, back) in [
          (pal.info, pal.infoSoft),
          (pal.ink, pal.surface),
          (pal.surface, pal.muted), // the ribbon
        ]) {
          final a = front.computeLuminance(), b = back.computeLuminance();
          expect((math.max(a, b) + 0.05) / (math.min(a, b) + 0.05), greaterThan(4.5));
        }
      }
    }
  });

  testWidgets('RxBadge grows with the text beside it', (tester) async {
    await tester.pumpWidget(host(const RxBadge(height: 20)));
    expect(tester.getSize(find.byType(RxBadge)).height, 20);
    usePhone(tester, text: 2);
    await tester.pumpWidget(host(const RxBadge(height: 20)));
    expect(tester.getSize(find.byType(RxBadge)).height, 40);
  });

  group('CategoryArt', () {
    test('has a picture for every category in the shop', () {
      final shelves = buildDemoWorld(DateTime.now()).db.all(Col.categories);
      expect(shelves, isNotEmpty);
      for (final shelf in shelves) {
        expect(CategoryArt.keys, contains(shelf.art), reason: shelf.name);
      }
      expect(
        CategoryArt.keys,
        unorderedEquals([
          'tablet', 'capsule', 'syrup', 'cream', 'drops', 'inhaler', 'sachet', 'spray', //
          'device', 'care', 'baby', 'heart', 'stomach', 'shield', 'leaf', 'firstaid',
        ]),
      );
    });

    testWidgets('draws every key inside its box', (tester) async {
      final looks = <int>{};
      for (final key in CategoryArt.keys) {
        final rgba = await pixels(tester, CategoryArt(key, size: 60));
        expect(inked(rgba), inInclusiveRange(0.2, 0.95), reason: key);
        looks.add(Object.hashAll(rgba));
      }
      expect(looks.length, CategoryArt.keys.length);
    });

    testWidgets('does not melt into a card when it has no well', (tester) async {
      for (final mode in Brightness.values) {
        final card = Pal.of(Role.customer, mode).surface;
        for (final key in CategoryArt.keys) {
          final look = await pixels(tester, CategoryArt(key, size: 80), mode: mode);
          expect(lost(look, card), lessThan(0.04), reason: '$key, ${mode.name}');
        }
      }
    });

    testWidgets('shows a capsule for a key it does not know', (tester) async {
      expect(
        await pixels(tester, const CategoryArt('unheard-of')),
        await pixels(tester, const CategoryArt('capsule')),
      );
    });

    testWidgets('stands on a well only when it has a tint and wants one', (tester) async {
      const tint = Color(0xFFFFDDD2);
      // The middle of the left edge is inside a round well and outside every drawing.
      Future<int> edge(Widget art) async => (await pixels(tester, art))[(40 * 80 + 1) * 4 + 3];
      expect(await edge(const CategoryArt('capsule', size: 80, tint: tint)), 255);
      expect(await edge(const CategoryArt('capsule', size: 80, tint: tint, well: false)), 0);
      expect(await edge(const CategoryArt('capsule', size: 80)), 0);
      expect(CategoryArt.wellOf(tint, Brightness.light), tint);
      expect(CategoryArt.wellOf(tint, Brightness.dark).computeLuminance(), lessThan(0.06));
    });
  });

  group('SamplePrescription', () {
    test('stands in for samples only', () {
      expect(SamplePrescription.standsFor('sample:2'), isTrue);
      expect(SamplePrescription.standsFor('blob_8f2c'), isFalse);
    });

    testWidgets('names the doctor and the medicines of every record in the demo', (tester) async {
      final semantics = tester.ensureSemantics();
      final db = buildDemoWorld(DateTime.now()).db;
      Future<String> read(String photo) async {
        await tester.pumpWidget(host(SamplePrescription(photo)));
        return tester.getSemantics(find.byType(SamplePrescription)).label;
      }

      for (final MapEntry(key: photo, value: sample) in samplePrescriptions.entries) {
        final label = await read(photo);
        expect(label, contains(sample.doctor));
        for (final id in sample.packs.keys) {
          expect(label, contains(db.get(Col.products, id).name.toLowerCase()), reason: photo);
        }
      }
      final approved = db.all(Col.prescriptions).where((p) => p.status == RxStatus.approved);
      expect(approved, hasLength(greaterThan(8)));
      for (final p in approved) {
        final label = (await read(p.photos.single)).toLowerCase();
        expect(label, contains(p.doctorName.toLowerCase()));
        for (final item in p.suggested) {
          final salt = db.get(Col.products, item.productId).salt.toLowerCase();
          expect(label, contains(salt), reason: '${p.customerName}: $label');
        }
      }
      semantics.dispose();
    });

    testWidgets('draws whatever a reference says without falling over', (tester) async {
      for (final words in ['', '|', 'Dr. 😀', 'A||||', 'Dr. No|x|Tab|', 'Dr. No|1 2 3|Wq9~|§|b']) {
        await tester.pumpWidget(host(SamplePrescription('sample:$words')));
        expect(tester.takeException(), isNull, reason: words);
      }
    });

    testWidgets('three different sheets', (tester) async {
      final looks = [
        for (var i = 1; i < 4; i++)
          await pixels(tester, SizedBox(width: 150, child: SamplePrescription('sample:$i'))),
      ];
      expect(looks[0], isNot(equals(looks[1])));
      expect(looks[1], isNot(equals(looks[2])));
      expect(looks[0], isNot(equals(looks[2])));
    });

    testWidgets('is 3 by 4 when it may choose and fills the box when it may not', (tester) async {
      await tester.pumpWidget(
        host(const SizedBox(width: 150, child: SamplePrescription('sample:1'))),
      );
      expect(tester.getSize(find.byType(SamplePrescription)), const Size(150, 200));
      final thumbnail = await pixels(
        tester,
        const SizedBox.square(dimension: 56, child: SamplePrescription('sample:1')),
      );
      expect(inked(thumbnail), 1);
    });
  });
}
