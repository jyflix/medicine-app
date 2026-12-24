import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/services/alerts.dart';
import 'package:pillion/core/services/invoice.dart';
import 'package:pillion/core/services/photos.dart';
import 'package:pillion/core/services/upi_qr.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion/core/widgets/pressable.dart';
import 'package:pillion/core/widgets/stored_photo.dart';
import 'package:pillion_core/pillion_core.dart';

import '../kit/services_test.dart';
import '../support/shots.dart';

/// One phone in a picture.
typedef Look = ({Role role, Brightness mode, double text});

const Look day = (role: Role.customer, mode: Brightness.light, text: 1);
const Look night = (role: Role.customer, mode: Brightness.dark, text: 1);
const Look dayLarge = (role: Role.customer, mode: Brightness.light, text: 2);
const Look nightLarge = (role: Role.customer, mode: Brightness.dark, text: 2);
const four = [day, night, dayLarge, nightLarge];

Look of(Role role, [Brightness mode = Brightness.light]) => (role: role, mode: mode, text: 1);

/// Puts several phones side by side, each with its own app.
Future<void> phones(
  WidgetTester tester,
  List<Look> looks,
  Widget Function(BuildContext context) screen, {
  Backend? backend,
  Alerts? alerts,
  Size size = phone,
  double scale = 1,
  bool still = false,
}) async {
  const gap = 12.0;
  final behind = backend ?? FakeBackend();
  usePhone(tester, size: Size(looks.length * (size.width + gap) - gap, size.height), scale: scale);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF8A9490),
        child: Row(
          spacing: gap,
          children: [
            for (final (i, look) in looks.indexed)
              SizedBox.fromSize(
                key: ValueKey(i),
                size: size,
                child: ClipRect(
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: size,
                      devicePixelRatio: scale,
                      padding: const EdgeInsets.only(top: 47, bottom: 28),
                      viewPadding: const EdgeInsets.only(top: 47, bottom: 28),
                      textScaler: TextScaler.linear(look.text),
                      disableAnimations: still,
                    ),
                    child: app(
                      Builder(builder: screen),
                      backend: behind,
                      alerts: alerts,
                      role: look.role,
                      mode: look.mode,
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
}

/// Calls [then] on every phone, with a context below its navigator.
void onAll(WidgetTester tester, void Function(BuildContext context) then) {
  for (final e in tester.elementList(find.byType(Scaffold)).toList()) {
    then(e);
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('invoices', (tester) async {
    Future<void> paper(String name, Order order, [ShopSettings? shop]) => tester.runAsync(() async {
      final file = File('build/shots/services_invoice_$name.pdf');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(await invoiceBytes(order, shop ?? sampleShop));
    });
    await paper('usual', sampleOrder());
    await paper(
      'full',
      sampleOrder(
        lines: [
          sampleLine(
            'Metformin 500',
            pack: 'Strip of 20 tablets',
            qty: 3,
            price: 38,
            mrp: 45,
            needsRx: true,
          ),
          sampleLine(
            'Atorvastatin 10',
            pack: 'Strip of 15 tablets',
            qty: 2,
            price: 96.5,
            mrp: 112,
            needsRx: true,
            batches: [
              BatchUse(batchNo: 'AT1190', expiry: DateTime(2027, 2, 28), qty: 1),
              BatchUse(batchNo: 'AT1204', expiry: DateTime(2028, 9, 30), qty: 1),
            ],
          ),
          sampleLine(
            'ORS sachet, orange',
            pack: 'Box of 4 sachets of 21.8 g',
            qty: 2,
            price: 84,
            gst: 0,
          ),
          sampleLine(
            'Digital blood pressure monitor with a wide cuff and memory for two people',
            pack: 'Box of 1',
            price: 1899,
            mrp: 2450,
            gst: 18,
          ),
          sampleLine(
            'Sunscreen SPF 50, unscented',
            pack: 'Tube of 80 g',
            price: 445,
            mrp: 499,
            gst: 18,
          ),
        ],
        coupon: 'WELCOME20',
        couponOff: 100,
        points: 40,
        delivery: 0,
        express: 15,
        tip: 20,
        wallet: 250,
      ),
    );
    await paper('to_pay', sampleOrder(paid: PayStatus.due, status: OrderStatus.packed));
    await paper('counter', sampleOrder(channel: OrderChannel.counter, method: PayMethod.cash));
    await paper(
      'long',
      sampleOrder(
        lines: [
          for (var i = 1; i <= 46; i++)
            sampleLine(
              'Medicine number $i',
              qty: i % 4 + 1,
              price: 20.0 + i * 3.35,
              gst: const [0, 5, 18][i % 3],
            ),
        ],
      ),
    );
    await paper(
      'cancelled',
      sampleOrder(
        status: OrderStatus.cancelled,
        paid: PayStatus.refunded,
        wallet: 100,
        refunded: Money.of(321),
      ),
      sampleShop.copyWith(gstin: ''),
    );
  });

  final pay = upiUri(
    upiId: 'copperpod@example',
    name: 'Copperpod Pharmacy',
    amount: Money.of(321),
    note: 'Order P-1042',
  );

  testWidgets('QR code', (tester) async {
    await phones(
      tester,
      [day, night, of(Role.shopkeeper), of(Role.rider, Brightness.dark)],
      (context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [UpiQr(pay, size: 280), UpiQr(pay, size: 200)],
        ),
      ),
      size: const Size(390, 640),
      scale: 2,
    );
    await filmstrip(tester, 'services_qr_open', [0, 60, 120, 180, 260, 360, 460, 560], columns: 4);
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'services_qr');
  });

  testWidgets('photo sheet', (tester) async {
    await phones(tester, four, (_) => const SizedBox());
    onAll(tester, (c) => Photos.pick(c).ignore());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'services_photo_sheet');
  });

  testWidgets('stored photos', (tester) async {
    final backend = FakeBackend();
    await tester.runAsync(() async {
      backend.photos['pic_a'] = await samplePhoto();
      backend.photos['pic_b'] = await samplePhoto(width: 1600, height: 900, seed: 2);
    });
    await phones(tester, [day, night, dayLarge], (context) => const _Photos(), backend: backend);
    await tester.pump(const Duration(milliseconds: 700));
    await shot(tester, 'services_photos_loading');
    await develop(tester);
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'services_photos');
  });

  testWidgets('photo viewer', (tester) async {
    final backend = FakeBackend();
    await tester.runAsync(() async {
      backend.photos['pic_a'] = await samplePhoto();
      backend.photos['pic_b'] = await samplePhoto(width: 1600, height: 900, seed: 2);
    });
    await phones(tester, [day], (context) => const _Photos(), backend: backend);
    await develop(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(StoredPhoto).first);
    await tester.pump();
    await filmstrip(tester, 'services_viewer_open', [
      0,
      32,
      64,
      96,
      144,
      208,
      288,
      420,
    ], columns: 8);
    await develop(tester);
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'services_viewer');
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pump();
    await filmstrip(tester, 'services_viewer_close', [
      0,
      32,
      64,
      96,
      144,
      208,
      288,
      400,
    ], columns: 8);
  });

  testWidgets('asking for notifications', (tester) async {
    await phones(tester, four, (_) => const SizedBox(), alerts: SilentAlerts(AlertAccess.denied));
    onAll(tester, (c) => askForAlerts(c, AlertTopic.reminders).ignore());
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'services_ask');
  });
}

/// Photos the way a screen would use them.
class _Photos extends StatelessWidget {
  const _Photos();

  @override
  Widget build(BuildContext context) {
    const ids = ['pic_a', 'sample:1', 'pic_b'];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 64, 20, 20),
      children: [
        Text('Prescription', style: context.text.headlineLarge),
        const SizedBox(height: 16),
        Row(
          spacing: 12,
          children: [
            for (final (i, id) in ids.indexed)
              Expanded(
                child: Pressable(
                  onTap: () => PhotoViewer.open(context, ids, i),
                  child: StoredPhoto(id, label: 'Page ${i + 1}'),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          spacing: 12,
          children: [
            StoredPhoto('gone', width: 64, height: 64),
            StoredPhoto('gone', width: 110, height: 140),
            Expanded(child: StoredPhoto('gone', height: 140)),
          ],
        ),
        const SizedBox(height: 16),
        const StoredPhoto('pic_b', height: 180, fit: BoxFit.contain, radius: 0),
        const SizedBox(height: 16),
        const StoredPhoto('pic_b', height: 150, radius: 28),
      ],
    );
  }
}
