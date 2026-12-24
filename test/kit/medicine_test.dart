import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/art/category_art.dart';
import 'package:pillion/core/art/medicine_art.dart';
import 'package:pillion/core/art/prescription_art.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart';
// ignore: implementation_imports, the handwriting has to match this table, which is not public.
import 'package:pillion_core/src/seed/demo_people.dart' show samplePrescriptions;

import '../support/shots.dart';

Widget host(Widget child, {bool still = false, Brightness mode = Brightness.light}) => MaterialApp(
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
Future<Uint8List> pixels(WidgetTester tester, Widget art) async {
  await tester.pumpWidget(host(RepaintBoundary(key: const ValueKey('art'), child: art)));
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

/// Share of pixels that are not see-through.
double inked(Uint8List rgba) {
  var seen = 0;
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] > 0) seen++;
  }
  return seen * 4 / rgba.length;
}

void main() {
  setUpAll(loadFonts);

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

    testWidgets('a name decides what a device or a care product looks like', (tester) async {
      Future<Uint8List> of(DosageForm form, String name) => pixels(tester, art(form, hint: name));

      final names = {
        DosageForm.device: [
          'Digital thermometer', 'BP monitor', 'Glucometer kit', 'Pulse oximeter', 'Nebuliser', //
        ],
        DosageForm.care: [
          'Hand wash', 'Crepe bandage', 'Baby wipes', 'Adhesive plaster', 'Antiseptic liquid', //
          'First aid kit', 'Diaper pants', 'Sanitary pads', 'Sunscreen SPF 50',
        ],
        DosageForm.injection: ['Insulin pen', 'Vitamin B12 vial'],
      };
      for (final MapEntry(key: form, value: names) in names.entries) {
        final looks = [for (final name in names) await of(form, name)];
        for (var i = 0; i < looks.length; i++) {
          for (var j = i + 1; j < looks.length; j++) {
            expect(looks[i], isNot(equals(looks[j])), reason: '${names[i]} and ${names[j]}');
          }
        }
      }
      expect(
        await of(DosageForm.device, 'Fever thermometer'),
        await of(DosageForm.device, 'Digital thermometer'),
      );
    });

    testWidgets('a name that gives no clue gets a plain box', (tester) async {
      final stick = await pixels(tester, art(DosageForm.device, hint: 'Walking stick'));
      final brace = await pixels(tester, art(DosageForm.care, hint: 'Knee cap'));
      expect(stick, brace);
    });

    testWidgets('tablets sold loose come in a jar', (tester) async {
      final strip = await pixels(tester, art(DosageForm.tablet, hint: 'Zinc strip of 10'));
      final jar = await pixels(tester, art(DosageForm.tablet, hint: 'Zinc bottle of 60'));
      expect(strip, isNot(equals(jar)));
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

    testWidgets('neighbours differ and the same product never does', (tester) async {
      final looks = [
        for (var seed = 0; seed < 6; seed++)
          await pixels(tester, art(DosageForm.syrup, seed: seed)),
      ];
      expect({for (final look in looks) Object.hashAll(look)}.length, greaterThan(3));
      expect(await pixels(tester, art(DosageForm.syrup, seed: 2)), looks[2]);
    });

    test('the seed of an id is the same on every phone', () {
      expect(MedicineArt.seedOf('paracetamol-650'), 516219683);
      expect(MedicineArt.seedOf(''), 7);
    });

    testWidgets('a shelf draws each pack once', (tester) async {
      await tester.pumpWidget(
        host(Wrap(children: [for (var i = 0; i < 9; i++) MedicineTile(product: product())])),
      );
      expect(imageCache.currentSize, 1);
    });

    testWidgets('it moves once, comes to rest where it began, then waits', (tester) async {
      for (final form in DosageForm.values) {
        final rest = await pixels(
          tester,
          KeyedSubtree(key: ValueKey(form), child: art(form, seed: 1, alive: true)),
        );
        await tester.pump(const Duration(milliseconds: 1500));
        expect(await snap(tester), isNot(equals(rest)), reason: '$form should be moving');
        await tester.pump(const Duration(milliseconds: 1600));
        expect(await snap(tester), rest, reason: '$form should be back at rest');
        await tester.pump(const Duration(milliseconds: 2500));
        expect(await snap(tester), rest, reason: '$form should still be resting');
      }
    });

    testWidgets('it holds still when motion is reduced', (tester) async {
      await tester.pumpWidget(host(art(DosageForm.drops, alive: true), still: true));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('TEMP edges', (tester) async {
    final kinds = <String, (DosageForm, String?)>{
      'strip': (DosageForm.tablet, null), 'capsules': (DosageForm.capsule, null),
      'jar': (DosageForm.tablet, 'bottle'), 'capsuleJar': (DosageForm.capsule, 'bottle'),
      'syrup': (DosageForm.syrup, null), 'cream': (DosageForm.cream, null),
      'drops': (DosageForm.drops, null), 'pen': (DosageForm.injection, 'pen'),
      'vial': (DosageForm.injection, 'vial'), 'inhaler': (DosageForm.inhaler, null),
      'sachet': (DosageForm.sachet, null), 'spray': (DosageForm.spray, null),
      'thermometer': (DosageForm.device, 'thermometer'), 'pressure': (DosageForm.device, 'bp monitor'),
      'glucose': (DosageForm.device, 'glucometer'), 'oximeter': (DosageForm.device, 'oximeter'),
      'nebuliser': (DosageForm.device, 'nebuliser'), 'pump': (DosageForm.care, 'lotion'),
      'roll': (DosageForm.care, 'bandage'), 'wipes': (DosageForm.care, 'wipes'),
      'plaster': (DosageForm.care, 'plaster'), 'bottle': (DosageForm.care, 'antiseptic'),
      'kit': (DosageForm.care, 'first aid kit'), 'diapers': (DosageForm.care, 'diapers'),
      'pads': (DosageForm.care, 'pads'), 'carton': (DosageForm.care, 'zzz'),
    };
    const n = 100;
    for (final MapEntry(key: name, value: (form, hint)) in kinds.entries) {
      final worst = {'left': 0, 'top': 0, 'right': 0, 'bottom': 0};
      final long = {'left': 0, 'top': 0, 'right': 0, 'bottom': 0};
      var least = 1.0, most = 0.0;
      for (var seed = 0; seed < 60; seed++) {
        final px = await pixels(tester, art(form, hint: hint, seed: seed * 7919, size: n * 1.0));
        final share = inked(px);
        if (share < least) least = share;
        if (share > most) most = share;
        int alpha(int x, int y) => px[(y * n + x) * 4 + 3];
        void side(String name, int Function(int) at) {
          var count = 0;
          for (var i = 0; i < n; i++) {
            final v = at(i);
            if (v > worst[name]!) worst[name] = v;
            if (v > 40) count++;
          }
          if (count > long[name]!) long[name] = count;
        }
        side('left', (i) => alpha(0, i));
        side('right', (i) => alpha(n - 1, i));
        side('top', (i) => alpha(i, 0));
        side('bottom', (i) => alpha(i, n - 1));
      }
      // ignore: avoid_print
      print('EDGE ${name.padRight(12)} ink ${least.toStringAsFixed(2)}-${most.toStringAsFixed(2)}  alpha $worst  px $long');
    }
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
          final badge = tester.getRect(find.byType(RxBadge));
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
        final flying = tester.getSize(find.byType(RxBadge).first);
        final well = tester.getSize(
          find.ancestor(of: find.byType(RxBadge).first, matching: find.byType(DecoratedBox)).first,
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
    test('reads the number from a photo reference', () {
      expect(SamplePrescription.numberOf('sample:2'), 2);
      expect(SamplePrescription.numberOf('blob_8f2c'), isNull);
      expect(SamplePrescription.numberOf('sample:'), isNull);
    });

    testWidgets('names the medicines the demo dispenses for it', (tester) async {
      final semantics = tester.ensureSemantics();
      final db = buildDemoWorld(DateTime.now()).db;
      for (final MapEntry(key: photo, value: sample) in samplePrescriptions.entries) {
        final number = SamplePrescription.numberOf(photo)!;
        await tester.pumpWidget(host(SamplePrescription(number: number)));
        final label = tester.getSemantics(find.byType(SamplePrescription)).label;
        expect(label, contains(sample.doctor));
        for (final id in sample.packs.keys) {
          expect(label, contains(db.get(Col.products, id).name.toLowerCase()), reason: photo);
        }
      }
      semantics.dispose();
    });

    testWidgets('three different sheets', (tester) async {
      final looks = [
        for (var i = 1; i < 4; i++)
          await pixels(tester, SizedBox(width: 150, child: SamplePrescription(number: i))),
      ];
      expect(looks[0], isNot(equals(looks[1])));
      expect(looks[1], isNot(equals(looks[2])));
      expect(looks[0], isNot(equals(looks[2])));
    });

    testWidgets('is 3 by 4 when it may choose and fills the box when it may not', (tester) async {
      await tester.pumpWidget(
        host(const SizedBox(width: 150, child: SamplePrescription(number: 1))),
      );
      expect(tester.getSize(find.byType(SamplePrescription)), const Size(150, 200));
      final thumbnail = await pixels(
        tester,
        const SizedBox.square(dimension: 56, child: SamplePrescription(number: 1)),
      );
      expect(inked(thumbnail), 1);
    });
  });
}
