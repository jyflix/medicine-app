import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/art/medicine_art.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart';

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
  (DosageForm.device, 'Nebuliser', 0xFF6741D9, 0xFFFFC9A8),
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

  testWidgets('big', (tester) async {
    usePhone(tester, size: const Size(1240, 840));
    for (final (page, from) in const [0, 6, 12, 18].indexed) {
      await tester.pumpWidget(
        host(
          Center(
            child: Wrap(
              spacing: 24,
              runSpacing: 24,
              children: [
                for (final (i, (form, name, a, b)) in forms.skip(from).take(6).indexed)
                  ColoredBox(
                    color: Color.lerp(Colors.white, Color(a), 0.12)!,
                    child: SizedBox.square(
                      dimension: 380,
                      child: Center(
                        child: ColoredBox(
                          color: const Color(0x08000000),
                          child: MedicineArt(
                            form: form,
                            a: Color(a),
                            b: Color(b),
                            hint: name,
                            seed: i + page * 6,
                            size: 340,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await shot(tester, 'medicine_big_$page');
    }
  });

  testWidgets('seeds', (tester) async {
    usePhone(tester, size: const Size(1200, 1300), scale: 1);
    for (final (page, from) in const [0, 10].indexed) {
      await tester.pumpWidget(
        host(
          Column(
            children: [
              for (final (form, name, a, b) in forms.skip(from).take(10))
                Row(
                  children: [
                    for (var seed = 0; seed < 9; seed++)
                      Padding(
                        padding: const EdgeInsets.all(3),
                        child: ColoredBox(
                          color: Color.lerp(Colors.white, Color(a), 0.12)!,
                          child: MedicineArt(
                            form: form,
                            a: Color(a),
                            b: Color(b),
                            hint: name,
                            seed: MedicineArt.seedOf('$name$seed'),
                            size: 122,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
      await tester.pump();
      await shot(tester, 'medicine_seeds_$page');
    }
  });

  testWidgets('tiles', (tester) async {
    for (final mode in Brightness.values) {
      usePhone(tester, size: const Size(620, 700), scale: 2);
      await tester.pumpWidget(
        host(
          mode: mode,
          Builder(
            builder: (context) => ColoredBox(
              color: context.pal.surface,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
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
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'medicine_tiles_${mode.name}');
    }
  });

  testWidgets('hero size', (tester) async {
    usePhone(tester, size: const Size(840, 560), scale: 2);
    for (final (page, from) in const [0, 6, 12, 18].indexed) {
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => ColoredBox(
              color: context.pal.surface,
              child: Wrap(
                children: [
                  for (var i = from; i < from + 6 && i < forms.length; i++)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: MedicineTile(product: productOf(i, rx: i == 3), size: 260),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'medicine_hero_$page');
    }
  });

  testWidgets('alive', (tester) async {
    usePhone(tester, size: const Size(650, 130));
    for (final (page, from) in const [0, 5, 10, 15].indexed) {
      await tester.pumpWidget(
        host(
          key: ValueKey(page),
          Row(
            children: [
              for (var i = from; i < from + 5; i++)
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
      await tester.pumpWidget(
        host(
          mode: mode,
          Builder(
            builder: (context) => ColoredBox(
              color: context.pal.surface,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final p in shelf)
                      SizedBox(
                        width: 82,
                        child: Column(
                          children: [
                            MedicineTile(product: p, size: 82),
                            Text(p.name, maxLines: 2, style: const TextStyle(fontSize: 9)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'medicine_shelf_${mode.name}');
    }
  });
}
