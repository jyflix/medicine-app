import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/services/alerts.dart';
import 'package:pharmacy/core/services/invoice.dart';
import 'package:pharmacy/core/services/photos.dart';
import 'package:pharmacy/core/services/upi_qr.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/pressable.dart';
import 'package:pharmacy/core/widgets/stored_photo.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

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
    final usual = sampleOrder();
    await paper(
      'rx',
      usual.copyWith(
        patientName: 'Lakshmi Rao',
        doctorName: 'Dr. S. Hegde',
        checkedBy: 'Ravi Shenoy',
        lines: [for (final l in usual.lines) l.copyWith(maker: 'Kolvanta Pharma')],
        bill: usual.bill.copyWith(
          roundOff: const Money(40),
          total: usual.bill.total + const Money(40),
        ),
      ),
    );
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
    await paper(
      'counter',
      sampleOrder(
        channel: OrderChannel.counter,
        method: PayMethod.cash,
      ).copyWith(doctorName: 'Dr. S. Hegde'),
    );
    await paper(
      'undone',
      sampleOrder(
        channel: OrderChannel.counter,
        method: PayMethod.cash,
        status: OrderStatus.cancelled,
        paid: PayStatus.refunded,
        refunded: Money.of(291),
      ).copyWith(
        customer: const Contact(id: '', name: 'Walk-in customer', phone: ''),
        // As long as the counter lets anyone type.
        doctorName: 'Dr. Lakshmi Narayanan Venkataraghavan, Indiranagar Heart Care',
      ),
    );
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
    await filmstrip(
      tester,
      'services_qr_open',
      [0, 60, 120, 180, 260, 360, 460, 560],
      columns: 4,
      crop: const Rect.fromLTRB(0, 40, 792, 380),
    );
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'services_qr');
  });

  group('photo sheet', () {
    late Uint8List photo;
    setUp(() => Photos.picker = FakePicker((_) async => null));

    Future<void> open(
      WidgetTester tester,
      List<Look> looks, {
      Backend? backend,
      bool still = false,
    }) async {
      photo = (await tester.runAsync(() => samplePhoto(width: 300, height: 400)))!;
      await phones(tester, looks, (_) => const SizedBox(), backend: backend, still: still);
      onAll(tester, (c) => Photos.pick(c).ignore());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> tapAll(WidgetTester tester, String label) async {
      for (final e in find.text(label).evaluate().toList()) {
        await tester.tap(find.byElementPredicate((x) => x == e));
      }
      await tester.pump();
    }

    testWidgets('choices', (tester) async {
      await open(tester, four);
      await shot(tester, 'services_photo_sheet');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('adding', (tester) async {
      await open(tester, [day], backend: FakeBackend(slow: const Duration(seconds: 3)));
      Photos.picker = FakePicker((_) async => XFile.fromData(photo));
      await tapAll(tester, 'Camera');
      await develop(tester, rounds: 1);
      await filmstrip(
        tester,
        'services_photo_adding',
        [0, 50, 100, 150, 200, 260, 330, 420, 550, 700, 850, 1000, 1200, 1400, 1600, 1800],
        columns: 8,
        crop: const Rect.fromLTRB(0, 380, 390, 844),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('trouble', (tester) async {
      await open(tester, four);
      Photos.picker = FakePicker(
        (_) async => throw PlatformException(code: 'camera_access_denied'),
      );
      await tapAll(tester, 'Camera');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'services_photo_trouble');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no camera, real shop, lost photo', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final photo = (await tester.runAsync(() => samplePhoto(width: 300, height: 400)))!;
      Photos.picker = FakePicker((_) async => null, camera: false, lost: XFile.fromData(photo));
      await phones(tester, four, (_) => const SizedBox(), backend: FakeBackend(isDemo: false));
      onAll(tester, (c) => Photos.pick(c).ignore());
      await tester.pump();
      await develop(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'services_photo_found');
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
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

  group('photo viewer', () {
    late FakeBackend backend;

    Future<void> open(
      WidgetTester tester, {
      int tap = 0,
      Size size = phone,
      bool still = false,
    }) async {
      backend = FakeBackend();
      await tester.runAsync(() async {
        backend.photos['pic_a'] = await samplePhoto();
        backend.photos['pic_b'] = await samplePhoto(width: 1600, height: 900, seed: 2);
      });
      await phones(
        tester,
        [day],
        (_) => const _Photos(),
        backend: backend,
        size: size,
        still: still,
      );
      await develop(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(StoredPhoto).at(tap));
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      await develop(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('open and close', (tester) async {
      await open(tester);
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
      await settle(tester);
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

    testWidgets('drag', (tester) async {
      await open(tester);
      await settle(tester);
      final finger = await tester.startGesture(const Offset(200, 400));
      for (var i = 0; i < 9; i++) {
        await finger.moveBy(const Offset(3, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await filmstrip(tester, 'services_viewer_drag_1', [0], columns: 1);
      await finger.up();
      await tester.pump();
      await filmstrip(tester, 'services_viewer_drag', [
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

    testWidgets('drag a little and let go', (tester) async {
      await open(tester);
      await settle(tester);
      final finger = await tester.startGesture(const Offset(200, 400));
      for (var i = 0; i < 16; i++) {
        await finger.moveBy(const Offset(2, 6));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await finger.up();
      await tester.pump();
      await filmstrip(tester, 'services_viewer_back', [
        0,
        48,
        96,
        144,
        208,
        288,
        368,
        480,
      ], columns: 8);
    });

    testWidgets('zoom', (tester) async {
      await open(tester);
      await settle(tester);
      Future<void> twice(Offset at) async {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(at);
        await tester.pump();
      }

      await twice(const Offset(300, 300));
      await filmstrip(tester, 'services_viewer_zoom', [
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

    testWidgets('swipe', (tester) async {
      await open(tester);
      await settle(tester);
      final finger = await tester.startGesture(const Offset(330, 400));
      for (var i = 0; i < 40; i++) {
        await finger.moveBy(const Offset(-6, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await finger.up();
      await tester.pump();
      await filmstrip(tester, 'services_viewer_swipe', [
        0,
        60,
        120,
        180,
        260,
        360,
        480,
        700,
      ], columns: 8);
      await tester.fling(find.byType(PageView), const Offset(-250, 0), 1200);
      await settle(tester);
      await shot(tester, 'services_viewer_wide');
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pump();
      await filmstrip(tester, 'services_viewer_close_wide', [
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

    testWidgets('gone', (tester) async {
      await phones(tester, four, (_) => const SizedBox());
      onAll(tester, (c) => PhotoViewer.open(c, const ['pic_x', 'sample:2']).ignore());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'services_viewer_gone');
    });
  });

  group('asking for notifications', () {
    Future<void> ask(
      WidgetTester tester,
      FakeAlerts alerts,
      List<Look> looks, [
      AlertTopic? topic,
    ]) async {
      await phones(tester, looks, (_) => const SizedBox(), alerts: alerts);
      onAll(tester, (c) => askForAlerts(c, topic ?? AlertTopic.reminders).ignore());
      for (var i = 0; i < 4; i++) {
        await tester.pump(Duration(seconds: i ~/ 2));
      }
    }

    Future<void> yes(WidgetTester tester, String label) async {
      for (final e in find.text(label).evaluate().toList()) {
        await tester.tap(find.byElementPredicate((x) => x == e));
      }
      await tester.pump();
    }

    testWidgets('why', (tester) async {
      await ask(tester, FakeAlerts(), four);
      await shot(tester, 'services_ask');
      await tester.pumpWidget(const SizedBox());
      await ask(tester, FakeAlerts(), [day, night], AlertTopic.orders);
      await shot(tester, 'services_ask_orders');
      await tester.pumpWidget(const SizedBox());
      await ask(tester, FakeAlerts(), [
        of(Role.shopkeeper),
        of(Role.rider, Brightness.dark),
      ], AlertTopic.work);
      await shot(tester, 'services_ask_work');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('on the minute', (tester) async {
      await ask(tester, FakeAlerts(onTime: false), four);
      await yes(tester, 'Turn on reminders');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'services_ask_exact');
      await tester.pumpWidget(const SizedBox());
      await ask(tester, FakeAlerts(onTime: false), [day]);
      await yes(tester, 'Turn on reminders');
      await filmstrip(
        tester,
        'services_ask_step',
        [0, 60, 120, 180, 240, 320, 420, 600],
        columns: 8,
        crop: const Rect.fromLTRB(0, 300, 390, 844),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('switched off', (tester) async {
      await ask(tester, FakeAlerts(answer: AlertAccess.blocked), four);
      await yes(tester, 'Turn on reminders');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'services_ask_blocked');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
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
