import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/category_art.dart';
import 'package:pharmacy/core/art/medicine_art.dart';
import 'package:pharmacy/core/art/prescription_art.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

Widget host(
  Widget child, {
  Key? key,
  Role role = Role.customer,
  Brightness mode = Brightness.light,
}) => MaterialApp(
  key: key,
  debugShowCheckedModeBanner: false,
  theme: buildTheme(role, mode),
  home: Scaffold(body: child),
);

/// Shows [child] on a card's surface, in a fresh app so the theme does not fade in.
Future<void> board(
  WidgetTester tester,
  String name,
  Widget child, {
  Brightness mode = Brightness.light,
  Role role = Role.customer,
}) async {
  await tester.pumpWidget(
    host(
      key: UniqueKey(),
      role: role,
      mode: mode,
      Builder(
        builder: (context) => ColoredBox(
          color: context.pal.surface,
          child: SizedBox.expand(
            child: Padding(padding: const EdgeInsets.all(8), child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await shot(tester, 'medicine_$name');
}

const forms = [
  (DosageForm.tablet, 'Paracetamol 650', 0xFF087F5B, 0xFFFFD45E),
  (DosageForm.capsule, 'Omeprazole 20', 0xFFD6336C, 0xFFFFC9DC),
  (DosageForm.tablet, 'Multivitamin Bottle of 30 tablets', 0xFFE8590C, 0xFFFFD8A8),
  (DosageForm.syrup, 'Cough syrup', 0xFFB3421E, 0xFFFFD166),
  (DosageForm.cream, 'Clotrimazole cream', 0xFF2554D0, 0xFFFFB899),
  (DosageForm.drops, 'Eye drops', 0xFF1784B8, 0xFFFFD45E),
  (DosageForm.injection, 'Insulin pen', 0xFF5B3FA8, 0xFFFFB347),
  (DosageForm.injection, 'Vitamin B12 vial', 0xFFC2255C, 0xFF7ED3C1),
  (DosageForm.inhaler, 'Salbutamol inhaler', 0xFF1F6FD0, 0xFFBCD8FF),
  (DosageForm.sachet, 'ORS orange', 0xFFF07F13, 0xFFFFE08A),
  (DosageForm.spray, 'Nasal spray', 0xFF0B8F8C, 0xFFFFC9A8),
  (DosageForm.device, 'Digital thermometer', 0xFF087F5B, 0xFFFFD45E),
  (DosageForm.device, 'BP monitor', 0xFF2554D0, 0xFF9CC5FF),
  (DosageForm.device, 'Glucometer', 0xFF34495E, 0xFFFF9F43),
  (DosageForm.care, 'Moisturiser lotion', 0xFFE07A9B, 0xFFFFE3EC),
  (DosageForm.care, 'Bandage roll', 0xFFD0492F, 0xFFF5D7B8),
  (DosageForm.care, 'Baby wipes', 0xFF4BA3C7, 0xFFD9F3FF),
  (DosageForm.care, 'Sticking plaster', 0xFFE2A36B, 0xFFF6CFA3),
  (DosageForm.care, 'Antiseptic liquid', 0xFFB5651D, 0xFF2E7D32),
  (DosageForm.device, 'Pulse oximeter', 0xFF862E9C, 0xFFFFC078),
  (DosageForm.device, 'Nebuliser', 0xFF0C8599, 0xFFC5F6FA),
  (DosageForm.care, 'Home first aid kit', 0xFFD6293E, 0xFFFFD8C2),
  (DosageForm.care, 'Baby diaper pants', 0xFF0CA678, 0xFFB2F2DD),
  (DosageForm.care, 'Sanitary pads XL', 0xFFC2255C, 0xFFFFB3D1),
  (DosageForm.care, 'Sunscreen SPF 50', 0xFFE8A200, 0xFFFFF0B3),
  (DosageForm.device, 'Walking stick', 0xFF6741D9, 0xFFFFC9A8),
  (DosageForm.capsule, 'Fish oil jar of 60 capsules', 0xFF1864AB, 0xFFFFC34D),
];

Product productOf(int i, {int stock = 20, bool rx = false}) {
  final (form, name, a, b) = forms[i];
  return Product(
    id: name.toLowerCase().replaceAll(' ', '-'),
    name: name,
    salt: name,
    maker: 'Maker',
    categoryId: 'c',
    form: form,
    pack: '',
    mrp: Money.of(50),
    price: Money.of(45),
    colorA: a,
    colorB: b,
    needsRx: rx,
    batches: [StockBatch(batchNo: 'B1', expiry: DateTime(2099), qty: stock)],
    createdAt: DateTime(2026),
  );
}

void main() {
  setUpAll(loadFonts);

  testWidgets('neighbours', (tester) async {
    usePhone(tester, size: const Size(1040, 1160), scale: 1);
    for (final (page, from) in const [0, 9, 18].indexed) {
      await board(
        tester,
        'neighbours_$page',
        Column(
          children: [
            for (final (form, name, a, b) in forms.skip(from).take(9))
              Row(
                children: [
                  for (var n = 0; n < 8; n++)
                    Padding(
                      padding: const EdgeInsets.all(3),
                      child: ColoredBox(
                        color: Color.lerp(Colors.white, Color(a), 0.12)!,
                        child: MedicineArt(
                          form: form,
                          a: Color(a),
                          b: Color(b),
                          hint: name,
                          seed: MedicineArt.seedOf('$name$n'),
                          size: 120,
                          onWell: true,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      );
    }
  });

  testWidgets('tiles', (tester) async {
    usePhone(tester, size: const Size(620, 640), scale: 2);
    for (final mode in Brightness.values) {
      await board(
        tester,
        'tiles_${mode.name}',
        mode: mode,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < 20; i++)
                  MedicineTile(product: productOf(i, rx: i % 3 == 0), size: 52),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < 20; i++)
                  MedicineTile(
                    product: productOf(i, rx: i % 4 == 0, stock: i % 5 == 1 ? 0 : 9),
                    size: 110,
                  ),
              ],
            ),
          ],
        ),
      );
    }
  });

  testWidgets('marks', (tester) async {
    for (final text in const [1.0, 2.0]) {
      usePhone(tester, size: const Size(700, 620), scale: 2, text: text);
      for (final mode in Brightness.values) {
        await board(
          tester,
          'marks_${mode.name}_${text.toInt()}',
          mode: mode,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              for (final (rx, stock) in const [(true, 9), (false, 0), (true, 0)])
                Row(
                  spacing: 10,
                  children: [
                    for (final size in const [40.0, 48.0, 56.0, 72.0, 96.0, 130.0, 170.0])
                      MedicineTile(
                        product: productOf(3, rx: rx, stock: stock),
                        size: size,
                      ),
                  ],
                ),
              Builder(
                builder: (context) => Row(
                  spacing: Gap.s,
                  children: [
                    Text('Amoxicillin 500', style: context.text.titleMedium),
                    const RxBadge(),
                  ],
                ),
              ),
            ],
          ),
        );
      }
    }
  });

  testWidgets('without a well', (tester) async {
    usePhone(tester, size: const Size(720, 420), scale: 2);
    for (final mode in Brightness.values) {
      await board(
        tester,
        'bare_${mode.name}',
        mode: mode,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (i, (form, name, a, b)) in forms.indexed)
                  MedicineArt(form: form, a: Color(a), b: Color(b), hint: name, seed: i, size: 48),
                for (final (a, b) in const [(0xFFFFFFFF, 0xFFFFFFFF), (0xFF14204A, 0xFF000000)])
                  for (final i in const [0, 2, 4, 9])
                    MedicineArt(form: forms[i].$1, a: Color(a), b: Color(b), hint: forms[i].$2),
              ],
            ),
            Wrap(
              spacing: 10,
              children: [
                for (final i in const [0, 3, 4, 10, 12, 14, 15, 16])
                  Builder(
                    builder: (context) => Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: context.pal.sunken, shape: BoxShape.circle),
                      child: MedicineArt(
                        form: forms[i].$1,
                        a: Color(forms[i].$3),
                        b: Color(forms[i].$4),
                        hint: forms[i].$2,
                        size: 40,
                        onWell: true,
                      ),
                    ),
                  ),
              ],
            ),
            Row(
              spacing: 10,
              children: [for (final art in CategoryArt.keys) CategoryArt(art, size: 32)],
            ),
          ],
        ),
      );
    }
  });

  testWidgets('hero size', (tester) async {
    usePhone(tester, size: const Size(840, 570), scale: 2);
    for (final (page, from) in const [0, 6, 12, 18, 24].indexed) {
      await board(
        tester,
        'hero_$page',
        mode: page.isOdd ? Brightness.dark : Brightness.light,
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (var i = from; i < from + 6 && i < forms.length; i++)
              MedicineTile(product: productOf(i, rx: i == 3), size: 260),
          ],
        ),
      );
    }
  });

  testWidgets('alive', (tester) async {
    usePhone(tester, size: const Size(650, 130));
    for (final (page, from) in const [0, 5, 10, 15, 20].indexed) {
      await tester.pumpWidget(
        host(
          key: ValueKey(page),
          Row(
            children: [
              for (var i = from; i < from + 5 && i < forms.length; i++)
                Padding(
                  padding: const EdgeInsets.all(3),
                  child: MedicineTile(product: productOf(i), size: 124, alive: true),
                ),
            ],
          ),
        ),
      );
      await tester.pump();
      await filmstrip(tester, 'medicine_alive_$page', [
        900, 1150, 1300, 1450, 1600, 1750, 1900, 2100, 2300, 2500, 2700, 3000, //
      ], columns: 2);
    }
  });

  testWidgets('shelf', (tester) async {
    final shelf = buildDemoWorld(DateTime.now()).db.all(Col.products).toList();
    usePhone(tester, size: const Size(1000, 880));
    for (final mode in Brightness.values) {
      await board(
        tester,
        'shelf_${mode.name}',
        mode: mode,
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final p in shelf)
              SizedBox(
                width: 81,
                child: Column(
                  children: [
                    MedicineTile(product: p, size: 81),
                    Text(p.name, maxLines: 2, style: const TextStyle(fontSize: 9)),
                  ],
                ),
              ),
          ],
        ),
      );
    }
  });

  testWidgets('categories', (tester) async {
    final shelves = buildDemoWorld(DateTime.now()).db.all(Col.categories).toList();
    usePhone(tester, size: const Size(860, 700), scale: 2);
    for (final mode in Brightness.values) {
      await board(
        tester,
        'categories_${mode.name}',
        mode: mode,
        Column(
          spacing: 14,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final (i, art) in CategoryArt.keys.indexed)
                  CategoryArt(art, size: 90, tint: Color(shelves[i % shelves.length].tint)),
              ],
            ),
            Wrap(
              spacing: 18,
              runSpacing: 14,
              children: [
                for (final c in shelves)
                  SizedBox(
                    width: 120,
                    child: Column(
                      children: [
                        CategoryArt(c.art, size: 64, tint: Color(c.tint)),
                        const SizedBox(height: 6),
                        Text(c.name, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
              ],
            ),
            Row(
              spacing: 14,
              children: [
                for (final art in CategoryArt.keys)
                  CategoryArt(art, size: 36, tint: const Color(0xFFDDF3E8)),
              ],
            ),
          ],
        ),
      );
    }
  });

  testWidgets('roles', (tester) async {
    usePhone(tester, size: const Size(1150, 90), scale: 1.4);
    for (final mode in Brightness.values) {
      for (final role in Role.values) {
        await board(
          tester,
          'role_${role.name}_${mode.name}',
          mode: mode,
          role: role,
          Row(
            spacing: 10,
            children: [
              for (final art in CategoryArt.keys) CategoryArt(art, size: 56),
              MedicineTile(product: productOf(3, rx: true, stock: 0), size: 72),
            ],
          ),
        );
      }
    }
  });

  testWidgets('prescriptions', (tester) async {
    usePhone(tester, size: const Size(600, 800), scale: 1.6);
    for (var i = 1; i < 4; i++) {
      await tester.pumpWidget(host(Center(child: SamplePrescription('sample:$i'))));
      await shot(tester, 'medicine_rx_$i');
    }
    // The papers of the demo's other customers, whose words come from their records.
    final db = buildDemoWorld(DateTime.now()).db;
    final papers = {
      for (final p in db.all(Col.prescriptions))
        for (final photo in p.photos)
          if (photo.contains('|')) photo,
    };
    await tester.pumpWidget(
      host(
        Center(
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final photo in papers) SizedBox(width: 184, child: SamplePrescription(photo)),
            ],
          ),
        ),
      ),
    );
    await shot(tester, 'medicine_rx_papers');
    await tester.pumpWidget(
      host(
        Center(
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (var i = 1; i < 4; i++) ...[
                SizedBox(width: 132, child: SamplePrescription('sample:$i')),
                SizedBox.square(dimension: 120, child: SamplePrescription('sample:$i')),
                SizedBox.square(dimension: 56, child: SamplePrescription('sample:$i')),
                SizedBox(width: 160, height: 90, child: SamplePrescription('sample:$i')),
              ],
            ],
          ),
        ),
      ),
    );
    await shot(tester, 'medicine_rx_small');
  });

  testWidgets('flight', (tester) async {
    usePhone(tester, size: const Size(300, 520));
    final product = productOf(0, rx: true);
    Widget page(double size, Alignment at, {VoidCallback? onTap}) => Scaffold(
      body: Align(
        alignment: at,
        child: GestureDetector(
          onTap: onTap,
          child: MedicineTile(product: product, size: size, hero: true, alive: onTap == null),
        ),
      ),
    );
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => page(
            84,
            const Alignment(-0.8, 0.7),
            onTap: () => Navigator.of(context).push(
              PageRouteBuilder<void>(
                transitionDuration: Motion.slow,
                pageBuilder: (_, _, _) => page(260, const Alignment(0, -0.6)),
                transitionsBuilder: (_, animation, _, child) =>
                    FadeTransition(opacity: animation, child: child),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(MedicineTile));
    await tester.pump();
    await filmstrip(tester, 'medicine_flight', [
      0, 64, 128, 192, 256, 320, 384, 448, 520, 600, //
    ], columns: 5);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await filmstrip(tester, 'medicine_flight_back', [
      0, 64, 128, 192, 256, 320, 384, 448, 520, 600, //
    ], columns: 5);
  });

  testWidgets('hard colours', (tester) async {
    const packs = [
      (0xFFFFFFFF, 0xFFFFFFFF),
      (0xFFFFF3C4, 0xFFFFFDE7),
      (0xFF9E9E9E, 0xFFD6D6D6),
      (0xFF000000, 0xFF000000),
      (0xFF14204A, 0xFF0B1026),
      (0xFFFF1744, 0xFF00E676),
    ];
    const kinds = [0, 1, 2, 3, 4, 5, 6, 9, 14, 19];
    usePhone(tester, size: const Size(940, 580), scale: 1.6);
    for (final mode in Brightness.values) {
      await board(
        tester,
        'hard_${mode.name}',
        mode: mode,
        Column(
          children: [
            for (final (a, b) in packs)
              Row(
                children: [
                  for (final i in kinds)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: MedicineTile(
                        product: productOf(i).copyWith(colorA: a, colorB: b),
                        size: 84,
                      ),
                    ),
                ],
              ),
          ],
        ),
      );
    }
  });
}
