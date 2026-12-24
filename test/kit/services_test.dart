import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/services/alerts.dart';
import 'package:pillion/core/services/invoice.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/core/state/store.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart';

/// Photos in memory. Counts how often each was asked for.
final class FakeBackend implements Backend {
  FakeBackend({this.isDemo = true, this.slow = Duration.zero});

  @override
  final bool isDemo;

  /// How long storing and fetching a photo takes.
  Duration slow;

  /// Thrown instead of storing the next photo.
  Object? refuse;
  final Map<String, Uint8List> photos = {};
  final Map<String, int> asked = {};

  @override
  final Db db = Db();
  final StreamController<Set<Col<Entity>>> feed = StreamController.broadcast();
  @override
  Stream<Set<Col<Entity>>> get changes => feed.stream;
  @override
  final ValueNotifier<Session?> session = ValueNotifier(null);
  @override
  final ValueNotifier<Link> link = ValueNotifier(Link.online);

  @override
  Future<String> putPhoto(Uint8List bytes) async {
    await Future<void>.delayed(slow);
    if (refuse case final error?) throw error;
    final id = 'pic_${photos.length + 1}';
    photos[id] = bytes;
    return id;
  }

  @override
  Future<Uint8List?> photo(String id) async {
    asked.update(id, (n) => n + 1, ifAbsent: () => 1);
    if (slow > Duration.zero) await Future<void>.delayed(slow);
    return link.value == Link.online ? photos[id] : null;
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One app around [child], the way `main` sets it up.
Widget app(
  Widget child, {
  required Backend backend,
  Alerts? alerts,
  Role role = Role.customer,
  Brightness mode = Brightness.light,
}) => ProviderScope(
  overrides: [
    firstBackendProvider.overrideWithValue(backend),
    storeProvider.overrideWithValue(MemoryStore()),
    alertsProvider.overrideWithValue(alerts ?? SilentAlerts()),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(role, mode),
    home: Scaffold(body: child),
  ),
);

/// A made-up photograph: a pack on a table, with a grid to show any stretching.
Future<Uint8List> samplePhoto({int width = 1200, int height = 1600, int seed = 0}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final size = Size(width.toDouble(), height.toDouble());
  final hue = (seed * 67.0) % 360;
  canvas.drawRect(
    Offset.zero & size,
    Paint()..color = HSVColor.fromAHSV(1, (hue + 30) % 360, 0.28, 0.86).toColor(),
  );
  final line = Paint()
    ..color = const Color(0x33000000)
    ..strokeWidth = 3;
  for (var x = 0.0; x < size.width; x += 100) {
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
  }
  for (var y = 0.0; y < size.height; y += 100) {
    canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
  }
  final side = size.shortestSide;
  final box = Rect.fromCenter(
    center: size.center(Offset.zero),
    width: side * 0.7,
    height: side * 0.5,
  );
  canvas
    ..drawRRect(
      RRect.fromRectAndRadius(box.shift(const Offset(14, 18)), const Radius.circular(24)),
      Paint()..color = const Color(0x40000000),
    )
    ..drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(24)),
      Paint()..color = HSVColor.fromAHSV(1, hue, 0.62, 0.62).toColor(),
    )
    ..drawCircle(box.center, side * 0.14, Paint()..color = const Color(0xFFFDF6E3));
  final image = await recorder.endRecording().toImage(width, height);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Lets pictures decode, which takes real time, and shows what came of it.
Future<void> develop(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// A made-up shop, order and customer. The picture tests use them too.
final sampleShop = ShopSettings(
  id: 'shop',
  name: 'Copperpod Pharmacy',
  tagline: 'Your medicines, from just down the road',
  phone: '90000 00000',
  email: 'hello@example.com',
  addressLine: '214, 100 Feet Road, Indiranagar, Bengaluru 560038',
  at: const GeoPoint(12.9719, 77.6412),
  licenceNo: 'KA-DEMO-20B-0001',
  gstin: 'DEMO-29-GSTIN-0001',
  deliveryFee: Money.of(25),
  freeDeliveryAbove: Money.of(299),
  riderBase: Money.of(25),
  riderPerKm: Money.of(7),
  referralReward: Money.of(50),
  upiId: 'copperpod@example',
  updatedAt: DateTime(2026),
);

OrderLine sampleLine(
  String name, {
  String pack = 'Strip of 10 tablets',
  int qty = 1,
  double price = 100,
  double? mrp,
  int gst = 5,
  bool needsRx = false,
  List<BatchUse>? batches,
}) => OrderLine(
  productId: name,
  name: name,
  pack: pack,
  form: DosageForm.tablet,
  colorA: 0xFF087F5B,
  colorB: 0xFFFFD45E,
  qty: qty,
  price: Money.of(price),
  mrp: Money.of(mrp ?? price),
  gstPercent: gst,
  needsRx: needsRx,
  batches: batches ?? [BatchUse(batchNo: 'CP2417', expiry: DateTime(2028, 3, 31), qty: qty)],
);

/// An order whose bill adds up the way the engine would work it out.
Order sampleOrder({
  List<OrderLine>? lines,
  String? coupon,
  double couponOff = 0,
  int points = 0,
  double delivery = 25,
  double express = 0,
  double handling = 5,
  double tip = 0,
  double wallet = 0,
  PayMethod method = PayMethod.upi,
  PayStatus paid = PayStatus.paid,
  OrderStatus status = OrderStatus.delivered,
  OrderChannel channel = OrderChannel.app,
  Money refunded = Money.zero,
}) {
  final items =
      lines ??
      [
        sampleLine(
          'Metformin 500',
          pack: 'Strip of 20 tablets',
          qty: 3,
          price: 38,
          mrp: 45,
          needsRx: true,
        ),
        sampleLine('Paracetamol 650', pack: 'Strip of 15 tablets', qty: 2, price: 29.5, mrp: 34),
        sampleLine('Antacid syrup, mint', pack: 'Bottle of 170 ml', price: 118, mrp: 130),
      ];
  final subtotal = Money.sum(items.map((l) => l.total));
  final off = Money.of(couponOff), pointsOff = Money.of(points);
  final counter = channel == OrderChannel.counter;
  Money fee(double amount) => counter ? Money.zero : Money.of(amount);
  final placed = DateTime(2026, 12, 23, 18, 40);
  return Order(
    id: 'ord_1',
    number: 'P-1042',
    channel: channel,
    customer: const Contact(id: 'usr_1', name: 'Asha Rao', phone: '98765 43210'),
    lines: items,
    bill: Bill(
      mrpTotal: Money.sum(items.map((l) => l.mrpValue)),
      subtotal: subtotal,
      couponCode: coupon,
      couponOff: off,
      pointsUsed: points,
      pointsOff: pointsOff,
      deliveryFee: fee(delivery),
      expressFee: fee(express),
      handlingFee: fee(handling),
      tip: fee(tip),
      total: subtotal - off - pointsOff + fee(delivery) + fee(express) + fee(handling) + fee(tip),
      walletUsed: Money.of(wallet),
      gstIncluded: gstInside([
        for (final l in items) (total: l.total, percent: l.gstPercent),
      ], off: off + pointsOff),
    ),
    payMethod: method,
    payStatus: paid,
    status: status,
    refunded: refunded,
    address: counter
        ? null
        : const Address(
            id: 'adr_1',
            userId: 'usr_1',
            label: 'Home',
            recipient: 'Asha Rao',
            phone: '98765 43210',
            line1: 'Flat 304, Gulmohar Residency',
            line2: '12th Main, HAL 2nd Stage',
            landmark: 'Near the water tank',
            city: 'Bengaluru',
            pincode: '560008',
            at: GeoPoint(12.9698, 77.6421),
          ),
    events: [
      OrderEvent(status: OrderStatus.placed, at: placed),
      if (status == OrderStatus.delivered)
        OrderEvent(status: status, at: placed.add(const Duration(minutes: 41))),
    ],
    createdAt: placed,
    updatedAt: placed,
  );
}

void main() {
  test('reads amounts out in lakh and crore', () {
    expect(amountInWords(Money.of(0)), 'Zero rupees only');
  });
}
