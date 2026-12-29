import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/prescription_art.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/services/alerts.dart';
import 'package:pharmacy/core/services/invoice.dart';
import 'package:pharmacy/core/services/launch.dart';
import 'package:pharmacy/core/services/photos.dart';
import 'package:pharmacy/core/services/share.dart';
import 'package:pharmacy/core/services/upi_qr.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/stored_photo.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../support/shots.dart' show usePhone;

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

/// A photo that takes a while to read.
final class SlowFile extends XFile {
  SlowFile(this.bytes) : super('');

  final Future<Uint8List> bytes;

  @override
  Future<Uint8List> readAsBytes() => bytes;
}

/// The phone's camera and gallery. Every call of [answer] is one visit.
final class FakePicker extends ImagePicker {
  FakePicker(this.answer, {this.camera = true, this.lost});

  final Future<XFile?> Function(ImageSource source) answer;
  final bool camera;
  final XFile? lost;
  final List<ImageSource> opened = [];

  @override
  bool supportsImageSource(ImageSource source) => camera || source == ImageSource.gallery;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) {
    opened.add(source);
    return answer(source);
  }

  @override
  Future<LostDataResponse> retrieveLostData() async => switch (lost) {
    final file? => LostDataResponse(file: file, files: [file], type: RetrieveType.image),
    null => LostDataResponse.empty(),
  };
}

/// A phone that answers permission questions the way a test tells it to.
final class FakeAlerts implements Alerts {
  FakeAlerts({
    this.now = AlertAccess.denied,
    this.answer = AlertAccess.granted,
    this.onTime = true,
  });

  /// What is allowed before anyone asks, and what the phone says when asked.
  AlertAccess now, answer;

  /// Whether exact alarms are allowed, before and after asking.
  bool onTime;
  int asked = 0, askedExact = 0, settings = 0;

  /// What was planned last, and how often.
  List<Reminder>? planned;
  List<DoseLog> logs = const [];
  Map<String, String> names = const {};
  bool? private;

  /// 'sync' and 'clear', in the order they came.
  final List<String> did = [];

  @override
  Future<AlertAccess> access({bool ask = false}) async {
    if (!ask || now == AlertAccess.granted) return now;
    asked++;
    return now = answer;
  }

  @override
  Future<bool> exact({bool ask = false}) async {
    if (ask) {
      askedExact++;
      onTime = true;
    }
    return onTime;
  }

  @override
  Future<void> openSettings() async => settings++;

  @override
  Future<void> syncReminders(
    List<Reminder> reminders,
    DateTime now, {
    List<DoseLog> logs = const [],
    Map<String, String> names = const {},
    Map<String, DoseLanguage> reads = const {},
    bool private = false,
  }) async {
    did.add('sync');
    planned = reminders;
    this.logs = logs;
    this.names = names;
    this.private = private;
  }

  @override
  Future<void> clear() async {
    did.add('clear');
    planned = null;
  }

  @override
  Future<void> init({required void Function(String route) onOpen}) async {}

  @override
  Future<void> show(Notice notice, {bool private = false, bool rings = false}) async {}

  @override
  Future<void> settle(Iterable<String> ids) async {}
}

/// The phone's side of the notifications plugin: what waits to ring, and what is on show.
final class FakePhone {
  FakePhone() {
    defaultTargetPlatform == TargetPlatform.iOS
        ? IOSFlutterLocalNotificationsPlugin.registerWith()
        : AndroidFlutterLocalNotificationsPlugin.registerWith();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_notes, _answer)
      ..setMockMethodCallHandler(_zones, (_) async => zone);
    addTearDown(
      () => messenger
        ..setMockMethodCallHandler(_notes, null)
        ..setMockMethodCallHandler(_zones, null),
    );
  }

  static const _notes = MethodChannel('dexterous.com/flutter/local_notifications');
  static const _zones = MethodChannel('flutter_timezone');

  String zone = 'Asia/Kolkata';

  /// Whether notifications and exact alarms are allowed.
  bool allowed = true, onTheMinute = true;

  /// What comes back when the phone asks, and how long that takes.
  bool says = true;
  Duration thinks = Duration.zero;

  /// Every call fails, or only the icon is missing.
  bool broken = false, noIcon = false;

  /// The route of the notification that started the app.
  String? startedBy;

  final Map<Object?, Map<Object?, Object?>> waiting = {}, shown = {};
  final List<String> calls = [];

  int count(String call) => calls.where((c) => c == call).length;

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call.method);
    if (broken) throw PlatformException(code: 'broken');
    final args = call.arguments is Map
        ? call.arguments as Map<Object?, Object?>
        : const <Object?, Object?>{};
    switch (call.method) {
      case 'initialize':
        if (noIcon && args['defaultIcon'] == 'ic_notification') {
          throw PlatformException(code: 'invalid_icon');
        }
        return true;
      case 'getNotificationAppLaunchDetails':
        return {
          'notificationLaunchedApp': startedBy != null,
          if (startedBy != null)
            'notificationResponse': {
              'notificationId': 1,
              'notificationResponseType': 0,
              'payload': startedBy,
            },
        };
      case 'areNotificationsEnabled':
        return allowed;
      case 'checkPermissions':
        return {'isEnabled': allowed};
      case 'requestNotificationsPermission' || 'requestPermissions':
        await Future<void>.delayed(thinks);
        return allowed = says;
      case 'canScheduleExactNotifications':
        return onTheMinute;
      case 'requestExactAlarmsPermission':
        return onTheMinute = says;
      case 'pendingNotificationRequests':
        return [
          for (final MapEntry(:key, value: n) in waiting.entries)
            {'id': key, 'title': n['title'], 'body': n['body'], 'payload': n['payload']},
        ];
      case 'getActiveNotifications':
        return [
          for (final id in shown.keys) {'id': id},
        ];
      case 'zonedSchedule':
        waiting[args['id']] = args;
      case 'show':
        shown[args['id']] = args;
      case 'cancel':
        final id = call.arguments is Map ? args['id'] : call.arguments;
        waiting.remove(id);
        shown.remove(id);
      case 'cancelAll':
        waiting.clear();
        shown.clear();
    }
    return null;
  }

  /// Taps a notification that carries [payload].
  Future<void> tap(String payload) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        _notes.name,
        _notes.codec.encodeMethodCall(
          MethodCall('didReceiveNotificationResponse', {
            'notificationId': 1,
            'notificationResponseType': 0,
            'payload': payload,
          }),
        ),
        (_) {},
      );
}

/// Metformin twice a day, unless told otherwise.
Reminder sampleReminder({
  String id = 'rem_1',
  String userId = 'usr_1',
  String patientId = '',
  String medicine = 'Metformin 500',
  String dose = '1 tablet',
  MealTiming meal = MealTiming.after,
  List<int> times = const [8 * 60, 20 * 60],
  List<int> weekdays = const [],
  DateTime? startsOn,
  DateTime? endsOn,
  bool active = true,
}) => Reminder(
  id: id,
  userId: userId,
  patientId: patientId,
  medicine: medicine,
  dose: dose,
  meal: meal,
  times: times,
  weekdays: weekdays,
  startsOn: startsOn ?? DateTime(2026, 11),
  endsOn: endsOn,
  active: active,
  createdAt: DateTime(2026, 11),
);

AppUser samplePerson(String id, {List<Patient> patients = const []}) => AppUser(
  id: id,
  role: Role.customer,
  name: 'Asha Rao',
  phone: '98765 43210',
  patients: patients,
  createdAt: DateTime(2026),
);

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

/// A photo as a phone saves it: 48 by 32 pixels lying on its side, blue, with a red corner.
/// It says where and when it was taken, and with what.
final phoneJpeg = base64.decode(
  '/9j/7QAoUGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAxIb21lIGFkZHJlc3P/4AAQSkZJRgABAQAAAQABAAD/4QDKRXhp'
  'ZgAATU0AKgAAAAgABAEPAAIAAAAKAAAAPgESAAMAAAABAAYAAAEyAAIAAAAUAAAASIglAAQAAAABAAAAXAAAAABUZXN0'
  'UGhvbmUAMjAyNjoxMjoyMyAxODo0MDowMAAABAABAAIAAAACTgAAAAACAAUAAAADAAAAkgADAAIAAAACRQAAAAAEAAUA'
  'AAADAAAAqgAAAAAAAAAMAAAAAQAAADoAAAABAAAAXgAAAAUAAABNAAAAAQAAACYAAAABAAABGwAAAAr//gANc2VjcmV0'
  'IG5vdGX/2wBDAAQDAwMDAgQDAwMEBAQFBgoGBgUFBgwICQcKDgwPDg4MDQ0PERYTDxAVEQ0NExoTFRcYGRkZDxIbHRsY'
  'HRYYGRj/2wBDAQQEBAYFBgsGBgsYEA0QGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgY'
  'GBgYGBj/wAARCAAgADADAREAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIE'
  'AwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RF'
  'RkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXG'
  'x8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QA'
  'tREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygp'
  'KjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0'
  'tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDga/Pz+vgoAza/r4/z'
  '9CgAoAKANKv5BP8AQIKAM2v6+P8AP0KACgAoAKACgAoAKACgAoAKACgAoAKACgAoA//Z',
);

/// A small PNG with the same kind of notes.
final notedPng = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAYAAAAECAIAAAAiZtkUAAAAFXRFWHRMb2NhdGlvbgBIb21lIGFkZHJlc3Ngoa2JAAAA'
  'wmVYSWZNTQAqAAAACAAEAQ8AAgAAAAoAAAA+ARIAAwAAAAEABgAAATIAAgAAABQAAABIiCUABAAAAAEAAABcAAAAAFRl'
  'c3RQaG9uZQAyMDI2OjEyOjIzIDE4OjQwOjAwAAAEAAEAAgAAAAJOAAAAAAIABQAAAAMAAACSAAMAAgAAAAJFAAAAAAQA'
  'BQAAAAMAAACqAAAAAAAAAAwAAAABAAAAOgAAAAEAAABeAAAABQAAAE0AAAABAAAAJgAAAAEAAAEbAAAACrYgYrUAAAA/'
  'SURBVHicY3yjpvKWlT9Ou+M9Kz/T/38MDAxM71j5P7Dy/WdgZIABRvOw3f8ZGD+zcMNFWd6x8jMyMEC0QAAA+3QQpHIi'
  'TJEAAAAASUVORK5CYII=',
);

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
    refunds: [
      if (refunded.isPositive)
        Refund(
          at: placed,
          amount: refunded,
          how: counter ? RefundWay.of(method) : RefundWay.wallet,
        ),
    ],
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

// ── Reading things back ─────────────────────────────────────────────────────

/// The words on each page of a PDF, the way a reader app would copy them. Knows only what
/// the `pdf` package writes.
List<String> pdfPages(Uint8List pdf) {
  final raw = latin1.decode(pdf);
  final heads = <int, String>{};
  String stream(int id) {
    final head = heads[id]!;
    final at = raw.indexOf('stream', raw.indexOf('\n$id 0 obj') + 1) + 'stream'.length;
    final start = at + (raw[at] == '\r' ? 2 : 1);
    final length = int.parse(RegExp(r'/Length (\d+)').firstMatch(head)!.group(1)!);
    final bytes = Uint8List.sublistView(pdf, start, start + length);
    return latin1.decode(head.contains('/FlateDecode') ? zlib.decode(bytes) : bytes);
  }

  for (final m in RegExp(r'\n(\d+) 0 obj').allMatches(raw)) {
    final end = [raw.indexOf('stream', m.end), raw.indexOf('endobj', m.end)].where((i) => i > 0);
    heads[int.parse(m.group(1)!)] = raw.substring(m.end, end.reduce(math.min));
  }
  final letters = <int, Map<String, String>>{};
  Map<String, String> font(int id) => letters.putIfAbsent(id, () {
    final map = stream(
      int.parse(RegExp(r'/ToUnicode (\d+) 0 R').firstMatch(heads[id]!)!.group(1)!),
    );
    return {
      for (final m in RegExp('<([0-9A-F]{4})> <([0-9A-F]{4})>').allMatches(map))
        m.group(1)!.toLowerCase(): String.fromCharCode(int.parse(m.group(2)!, radix: 16)),
    };
  });

  final kids = heads.values.firstWhere((h) => h.contains('/Kids'));
  return [
    for (final kid in RegExp(r'(\d+) 0 R').allMatches(kids.substring(kids.indexOf('/Kids'))))
      if (heads[int.parse(kid.group(1)!)]! case final page when page.contains('/Contents'))
        () {
          final words = StringBuffer();
          var now = const <String, String>{};
          final content = stream(
            int.parse(RegExp(r'/Contents (\d+) 0 R').firstMatch(page)!.group(1)!),
          );
          for (final m in RegExp(r'/F(\d+) [\d.]+ Tf|<([0-9a-f]+)>|(\]TJ)').allMatches(content)) {
            if (m.group(1) case final id?) now = font(int.parse(id));
            if (m.group(2) case final codes?) {
              for (var i = 0; i < codes.length; i += 4) {
                words.write(now[codes.substring(i, i + 4)]);
              }
            }
            if (m.group(3) != null) words.write(' ');
          }
          return '$words'.replaceAll(RegExp(' +'), ' ');
        }(),
  ];
}

/// What a scanner reads from a QR code with medium correction, and how the code would cope
/// without the squares under the mark: of every block, how many of its bytes are touched and
/// how many it can repair.
({String text, List<({int lost, int spare})> blocks}) scan(QrModules code) {
  final n = code.count, version = (n - 17) ~/ 4;
  // Around the first eye it says how it was made.
  final ring = [
    for (var i = 0; i < 6; i++) (8, i),
    (8, 7),
    (8, 8),
    (7, 8),
    for (var i = 5; i >= 0; i--) (i, 8),
  ];
  var format = 0;
  for (final (i, (x, y)) in ring.indexed) {
    if (code.isDark(x, y)) format |= 1 << i;
  }
  format ^= 0x5412;
  expect(format >> 13, 0, reason: 'medium correction');
  final mask = format >> 10 & 7;
  bool flipped(int x, int y) => switch (mask) {
    0 => (x + y).isEven,
    1 => y.isEven,
    2 => x % 3 == 0,
    3 => (x + y) % 3 == 0,
    4 => (x ~/ 3 + y ~/ 2).isEven,
    5 => x * y % 2 + x * y % 3 == 0,
    6 => (x * y % 2 + x * y % 3).isEven,
    _ => ((x + y) % 2 + x * y % 3).isEven,
  };
  // Squares that only help to find and measure the code.
  final spots = version == 1 ? 0 : version ~/ 7 + 2;
  final step = spots < 2 ? 0 : (version * 4 + spots * 2 + 1) ~/ (spots * 2 - 2) * 2;
  final lines = [if (spots > 0) 6, for (var i = spots - 2; i >= 0; i--) n - 7 - i * step];
  bool help(int x, int y) {
    if (x == 6 || y == 6) return true;
    if ((x < 9 && y < 9) || (x >= n - 8 && y < 9) || (x < 9 && y >= n - 8)) return true;
    if (version >= 7 && ((x < 6 && y >= n - 11) || (y < 6 && x >= n - 11))) return true;
    for (final a in lines) {
      for (final b in lines) {
        if ((a == 6 && (b == 6 || b == n - 7)) || (b == 6 && a == n - 7)) continue;
        if ((x - a).abs() < 3 && (y - b).abs() < 3) return true;
      }
    }
    return false;
  }

  // Up and down in columns two wide, from the bottom right.
  final bytes = <int>[], hidden = <bool>[];
  var bits = 0, value = 0, lost = false;
  for (var right = n - 1; right >= 1; right -= 2) {
    if (right == 6) right = 5;
    final up = (right + 1) & 2 == 0;
    for (var i = 0; i < n; i++) {
      for (final x in [right, right - 1]) {
        final y = up ? n - 1 - i : i;
        if (help(x, y)) continue;
        value = value << 1 | (code.isDark(x, y) != flipped(x, y) ? 1 : 0);
        lost = lost || code.underMark(x, y);
        if (++bits < 8) continue;
        bytes.add(value);
        hidden.add(lost);
        (bits, value, lost) = (0, 0, false);
      }
    }
  }
  const repair = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24];
  const split = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10];
  final blocks = split[version], extra = repair[version], short = blocks - bytes.length % blocks;
  final size = bytes.length ~/ blocks - extra;
  final data = List.generate(blocks, (_) => <int>[]);
  final gone = List.filled(blocks, 0);
  var at = 0;
  for (var i = 0; i < size + 1 + extra; i++) {
    for (var b = 0; b < blocks; b++) {
      if (i == size && b < short) continue;
      if (i <= size) data[b].add(bytes[at]);
      if (hidden[at]) gone[b]++;
      at++;
    }
  }
  // Four bits say that bytes follow, then how many, then they do.
  final all = [for (final block in data) ...block];
  int half(int i) => i.isEven ? all[i ~/ 2] >> 4 : all[i ~/ 2] & 15;
  expect(half(0), 4, reason: 'bytes');
  final wide = version < 10 ? 2 : 4;
  final length = Iterable<int>.generate(wide, (i) => half(1 + i)).fold(0, (t, h) => t << 4 | h);
  final from = 1 + wide;
  return (
    text: utf8.decode([
      for (var i = 0; i < length; i++) half(from + i * 2) << 4 | half(from + i * 2 + 1),
    ]),
    blocks: [for (final g in gone) (lost: g, spare: extra ~/ 2)],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// What failed is written to the log. Tests that make things fail keep it quiet.
  void hush() {
    final log = debugPrint;
    debugPrint = (_, {wrapWidth}) {};
    addTearDown(() => debugPrint = log);
  }

  /// An empty screen, and a place on it to call things from.
  Future<BuildContext> screen(WidgetTester tester, {Backend? backend, Alerts? alerts}) async {
    await tester.pumpWidget(
      app(const SizedBox.expand(), backend: backend ?? FakeBackend(), alerts: alerts),
    );
    return tester.element(find.byType(Scaffold));
  }

  /// Turns on "reduce motion" the way the phone's settings do.
  void holdStill(WidgetTester tester) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  /// Lets things move for a while. Art that loops never settles by itself.
  Future<void> settle(WidgetTester tester, [int ms = 1000]) async {
    for (var t = 0; t < ms; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// What was copied, newest last.
  List<String> clipboard(WidgetTester tester) {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      }
      return null;
    });
    return copied;
  }

  group('planning reminders', () {
    final now = DateTime(2026, 12, 24, 9, 30); // A Thursday.

    test('covers every dose of the next 7 days, soonest first', () {
      final plan = planReminders([sampleReminder()], now);
      expect(plan, hasLength(14));
      expect(plan.first.at, DateTime(2026, 12, 24, 20));
      expect(plan.last.at, DateTime(2026, 12, 31, 8));
      expect(plan.first.title, 'Time for Metformin 500');
      expect(plan.first.body, '1 tablet, after food');
    });

    test('gives the same dose the same number, whenever it is planned', () {
      final today = planReminders([sampleReminder()], now);
      final tomorrow = planReminders([
        sampleReminder(),
        sampleReminder(id: 'rem_2', medicine: 'Atorvastatin 10'),
      ], now.add(const Duration(days: 1)));
      final byTime = {for (final a in today) a.at: a.id};
      expect(byTime.values.toSet(), hasLength(14));
      expect([for (final a in tomorrow) byTime[a.at]].nonNulls, hasLength(12));
      for (final a in tomorrow) {
        expect(a.id, byTime[a.at] ?? a.id);
        expect(
          a.id,
          inInclusiveRange(0x40000000, 0x7FFFFFFF),
          reason: 'fits a phone, clear of notices',
        );
      }
    });

    test('joins what falls in the same minute', () {
      final plan = planReminders(
        [
          sampleReminder(times: [480]),
          sampleReminder(
            id: 'b',
            medicine: 'Vitamin D',
            dose: '1 capsule',
            meal: MealTiming.any,
            times: [480],
          ),
          sampleReminder(
            id: 'c',
            medicine: 'Cough syrup',
            dose: '10 ml',
            patientId: 'pat_1',
            times: [480, 481],
          ),
        ],
        now,
        names: {'pat_1': 'Meera'},
      );
      expect(plan, hasLength(14));
      expect(plan.first.title, 'Time for 3 medicines');
      expect(
        plan.first.body,
        'Metformin 500, 1 tablet, after food\n'
        'Vitamin D, 1 capsule\n'
        'Cough syrup for Meera, 10 ml, after food',
      );
      expect(plan[1].title, 'Time for Cough syrup for Meera');
    });

    test('leaves out doses that are past, done, paused or not for that day', () {
      List<DateTime> days(Reminder r, {List<DoseLog> logs = const []}) => [
        for (final a in planReminders([r], now, logs: logs)) a.at,
      ];
      expect(days(sampleReminder(active: false)), isEmpty);
      expect(days(sampleReminder(times: [9 * 60 + 30])).first, DateTime(2026, 12, 25, 9, 30));
      expect(days(sampleReminder(times: [480], weekdays: [DateTime.monday, DateTime.friday])), [
        DateTime(2026, 12, 25, 8),
        DateTime(2026, 12, 28, 8),
      ]);
      expect(days(sampleReminder(times: [480], startsOn: DateTime(2026, 12, 30))), [
        DateTime(2026, 12, 30, 8),
        DateTime(2026, 12, 31, 8),
      ]);
      expect(days(sampleReminder(times: [480], endsOn: DateTime(2026, 12, 26))), [
        DateTime(2026, 12, 25, 8),
        DateTime(2026, 12, 26, 8),
      ]);
      final taken = DoseLog(
        id: 'dose_1',
        userId: 'usr_1',
        reminderId: 'rem_1',
        dueAt: DateTime(2026, 12, 24, 20),
        state: DoseState.taken,
        at: now,
      );
      expect(days(sampleReminder(), logs: [taken]).first, DateTime(2026, 12, 25, 8));
      // Its time was moved since, or the phone is in another country now.
      final earlier = taken.copyWith(dueAt: DateTime(2026, 12, 24, 18, 30));
      expect(days(sampleReminder(), logs: [earlier]).first, DateTime(2026, 12, 25, 8));
    });

    test('never holds more than asked, and says so when it runs dry', () {
      const keep = 'Open the app to keep your reminders coming.';
      final hourly = sampleReminder(times: [for (var h = 0; h < 24; h++) h * 60]);
      final plan = planReminders([hourly], now);
      expect(plan, hasLength(60));
      expect(plan.last.body, '1 tablet, after food\n$keep');
      expect(plan.where((a) => a.body.contains(keep)), hasLength(1));

      final week = planReminders([sampleReminder()], now);
      expect(week.last.body, endsWith(keep));
      // A course that ends this week needs nobody to come back for more.
      final course = planReminders([sampleReminder(endsOn: DateTime(2026, 12, 27))], now);
      expect(course.where((a) => a.body.contains('Open the app')), isEmpty);
      // Weekly doses still go on after the 7 days.
      final weekly = planReminders([
        sampleReminder(times: [480], weekdays: [DateTime.sunday]),
      ], now);
      expect(weekly.single.body, endsWith(keep));
    });

    test('names nobody and nothing on a private lock screen', () {
      final plan = planReminders(
        [
          sampleReminder(),
          sampleReminder(id: 'b', medicine: 'Sertraline', patientId: 'pat_1', times: [480]),
        ],
        now,
        names: {'pat_1': 'Meera'},
        private: true,
      );
      expect(plan.map((a) => a.title).toSet(), {
        'Time for your medicine',
        'Time for your medicines',
      });
      expect(plan.map((a) => a.body).toSet(), {
        'Open the app to see what to take.',
        'Open the app to see what to take, and to keep your reminders coming.',
      });
    });
  });

  group('notice words', () {
    Notice notice(NoticeKind kind, String title) => Notice(
      id: 'n',
      userId: 'u',
      kind: kind,
      title: title,
      body: 'Sertraline 50',
      at: DateTime(2026),
    );

    test('are as written, unless they should be private', () {
      final chat = notice(NoticeKind.chat, 'Meera');
      expect(noticeWords(chat), (title: 'Meera', body: 'Sertraline 50'));
      expect(noticeWords(chat, private: true), (title: 'New message', body: ''));
      for (final kind in NoticeKind.values) {
        expect(noticeWords(notice(kind, 'Title'), private: true).body, isEmpty);
      }
    });

    test('keep what gives nothing away about an order', () {
      String said(String title) =>
          noticeWords(notice(NoticeKind.order, title), private: true).title;
      expect(said('Order P-1042 is packed'), 'Order P-1042 is packed');
      expect(said('Vikram is at your door'), 'Vikram is at your door');
      expect(said('Sertraline is back in stock'), 'Order update');
      // A name can look like the number of an order, and so can a batch.
      expect(said('Vitamin B-12 is not available'), 'Order update');
      expect(said('Amoxicillin P-500 is out of stock'), 'Order update');
    });

    test('say that a recall matters, but not which medicine', () {
      for (final batch in ['KV-9457', 'P-1207', 'KVP9457']) {
        for (final title in [
          'Stop taking Sertraline 50 from batch $batch',
          'Sertraline 50 from batch $batch is not recalled',
        ]) {
          final words = noticeWords(notice(NoticeKind.order, title), private: true);
          expect(words, (title: 'Safety alert about a medicine you bought', body: ''));
        }
      }
    });
  });

  group('phone notifications', () {
    late FakePhone phone;
    late PhoneAlerts alerts;
    // The phone refuses reminders in the past, so these are in the real future.
    final now = DateTime.now();
    final daily = sampleReminder(times: [(now.hour * 60 + now.minute + 90) % 1440]);
    final other = sampleReminder(
      id: 'b',
      medicine: 'Vitamin D',
      times: [(now.hour * 60 + now.minute + 150) % 1440],
    );
    setUp(() {
      phone = FakePhone();
      alerts = PhoneAlerts();
    });
    Set<Object?> titles() => {for (final n in phone.waiting.values) n['title']};
    Object? detail(Map<Object?, Object?> note, String key) =>
        (note['platformSpecifics']! as Map<Object?, Object?>)[key];

    test('hand the week to the phone once, then only what changed', () async {
      await alerts.syncReminders([daily], now);
      expect(phone.waiting, hasLength(7));
      final first = phone.waiting.values.first;
      expect(first['title'], 'Time for Metformin 500');
      expect(first['timeZoneName'], 'Asia/Kolkata');
      expect(first['payload'], startsWith('${Paths.customerCare}|'));
      expect(detail(first, 'scheduleMode'), 'exactAllowWhileIdle');
      expect(detail(first, 'channelId'), 'doses');
      final due = DateTime.parse('${first['scheduledDateTime']}');
      expect(due.hour * 60 + due.minute, daily.times.single);

      phone.calls.clear();
      await alerts.syncReminders([daily], now);
      expect(phone.count('zonedSchedule'), 0);

      await alerts.syncReminders([daily, other], now);
      // The week's last one no longer says that it is the last.
      expect(phone.count('zonedSchedule'), inInclusiveRange(7, 8));
      expect(phone.waiting, hasLength(14));

      await alerts.syncReminders([other], now);
      expect(phone.count('cancel'), 7);
      expect(titles(), {'Time for Vitamin D'});
    });

    test('are sent again after a restart, because Android may have lost its alarms', () async {
      await alerts.syncReminders([daily], now);
      phone.calls.clear();
      await PhoneAlerts().syncReminders([daily], now);
      expect(phone.count('zonedSchedule'), 7);
    });

    test('follow the time zone and the permission for exact alarms', () async {
      phone.onTheMinute = false;
      await alerts.syncReminders([daily], now);
      expect(detail(phone.waiting.values.first, 'scheduleMode'), 'inexactAllowWhileIdle');
      phone
        ..calls.clear()
        ..onTheMinute = true;
      await alerts.syncReminders([daily], now);
      expect(phone.count('zonedSchedule'), 7);
      expect(detail(phone.waiting.values.first, 'scheduleMode'), 'exactAllowWhileIdle');
      phone
        ..calls.clear()
        ..zone = 'Asia/Dubai';
      await alerts.syncReminders([daily], now);
      expect(phone.count('zonedSchedule'), 7);
      expect(phone.waiting.values.first['timeZoneName'], 'Asia/Dubai');
    });

    test('end up as the newest plan when several come at once', () async {
      final first = alerts.syncReminders([daily], now);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(phone.waiting, isNotEmpty);
      final second = alerts.syncReminders([daily, other], now);
      final third = alerts.syncReminders([other], now);
      await Future.wait([first, second, third]);
      expect(titles(), {'Time for Vitamin D'});
      expect(phone.waiting, hasLength(7));
      expect(phone.count('zonedSchedule'), lessThan(14));
    });

    test('are all gone after signing out, also in the middle of a change', () async {
      final sync = alerts.syncReminders([daily], now);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final clear = alerts.clear();
      await Future.wait([sync, clear]);
      expect(phone.waiting, isEmpty);
      expect(phone.calls.last, 'cancelAll');
    });

    test('leave the screen once the medicine is taken', () async {
      final before = now.subtract(const Duration(hours: 1));
      final due = DateTime(before.year, before.month, before.day, before.hour, before.minute);
      final r = sampleReminder(times: [due.hour * 60 + due.minute]);
      final id = planReminders([r], due.subtract(const Duration(minutes: 5))).first.id;
      DoseLog log(Reminder r) => DoseLog(
        id: 'dose_${r.id}',
        userId: r.userId,
        reminderId: r.id,
        dueAt: due,
        state: DoseState.taken,
        at: now,
      );
      // One rang. Another phone held it back to save battery, and will still ring.
      phone
        ..shown[id] = {'id': id}
        ..shown[7] = {'id': 7}
        ..waiting[id] = {'id': id};
      await alerts.syncReminders([r], now);
      expect(phone.shown.keys, [id, 7]);
      expect(phone.waiting.keys, contains(id));

      // Two medicines share it, and only one is taken.
      final both = [r, sampleReminder(id: 'b', medicine: 'Vitamin D', times: r.times)];
      await alerts.syncReminders(both, now, logs: [log(r)]);
      expect(phone.shown.keys, [id, 7]);

      await alerts.syncReminders(both, now, logs: [log(r), log(both.last)]);
      expect(phone.shown.keys, [7], reason: 'news stays until someone reads it');
      expect(phone.waiting.keys, isNot(contains(id)));

      // Yesterday's news about a medicine helps nobody.
      phone.shown[id] = {'id': id};
      await alerts.syncReminders([r], now.add(const Duration(days: 1)));
      expect(phone.shown.keys, [7]);
    });

    test('of one person never stay for the next', () async {
      await alerts.syncReminders([daily], now);
      phone.calls.clear();
      await Future.wait([
        alerts.clear(),
        alerts.syncReminders([other], now),
      ]);
      expect(phone.calls, contains('cancelAll'));
      expect(titles(), {'Time for Vitamin D'});
    });

    test('show news only while the app is out of sight', () async {
      final news = Notice(
        id: 'ntc_1',
        userId: 'usr_1',
        kind: NoticeKind.chat,
        title: 'Copperpod Pharmacy',
        body: 'Your syrup is here',
        route: '/c/chat/1',
        at: now,
      );
      final binding = TestWidgetsFlutterBinding.instance;
      await alerts.show(news);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await alerts.show(news);
      expect(phone.shown, isEmpty);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      await alerts.show(news);
      await alerts.show(news);
      final note = phone.shown.values.single;
      expect(note['id'], isA<int>().having((id) => id, 'number', lessThan(0x40000000)));
      expect(note['title'], 'Copperpod Pharmacy');
      expect(note['body'], 'Your syrup is here');
      expect(note['payload'], '/c/chat/1');
      expect(detail(note, 'channelId'), 'messages');

      await alerts.show(news, private: true);
      expect(phone.shown.values.single['title'], 'New message');
      expect(phone.shown.values.single['body'], isNull);

      await alerts.show(news.copyWith(id: 'ntc_2', kind: NoticeKind.offer));
      expect(phone.shown, hasLength(2));
      expect(detail(phone.shown.values.last, 'channelId'), 'offers');

      // Somebody can switch these off and still be reminded of every dose.
      await alerts.show(news.copyWith(id: 'ntc_3', kind: NoticeKind.reminder));
      expect(detail(phone.shown.values.last, 'channelId'), 'refills');
    });

    test('ring for new work on a channel of its own, and leave once it was read', () async {
      final news = Notice(
        id: 'ntc_1',
        userId: 'usr_1',
        kind: NoticeKind.order,
        title: 'New order P-1',
        route: '/s/order/1',
        at: now,
      );
      final binding = TestWidgetsFlutterBinding.instance
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      await alerts.show(news, rings: true);
      final note = phone.shown.values.single;
      expect(detail(note, 'channelId'), 'work');
      expect(detail(note, 'sound'), 'new_work');
      await alerts.show(news.copyWith(id: 'ntc_2'));
      expect(detail(phone.shown.values.last, 'channelId'), 'orders');
      expect(detail(phone.shown.values.last, 'sound'), isNull);

      await alerts.settle(['ntc_1', 'ntc_3']);
      expect(phone.shown, hasLength(1));
      expect(detail(phone.shown.values.single, 'channelId'), 'orders');
      phone.broken = true;
      await alerts.settle(['ntc_2']);
    });

    test('open their page when tapped, also when that starts the app', () async {
      final opened = <String>[];
      phone.startedBy = '/c/order/1';
      await alerts.init(onOpen: opened.add);
      await phone.tap('${Paths.customerCare}|Asia/Kolkata|exact');
      await phone.tap('');
      expect(opened, ['/c/order/1', Paths.customerCare]);
    });

    test('know a no from a phone that no longer asks', () async {
      expect(await alerts.access(ask: true), AlertAccess.granted);
      expect(phone.count('requestNotificationsPermission'), 0);
      phone
        ..allowed = false
        ..says = false;
      expect(await alerts.access(), AlertAccess.denied);
      expect(await alerts.access(ask: true), AlertAccess.blocked);
      phone.thinks = const Duration(milliseconds: 650);
      expect(await alerts.access(ask: true), AlertAccess.denied);
      phone.says = true;
      expect(await alerts.access(ask: true), AlertAccess.granted);
    });

    test('ask for exact alarms only when told to', () async {
      phone.onTheMinute = false;
      expect(await alerts.exact(), isFalse);
      expect(phone.count('requestExactAlarmsPermission'), 0);
      expect(await alerts.exact(ask: true), isTrue);
      expect(await alerts.exact(), isTrue);
    });

    test('never get in the way when the phone fails', () async {
      hush();
      phone.broken = true;
      await alerts.init(onOpen: (_) {});
      expect(await alerts.access(ask: true), AlertAccess.denied);
      expect(await alerts.exact(ask: true), isFalse);
      await alerts.syncReminders([daily], now);
      await alerts.openSettings();
      await alerts.clear();
      expect(phone.waiting, isEmpty);
    });

    test('fall back to the icon of the app', () async {
      phone.noIcon = true;
      await alerts.syncReminders([daily], now);
      expect(phone.count('initialize'), 2);
      expect(phone.waiting, hasLength(7));
    });

    test('work the same way on an iPhone', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      phone = FakePhone();
      alerts = PhoneAlerts();
      await alerts.syncReminders([daily], now);
      expect(phone.waiting, hasLength(7));
      expect(detail(phone.waiting.values.first, 'interruptionLevel'), isNotNull);
      // An iPhone never loses them, so a new start sends nothing twice.
      phone.calls.clear();
      await PhoneAlerts().syncReminders([daily], now);
      expect(phone.count('zonedSchedule'), 0);
      await alerts.syncReminders([other], now);
      expect(titles(), {'Time for Vitamin D'});
      phone
        ..allowed = false
        ..says = false;
      expect(await alerts.access(ask: true), AlertAccess.blocked);
      expect(await alerts.exact(), isTrue);
    });
  });

  group('reminders of the signed-in person', () {
    late FakeBackend backend;
    late FakeAlerts alerts;
    late ProviderContainer container;
    setUp(() {
      backend = FakeBackend();
      alerts = FakeAlerts();
      backend.db
        ..put(
          Col.users,
          samplePerson(
            'usr_1',
            patients: const [Patient(id: 'pat_1', name: 'Meera', relation: 'Mother')],
          ),
        )
        ..put(Col.reminders, sampleReminder())
        ..put(Col.reminders, sampleReminder(id: 'rem_2', userId: 'usr_2', medicine: 'Vitamin D'));
      container = ProviderContainer(
        overrides: [
          firstBackendProvider.overrideWithValue(backend),
          alertsProvider.overrideWithValue(alerts),
          storeProvider.overrideWithValue(MemoryStore()),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 24, 9, 30)),
        ],
      );
      addTearDown(container.dispose);
    });
    Future<void> signIn(String? id) async {
      backend.session.value = id == null
          ? null
          : Session(userId: id, role: Role.customer, token: '');
      await container.pump();
    }

    test('are kept up to date, and private when asked', () async {
      container.listen(reminderAlertsProvider, (_, _) {});
      expect(alerts.did, ['clear']);
      await signIn('usr_1');
      expect(alerts.did, ['clear', 'sync']);
      expect(alerts.planned!.map((r) => r.medicine), ['Metformin 500']);
      expect(alerts.names, {'pat_1': 'Meera'});
      expect(alerts.private, isFalse);

      backend.db.put(Col.reminders, sampleReminder(id: 'rem_3', medicine: 'Iron'));
      backend.feed.add({Col.reminders});
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(alerts.planned, hasLength(2));

      container.read(settingsProvider.notifier).change((s) => s.copyWith(privateAlerts: true));
      await container.pump();
      expect(alerts.private, isTrue);
    });

    test('are cleared for the next person, and when nobody is left', () async {
      backend.db.put(Col.users, samplePerson('usr_2'));
      backend.session.value = const Session(userId: 'usr_1', role: Role.customer, token: '');
      container.listen(reminderAlertsProvider, (_, _) {});
      // The app was closed and opened again: nothing to clear.
      expect(alerts.did, ['sync']);
      await signIn('usr_2');
      expect(alerts.did, ['sync', 'clear', 'sync']);
      expect(alerts.planned!.map((r) => r.medicine), ['Vitamin D']);
      await signIn(null);
      expect(alerts.did.last, 'clear');
      expect(alerts.planned, isNull);
    });

    test('are left alone while the account is loading, and when the app closes', () async {
      backend.db.remove(Col.users, 'usr_1');
      backend.session.value = const Session(userId: 'usr_1', role: Role.customer, token: '');
      container.listen(reminderAlertsProvider, (_, _) {});
      expect(alerts.did, isEmpty);
      backend.db.put(Col.users, samplePerson('usr_1'));
      backend.feed.add({Col.users});
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(alerts.did, ['sync']);
      container.dispose();
      expect(alerts.did, ['sync']);
    });
  });

  group('asking to notify', () {
    Future<List<AlertAccess>> ask(
      WidgetTester tester,
      FakeAlerts alerts, [
      AlertTopic topic = AlertTopic.reminders,
    ]) async {
      final context = await screen(tester, alerts: alerts);
      final said = <AlertAccess>[];
      askForAlerts(context, topic).then(said.add).ignore();
      await settle(tester);
      return said;
    }

    testWidgets('says nothing when it is already allowed', (tester) async {
      final alerts = FakeAlerts(now: AlertAccess.granted);
      expect(await ask(tester, alerts), [AlertAccess.granted]);
      expect(alerts.asked, 0);
    });

    testWidgets('gives the reason first, and then lets the phone ask', (tester) async {
      final alerts = FakeAlerts();
      final said = await ask(tester, alerts);
      expect(find.text('Medicine reminders'), findsOneWidget);
      expect(alerts.asked, 0);
      await tester.tap(find.text('Turn on reminders'));
      await settle(tester);
      expect(alerts.asked, 1);
      expect(said, [AlertAccess.granted]);
      expect(find.text('Medicine reminders'), findsNothing);
    });

    testWidgets('goes on to exact alarms where the phone holds reminders back', (tester) async {
      final alerts = FakeAlerts(onTime: false);
      final said = await ask(tester, alerts);
      await tester.tap(find.text('Turn on reminders'));
      await settle(tester);
      expect(find.text('Reminders on time'), findsOneWidget);
      expect(find.text('Medicine reminders'), findsNothing);
      expect(said, isEmpty);
      await tester.tap(find.text('Allow alarms'));
      await settle(tester);
      expect(alerts.askedExact, 1);
      expect(said, [AlertAccess.granted]);
    });

    testWidgets('moves on without motion as well', (tester) async {
      holdStill(tester);
      final alerts = FakeAlerts(onTime: false);
      final said = await ask(tester, alerts);
      await tester.tap(find.text('Turn on reminders'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Reminders on time'), findsOneWidget);
      expect(find.text('Medicine reminders'), findsNothing);
      await tester.tap(find.text('Allow alarms'));
      await settle(tester);
      expect(said, [AlertAccess.granted]);
    });

    testWidgets('takes reminders that may be late for a yes as well', (tester) async {
      final alerts = FakeAlerts(onTime: false);
      final said = await ask(tester, alerts);
      await tester.tap(find.text('Turn on reminders'));
      await settle(tester);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(alerts.askedExact, 0);
      expect(said, [AlertAccess.granted]);
    });

    testWidgets('does not speak of alarms when it is about orders', (tester) async {
      final said = await ask(tester, FakeAlerts(onTime: false), AlertTopic.orders);
      expect(find.text('Order updates'), findsOneWidget);
      await tester.tap(find.text('Turn on notifications'));
      await settle(tester);
      expect(said, [AlertAccess.granted]);
    });

    testWidgets('says what a no means, once', (tester) async {
      final alerts = FakeAlerts(answer: AlertAccess.denied);
      final said = await ask(tester, alerts);
      await tester.tap(find.text('Turn on reminders'));
      await settle(tester);
      expect(said, [AlertAccess.denied]);
      expect(find.text('Reminders only show inside the app'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      expect(alerts.settings, 1);
      await settle(tester, 6000);
    });

    testWidgets('takes not now for an answer', (tester) async {
      final alerts = FakeAlerts();
      final said = await ask(tester, alerts);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(said, [AlertAccess.denied]);
      expect(alerts.asked, 0);
      expect(find.textContaining('only show inside'), findsNothing);
    });

    testWidgets('shows the way to the settings when the phone no longer asks', (tester) async {
      final alerts = FakeAlerts(answer: AlertAccess.blocked);
      final said = await ask(tester, alerts);
      await tester.tap(find.text('Turn on reminders'));
      await settle(tester);
      expect(find.text('Notifications are off'), findsOneWidget);
      await tester.tap(find.text('Open settings'));
      await settle(tester);
      expect(alerts.settings, 1);
      // Back without a change: still there.
      void come(AppLifecycleState state) => tester.binding.handleAppLifecycleStateChanged(state);
      come(AppLifecycleState.inactive);
      come(AppLifecycleState.resumed);
      await settle(tester);
      expect(said, isEmpty);
      // Back with it switched on: done.
      come(AppLifecycleState.inactive);
      alerts.now = AlertAccess.granted;
      come(AppLifecycleState.resumed);
      await settle(tester);
      expect(said, [AlertAccess.granted]);
      expect(find.text('Notifications are off'), findsNothing);
    });
  });

  group('opening other apps', () {
    late List<(String, LaunchMode)> opened;
    late bool Function(Uri uri) works;
    setUp(() {
      opened = [];
      works = (_) => true;
      final real = Launch.opener;
      Launch.opener = (uri, mode) async {
        opened.add(('$uri', mode));
        return works(uri);
      };
      addTearDown(() => Launch.opener = real);
    });
    List<String> links() => [for (final (link, _) in opened) link];

    testWidgets('dials and mails', (tester) async {
      final context = await screen(tester);
      if (!context.mounted) return;
      expect(await Launch.call(context, '98765 43210'), isTrue);
      if (!context.mounted) return;
      await Launch.call(context, '+91 98765-43210');
      if (!context.mounted) return;
      await Launch.email(context, 'hello@example.com', subject: 'Order P-1042', body: 'a+b?');
      expect(links(), [
        'tel:9876543210',
        'tel:+919876543210',
        'mailto:hello@example.com?subject=Order%20P-1042&body=a%2Bb%3F',
      ]);
      expect(opened.map((o) => o.$2).toSet(), {LaunchMode.externalApplication});
    });

    testWidgets('finds people on WhatsApp whatever way the number is written', (tester) async {
      final context = await screen(tester);
      for (final phone in ['98765 43210', '098765 43210', '+91 98765 43210', '+44 20 7946 0958']) {
        if (context.mounted) await Launch.whatsapp(context, phone, text: 'Hello, there');
      }
      expect(links(), [
        for (var i = 0; i < 3; i++) 'https://wa.me/919876543210?text=Hello%2C%20there',
        'https://wa.me/442079460958?text=Hello%2C%20there',
      ]);
    });

    testWidgets('opens web pages, and nothing else', (tester) async {
      final context = await screen(tester);
      for (final url in [
        'pharmacy.example.com/care',
        ' http://example.com ',
        'file:///etc/hosts',
        'intent://scan',
        'javascript:alert(1)',
      ]) {
        if (context.mounted) await Launch.web(context, url);
      }
      expect(opened, [
        ('https://pharmacy.example.com/care', LaunchMode.platformDefault),
        ('http://example.com', LaunchMode.platformDefault),
      ]);
      await settle(tester, 6000);
    });

    testWidgets('leads the way in Google Maps, then any map, then the web', (tester) async {
      final context = await screen(tester);
      works = (uri) => uri.scheme == 'https';
      await Launch.directions(
        context,
        const GeoPoint(12.9698, 77.6421),
        name: 'Asha & Meera',
        twoWheeler: true,
      );
      expect(links(), [
        'google.navigation:q=12.9698,77.6421&mode=l',
        'geo:12.9698,77.6421?q=12.9698,77.6421(Asha%20%26%20Meera)',
        'https://www.google.com/maps/dir/?api=1&destination=12.9698,77.6421&travelmode=two-wheeler',
      ]);
    });

    testWidgets('uses Apple Maps on an iPhone', (tester) async {
      final context = await screen(tester);
      await Launch.directions(context, const GeoPoint(12.9698, 77.6421));
      expect(links(), ['https://maps.apple.com/?daddr=12.9698,77.6421&dirflg=d']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('offers to copy what did not open', (tester) async {
      final copied = clipboard(tester);
      final context = await screen(tester);
      works = (_) => false;
      expect(await Launch.call(context, '98765 43210'), isFalse);
      await settle(tester);
      expect(find.text('This phone cannot make calls. The number is 98765 43210.'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      expect(copied, ['98765 43210']);
      await settle(tester);
      if (!context.mounted) return;
      await Launch.directions(context, const GeoPoint(1, 2), address: '12th Main');
      await settle(tester);
      await tester.tap(find.text('Copy'));
      expect(copied.last, '12th Main');
      await settle(tester, 6000);
    });

    testWidgets('leads to the settings, or says where they are', (tester) async {
      const channel = MethodChannel('flutter.baseflow.com/geolocator');
      final messenger = tester.binding.defaultBinaryMessenger;
      bool? answer = true;
      messenger.setMockMethodCallHandler(channel, (call) async => answer);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final context = await screen(tester);
      expect(await Launch.settings(context), isTrue);
      await settle(tester);
      expect(find.textContaining('settings'), findsNothing);
      answer = false;
      if (!context.mounted) return;
      expect(await Launch.settings(context), isFalse);
      await settle(tester);
      expect(find.textContaining('Open your phone’s settings'), findsOneWidget);
      await settle(tester, 6000);
    });

    testWidgets('leaves the people of the demo alone', (tester) async {
      final context = await screen(tester);
      for (final (go, phone) in [
        (Launch.call, '55500 00001'),
        (Launch.call, '+91 55500 00003'),
        (Launch.whatsapp, '055500-00002'),
      ]) {
        if (!context.mounted) return;
        expect(await go(context, phone), isFalse);
        await settle(tester);
        expect(find.text('Demo numbers cannot be called'), findsOneWidget, reason: phone);
        expect(find.text('Copy'), findsNothing);
        await settle(tester, 6000);
      }
      expect(opened, isEmpty);
    });

    testWidgets('leaves whoever has the number alone that was typed to look at the demo', (
      tester,
    ) async {
      final world = buildDemoWorld(DateTime(2026, 6, 18, 11, 20));
      final demo = LocalBackend.inMemory(world.db, world.vault);
      addTearDown(() => demo.dispose().ignore());
      const number = '98765 43210';
      await demo.enter(Role.rider, phone: number);
      final context = await screen(tester, backend: demo);
      if (!context.mounted) return;
      expect(await Launch.call(context, '+91 $number'), isFalse);
      await settle(tester, 6000);
      expect(opened, isEmpty);
      // The number of somebody who is not in the demo, such as a doctor, still works.
      if (!context.mounted) return;
      expect(await Launch.call(context, '98765 43211'), isTrue);
      expect(links(), ['tel:9876543211']);
    });

    testWidgets('does not call nobody', (tester) async {
      final context = await screen(tester);
      expect(await Launch.call(context, ' '), isFalse);
      await settle(tester);
      expect(find.text('There is no phone number here.'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
      expect(opened, isEmpty);
      await settle(tester, 6000);
    });
  });

  group('photos', () {
    Future<ui.Image> look(Uint8List bytes) async =>
        (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
    Future<int> colour(ui.Image image, int x, int y) async =>
        (await image.toByteData())!.getUint32((y * image.width + x) * 4) >>> 8;

    test('lose where and when they were taken, and stay the right way up', () async {
      expect(latin1.decode(phoneJpeg), allOf(contains('TestPhone'), contains('secret note')));
      final clean = await Photos.prepare(phoneJpeg);
      for (final trace in ['TestPhone', '2026', 'Home address', 'secret note', 'Photoshop']) {
        expect(latin1.decode(clean), isNot(contains(trace)));
      }
      expect(clean.length, lessThan(phoneJpeg.length));
      for (final photo in [phoneJpeg, clean]) {
        final image = await look(photo);
        expect((image.width, image.height), (32, 48));
        // The red corner turns with the photo, from the left to the right.
        expect(await colour(image, 26, 6) >> 16, greaterThan(180));
        expect(await colour(image, 6, 6) & 0xFF, greaterThan(150));
      }
      // Once is enough.
      expect(await Photos.prepare(clean), clean);
    });

    test('that are PNG files lose their notes too, and what hides behind the end', () async {
      final clean = await Photos.prepare(
        Uint8List.fromList([...notedPng, ...'the old one'.codeUnits]),
      );
      for (final trace in ['Home address', 'TestPhone', 'eXIf', 'the old one']) {
        expect(latin1.decode(clean), isNot(contains(trace)));
      }
      expect((await look(clean)).width, 6);
    });

    test('are turned down with a reason', () async {
      Future<void> refused(List<int> bytes, String why) => expectLater(
        Photos.prepare(Uint8List.fromList(bytes)),
        throwsA(isA<AppFault>().having((f) => f.message, 'message', contains(why))),
      );
      await refused(const [], 'cannot show this kind of file');
      await refused('%PDF-1.7 a prescription'.codeUnits, 'cannot show this kind of file');
      await refused([...phoneJpeg, ...Uint8List(Photos.maxBytes)], 'too large');
      await refused(phoneJpeg.sublist(0, 60), 'damaged');
      await refused(notedPng.sublist(0, notedPng.length - 20), 'damaged');
      await refused(const [0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 2], 'damaged');
    });

    group('sheet', () {
      late FakeBackend backend;
      setUp(() {
        backend = FakeBackend();
        final real = Photos.picker;
        addTearDown(() => Photos.picker = real);
      });

      Future<List<String?>> open(
        WidgetTester tester,
        FakePicker picker, {
        bool samples = true,
        ImageSource? from,
      }) async {
        Photos.picker = picker;
        final context = await screen(tester, backend: backend);
        final got = <String?>[];
        Photos.pick(context, samples: samples, from: from).then(got.add).ignore();
        await develop(tester);
        await settle(tester);
        return got;
      }

      Future<void> tap(WidgetTester tester, String label) async {
        await tester.tap(find.text(label));
        await develop(tester);
        await settle(tester);
      }

      testWidgets('stores a photo from the camera, without its trail', (tester) async {
        final picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
        final got = await open(tester, picker);
        await tap(tester, 'Camera');
        expect(picker.opened, [ImageSource.camera]);
        expect(got, ['pic_1']);
        expect(latin1.decode(backend.photos['pic_1']!), isNot(contains('TestPhone')));
        expect(find.text('Camera'), findsNothing);
      });

      testWidgets('waits while someone changes their mind', (tester) async {
        final picker = FakePicker((_) async => null);
        final got = await open(tester, picker);
        await tap(tester, 'Gallery');
        await tap(tester, 'Camera');
        expect(picker.opened, [ImageSource.gallery, ImageSource.camera]);
        expect(got, isEmpty);
        await tester.tapAt(const Offset(20, 20));
        await settle(tester);
        expect(got, [null]);
      });

      testWidgets('opens at once what a page has a button for', (tester) async {
        final picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
        final got = await open(tester, picker, from: ImageSource.gallery);
        expect(picker.opened, [ImageSource.gallery]);
        expect(got, ['pic_1']);
        expect(find.text('Gallery'), findsNothing);
      });

      testWidgets('leaves with whoever comes back to such a page without a photo', (tester) async {
        final picker = FakePicker((_) async => null);
        final got = await open(tester, picker, from: ImageSource.camera);
        expect(picker.opened, [ImageSource.camera]);
        expect(got, [null]);
        expect(find.text('Camera'), findsNothing);
      });

      testWidgets('stays there when something is in the way', (tester) async {
        hush();
        final picker = FakePicker(
          (source) async => source == ImageSource.camera
              ? throw PlatformException(code: 'camera_access_denied')
              : XFile.fromData(phoneJpeg),
        );
        final got = await open(tester, picker, from: ImageSource.camera);
        expect(got, isEmpty);
        expect(find.textContaining('may not use the camera'), findsOneWidget);
        await tap(tester, 'Gallery');
        expect(got, ['pic_1']);
      });

      testWidgets('opens the camera once, however often it is tapped', (tester) async {
        final visit = Completer<XFile?>();
        final picker = FakePicker((_) => visit.future);
        final got = await open(tester, picker);
        await tester.tap(find.text('Camera'));
        await tester.pump();
        await tester.tap(find.text('Camera'));
        await tester.pump();
        await tester.tap(find.text('Gallery'));
        expect(picker.opened, hasLength(1));
        visit.complete(XFile.fromData(phoneJpeg));
        await develop(tester);
        await settle(tester);
        expect(got, ['pic_1']);
      });

      testWidgets('offers samples in the demo only, and where they make sense', (tester) async {
        final got = await open(tester, FakePicker((_) async => null));
        expect(find.text('Samples'), findsOne);
        await tester.tap(find.bySemanticsLabel('Sample prescription 2'));
        await settle(tester);
        expect(got, ['sample:2']);

        await open(tester, FakePicker((_) async => null), samples: false);
        expect(find.text('Samples'), findsNothing);
        backend = FakeBackend(isDemo: false);
        await open(tester, FakePicker((_) async => null));
        expect(find.text('Samples'), findsNothing);
      });

      testWidgets('says what went wrong, and lets them try again', (tester) async {
        hush();
        Object trouble = PlatformException(code: 'camera_access_denied');
        final got = await open(tester, FakePicker((_) async => throw trouble));
        await tap(tester, 'Camera');
        expect(find.textContaining('may not use the camera'), findsOneWidget);
        expect(find.text('Open settings'), findsOneWidget);

        trouble = PlatformException(code: 'photo_access_denied');
        await tap(tester, 'Gallery');
        expect(find.textContaining('may not see your photos'), findsOneWidget);

        trouble = PlatformException(code: 'no_available_camera');
        await tap(tester, 'Camera');
        expect(find.textContaining('No camera was found'), findsOneWidget);
        expect(find.text('Open settings'), findsNothing);

        trouble = PlatformException(code: 'no_valid_image_uri');
        await tap(tester, 'Gallery');
        expect(find.textContaining('Please choose another one'), findsOneWidget);

        trouble = PlatformException(code: 'invalid_image');
        await tap(tester, 'Camera');
        expect(find.textContaining('could not be added'), findsOneWidget);

        backend.refuse = const AppFault('offline', 'You are offline. Please try again later.');
        Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
        await tap(tester, 'Camera');
        expect(find.text('You are offline. Please try again later.'), findsOneWidget);
        expect(got, isEmpty);

        backend.refuse = null;
        await tap(tester, 'Camera');
        expect(got, ['pic_1']);
      });

      testWidgets('finds the photo that Android kept', (tester) async {
        final got = await open(
          tester,
          FakePicker((_) async => null, camera: false, lost: XFile.fromData(phoneJpeg)),
        );
        expect(find.text('Camera'), findsNothing);
        expect(find.text('The photo you just took'), findsOneWidget);
        await tap(tester, 'Use it');
        expect(got, ['pic_1']);
      });

      testWidgets('stores nothing for someone who already left', (tester) async {
        // While the camera is open, and while the photo is read.
        for (final reading in [false, true]) {
          final visit = Completer<XFile?>(), read = Completer<Uint8List>();
          final got = await open(tester, FakePicker((_) => visit.future));
          await tester.tap(find.text('Camera'));
          if (reading) visit.complete(SlowFile(read.future));
          await tester.pump();
          await tester.pump();
          expect(find.text('Adding your photo'), reading ? findsOneWidget : findsNothing);
          await tester.tapAt(const Offset(20, 20));
          await settle(tester);
          expect(got, [null]);
          if (!reading) visit.complete(SlowFile(read.future));
          read.complete(phoneJpeg);
          await develop(tester);
          await settle(tester);
          expect(backend.photos, isEmpty);
        }
      });
    });
  });

  group('stored photo', () {
    late FakeBackend backend;
    setUp(() => backend = FakeBackend()..photos['pic_a'] = phoneJpeg);

    Future<void> show(WidgetTester tester, List<Widget> photos) async {
      await tester.pumpWidget(
        app(
          Center(child: Wrap(spacing: 8, children: photos)),
          backend: backend,
        ),
      );
      await develop(tester);
      await settle(tester, 400);
    }

    testWidgets('asks for a photo once, and keeps it at hand', (tester) async {
      const small = StoredPhoto('pic_a', width: 90);
      await show(tester, const [small, StoredPhoto('pic_a', width: 200, height: 200)]);
      expect(find.byType(Image), findsNWidgets(2));
      expect(tester.getSize(find.byType(StoredPhoto).first), const Size(90, 120));
      expect(tester.getSize(find.byType(StoredPhoto).last), const Size(200, 200));
      await show(tester, const []);
      await show(tester, const [small]);
      expect(find.byType(Image), findsOneWidget);
      expect(backend.asked, {'pic_a': 1});
    });

    testWidgets('gives a whole photo its own shape, the right way up', (tester) async {
      await show(tester, const [
        StoredPhoto('pic_a', width: 180, height: 180, fit: BoxFit.contain),
      ]);
      expect(tester.getSize(find.byType(Image)), const Size(120, 180));
    });

    testWidgets('draws samples without asking anyone', (tester) async {
      await show(tester, const [StoredPhoto('sample:2', width: 90)]);
      expect(tester.widget<SamplePrescription>(find.byType(SamplePrescription)).photo, 'sample:2');
      expect(backend.asked, isEmpty);
    });

    testWidgets('says so when a photo is gone or broken', (tester) async {
      final handle = tester.ensureSemantics();
      backend.photos['pic_b'] = Uint8List.fromList('not a picture'.codeUnits);
      await show(tester, const [
        StoredPhoto('pic_none', width: 160, label: 'Prescription'),
        StoredPhoto('pic_b', width: 160, label: 'Page 2'),
      ]);
      expect(find.text('Photo not available'), findsNWidgets(2));
      expect(find.bySemanticsLabel('Prescription, not available'), findsOneWidget);
      expect(find.bySemanticsLabel('Page 2, not available'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('comes in once the connection is back', (tester) async {
      backend.link.value = Link.offline;
      await show(tester, const [StoredPhoto('pic_a', width: 160)]);
      expect(find.text('Photo not available'), findsOneWidget);
      backend.link.value = Link.online;
      await develop(tester);
      expect(find.byType(Image), findsOneWidget);
      // It is here now. Later interruptions change nothing.
      backend.link.value = Link.offline;
      await develop(tester);
      backend.link.value = Link.online;
      await develop(tester);
      expect(backend.asked, {'pic_a': 2});
    });

    testWidgets('is dropped before the next person signs in', (tester) async {
      backend.session.value = const Session(userId: 'usr_1', role: Role.customer, token: '');
      await show(tester, const [StoredPhoto('pic_a', width: 160)]);
      await show(tester, const []);
      backend.session.value = const Session(userId: 'usr_2', role: Role.customer, token: '');
      backend.photos.clear();
      await show(tester, const [StoredPhoto('pic_a', width: 160)]);
      expect(find.byType(Image), findsNothing);
      expect(find.text('Photo not available'), findsOneWidget);
    });

    testWidgets('has room for large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, [
        for (final wide in [24.0, 48.0, 72.0, 110.0, 200.0]) StoredPhoto('pic_none', width: wide),
      ]);
      expect(tester.takeException(), isNull);
    });
  });

  group('photo viewer', () {
    late FakeBackend backend;
    const ids = ['pic_a', 'sample:1', 'pic_c'];

    /// Three photos in a row on a phone. Tapping one opens it.
    Future<void> album(WidgetTester tester, {bool still = false}) async {
      usePhone(tester);
      if (still) holdStill(tester);
      backend = FakeBackend();
      backend.photos['pic_a'] = (await tester.runAsync(
        () => samplePhoto(width: 300, height: 400),
      ))!;
      await tester.pumpWidget(
        app(
          Center(
            child: Row(
              children: [
                for (final (i, id) in ids.indexed)
                  Expanded(
                    child: Builder(
                      builder: (context) => GestureDetector(
                        onTap: () => PhotoViewer.open(context, ids, i),
                        child: StoredPhoto(id),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          backend: backend,
        ),
      );
      await develop(tester);
      await settle(tester, 300);
    }

    Future<void> open(WidgetTester tester, [int i = 0]) async {
      await tester.tap(find.byType(StoredPhoto).at(i));
      await tester.pump();
      await develop(tester);
      await settle(tester, 600);
    }

    /// How clearly the photo shows in its own place on the screen behind.
    double inPlace(WidgetTester tester, [int i = 0]) => tester
        .widget<Opacity>(
          find.descendant(of: find.byType(StoredPhoto).at(i), matching: find.byType(Opacity)).first,
        )
        .opacity;

    /// Where the first photo is in the viewer.
    Rect rect(WidgetTester tester) => tester.getRect(find.byType(Image).last);

    /// Moves a finger the way a hand does, in small steps.
    Future<TestGesture> pull(
      WidgetTester tester,
      Offset from,
      Offset by, {
      int ms = 240,
      bool lift = true,
    }) async {
      final finger = await tester.startGesture(from);
      final steps = math.max(ms ~/ 8, 1);
      for (var i = 1; i <= steps; i++) {
        await finger.moveBy(by / steps.toDouble(), timeStamp: Duration(milliseconds: i * 8));
        await tester.pump(const Duration(milliseconds: 8));
      }
      if (lift) await finger.up(timeStamp: Duration(milliseconds: steps * 8));
      return finger;
    }

    final closed = find.byIcon(Icons.close_rounded);
    const middle = Offset(195, 422);

    testWidgets('grows out of the photo and goes back into it', (tester) async {
      await album(tester);
      final thumb = tester.getRect(find.byType(StoredPhoto).first);
      await tester.tap(find.byType(StoredPhoto).first);
      await tester.pump();
      await tester.pump();
      expect(inPlace(tester), 0);
      await tester.pump(const Duration(milliseconds: 1));
      // It starts exactly where the thumbnail was.
      expect(rect(tester).center.dx, closeTo(thumb.center.dx, 6));
      expect(rect(tester).height, closeTo(thumb.height, 24));
      await settle(tester, 600);
      expect(find.text('1 of 3'), findsOneWidget);
      expect(rect(tester), const Rect.fromLTWH(0, 162, 390, 520));

      await tester.tap(closed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 340));
      expect(rect(tester).center.dx, closeTo(thumb.center.dx, 6));
      await settle(tester, 200);
      expect(closed, findsNothing);
      expect(inPlace(tester), 1);
    });

    testWidgets('swipes from one to the next', (tester) async {
      await album(tester);
      await open(tester, 1);
      expect(find.text('2 of 3'), findsOneWidget);
      await pull(tester, const Offset(60, 422), const Offset(260, 4));
      await settle(tester, 800);
      expect(find.text('1 of 3'), findsOneWidget);
      // The place that is empty behind moves along with it.
      expect((inPlace(tester), inPlace(tester, 1)), (0, 1));
      await pull(tester, const Offset(60, 422), const Offset(260, 4));
      await settle(tester, 800);
      expect(find.text('1 of 3'), findsOneWidget, reason: 'there is nothing before the first');
    });

    testWidgets('zooms where it is tapped twice, and out again', (tester) async {
      await album(tester);
      await open(tester);
      Future<void> twice(Offset at) async {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(at);
        await settle(tester, 700);
      }

      final before = rect(tester);
      await twice(const Offset(120, 380));
      expect(rect(tester).width, closeTo(before.width * 2.5, 0.5));
      // What was tapped is still under the finger.
      Offset under(Rect photo) =>
          Offset((120 - photo.left) / photo.width, (380 - photo.top) / photo.height);
      expect((under(rect(tester)) - under(before)).distance, lessThan(0.01));

      // One finger now moves the photo, and neither closes it nor turns the page.
      final zoomed = rect(tester);
      await pull(tester, middle, const Offset(-60, 90));
      await settle(tester, 700);
      expect(rect(tester).top, greaterThan(zoomed.top + 60));
      expect(rect(tester).left, lessThan(zoomed.left - 40));
      expect(find.text('1 of 3'), findsOneWidget);
      // Never further than its edges.
      await pull(tester, middle, const Offset(380, 380), ms: 120);
      await settle(tester, 900);
      expect(rect(tester).left, closeTo(0, 0.5));
      expect(rect(tester).top, closeTo(0, 0.5));

      await twice(middle);
      expect(rect(tester), before);
    });

    testWidgets('zooms between two fingers, within limits', (tester) async {
      await album(tester);
      await open(tester);
      final before = rect(tester);
      Future<void> pinch(double from, double to) async {
        final a = await tester.startGesture(middle - Offset(from / 2, 0), pointer: 11);
        final b = await tester.startGesture(middle + Offset(from / 2, 0), pointer: 12);
        await tester.pump();
        for (var i = 1; i <= 30; i++) {
          final step = Offset((to - from) / 60, 0);
          await a.moveBy(-step);
          await b.moveBy(step);
          await tester.pump(const Duration(milliseconds: 8));
        }
        await a.up();
        await b.up();
        await settle(tester, 700);
      }

      // The first stretch only shows that it is a pinch.
      await pinch(100, 260);
      final wide = rect(tester).width;
      expect(wide, inInclusiveRange(before.width * 1.7, before.width * 2.3));
      await pinch(60, 380);
      expect(rect(tester).width, closeTo(before.width * 5, 1));
      await pinch(380, 40);
      await pinch(380, 40);
      expect(rect(tester), before);
      expect(find.text('1 of 3'), findsOneWidget);
    });

    testWidgets('closes when pulled away, up or down', (tester) async {
      for (final way in [1.0, -1.0]) {
        await album(tester);
        await open(tester);
        await pull(tester, middle, Offset(12, 150 * way), ms: 600);
        await settle(tester, 600);
        expect(closed, findsNothing);
        expect(inPlace(tester), 1);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('closes with a flick, and springs back from a small pull', (tester) async {
      await album(tester);
      await open(tester);
      final before = rect(tester);
      final finger = await pull(tester, middle, const Offset(0, 70), ms: 480, lift: false);
      expect(rect(tester).center.dy, greaterThan(before.center.dy + 40));
      await tester.pump(const Duration(milliseconds: 200));
      await finger.up(timeStamp: const Duration(seconds: 1));
      await settle(tester, 900);
      expect(rect(tester), before);

      await pull(tester, middle, const Offset(0, 80), ms: 64);
      await settle(tester, 600);
      expect(closed, findsNothing);
    });

    testWidgets('does not close under a second finger', (tester) async {
      await album(tester);
      await open(tester);
      final before = rect(tester);
      final one = await pull(tester, middle, const Offset(0, 140), lift: false);
      final two = await tester.startGesture(middle - const Offset(80, 60), pointer: 21);
      await settle(tester, 500);
      await one.up();
      await two.up();
      await settle(tester, 900);
      expect(find.text('1 of 3'), findsOneWidget);
      expect(rect(tester), before);
    });

    testWidgets('only fades with reduced motion', (tester) async {
      await album(tester, still: true);
      await tester.tap(find.byType(StoredPhoto).first);
      await tester.pump();
      await develop(tester);
      expect(inPlace(tester), 1);
      expect(rect(tester), const Rect.fromLTWH(0, 162, 390, 520));
      await settle(tester, 600);
      await tester.tapAt(middle);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(middle);
      await tester.pump();
      expect(rect(tester).width, closeTo(390 * 2.5, 0.5));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(closed);
      await settle(tester, 600);
      expect(closed, findsNothing);
    });

    testWidgets('explains a photo that is not there, and tries again', (tester) async {
      await album(tester);
      await open(tester, 2);
      expect(find.text('Try again'), findsOneWidget);
      backend.photos['pic_c'] = backend.photos['pic_a']!;
      await tester.tap(find.text('Try again'));
      await develop(tester);
      await settle(tester);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('3 of 3'), findsOneWidget);
    });

    testWidgets('leaves no hole behind, however it goes', (tester) async {
      await album(tester);
      await open(tester);
      // The back button.
      await tester.binding.handlePopRoute();
      await settle(tester, 600);
      expect(closed, findsNothing);
      expect(inPlace(tester), 1);
      // The app moves on by itself, for example when the session ends.
      await open(tester);
      expect(inPlace(tester), 0);
      final route = ModalRoute.of(tester.element(closed))!;
      route.navigator!.removeRoute(route);
      await settle(tester, 100);
      expect(closed, findsNothing);
      expect(inPlace(tester), 1);
    });

    testWidgets('reads out which photo it is, and how to leave', (tester) async {
      final handle = tester.ensureSemantics();
      await album(tester);
      await open(tester);
      expect(find.bySemanticsLabel('Photo 1 of 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('opens nothing for an empty list', (tester) async {
      final context = await screen(tester);
      await PhotoViewer.open(context, const []);
      await tester.pump();
      expect(closed, findsNothing);
    });
  });

  group('sharing', () {
    late List<ShareParams> sent;
    late ShareResultStatus status;
    Exception? trouble;
    setUp(() {
      sent = [];
      status = ShareResultStatus.success;
      trouble = null;
      final real = Share.sender;
      Share.sender = (params) async {
        sent.add(params);
        if (trouble case final error?) throw error;
        return ShareResult('', status);
      };
      addTearDown(() => Share.sender = real);
    });

    test('words an invitation around the reward', () {
      expect(
        inviteText(code: 'ASHA42', shop: sampleShop),
        'I get my medicines delivered by Copperpod Pharmacy with the $appName app. '
        'Sign up with my code ASHA42 and we both get ₹50 after your first delivery.',
      );
      expect(
        inviteText(
          code: 'ASHA42',
          shop: sampleShop.copyWith(referralReward: Money.zero),
        ),
        endsWith('Sign up with my code ASHA42.'),
      );
    });

    group('tells whoever takes a bag in', () {
      final order = sampleOrder(paid: PayStatus.due, status: OrderStatus.packed).copyWith(
        eta: () => DateTime(2026, 12, 23, 19, 26),
        deliveryCode: () => '2382',
        rider: () => const Contact(id: 'usr_2', name: 'Kiran Gowda', phone: '9000000015'),
      );

      test('who comes, the code and what to pay', () {
        expect(
          doorText(order, sampleShop),
          'Kiran from Copperpod Pharmacy brings a bag for Asha at about 7:26 pm. '
          'The code for the rider is 2382. ₹321 is still to pay, cash or UPI. '
          'Kiran is on 90000 00015.',
        );
      });

      test('that the rider has change for a note', () {
        final cash = order.copyWith(payMethod: PayMethod.cash, payWith: () => Money.of(500));
        expect(
          doorText(cash, sampleShop),
          contains('₹321 is still to pay, cash or UPI. Kiran has change for ₹500.'),
        );
      });

      test('and nothing about what is in it', () {
        for (final line in order.lines) {
          expect(doorText(order, sampleShop), isNot(contains(line.name)));
        }
      });

      test('when it is paid, and before there is a rider', () {
        final paid = order.copyWith(payStatus: PayStatus.paid, rider: () => null, eta: () => null);
        expect(
          doorText(paid, sampleShop),
          'A rider from Copperpod Pharmacy brings a bag for Asha soon. '
          'The code for the rider is 2382. Nothing to pay.',
        );
      });

      test('on the day it was planned for', () {
        final from = DateTime(2026, 12, 25, 9);
        final planned = order.copyWith(
          slot: () => DeliverySlot(
            kind: SlotKind.scheduled,
            start: from,
            end: from.add(const Duration(hours: 2)),
          ),
        );
        expect(
          doorText(planned, sampleShop),
          startsWith(
            'Kiran from Copperpod Pharmacy brings a bag for Asha on 25 Dec, between 9 am and 11 am.',
          ),
        );
      });
    });

    testWidgets('knows a share from a closed menu', (tester) async {
      final context = await screen(tester);
      expect(await Share.invite(context, code: 'ASHA42', shop: sampleShop), isTrue);
      expect(sent.single.text, contains('ASHA42'));
      expect(sent.single.subject, 'An invitation to Copperpod Pharmacy');
      expect(sent.single.sharePositionOrigin, isNotNull, reason: 'an iPad needs it');
      status = ShareResultStatus.dismissed;
      if (!context.mounted) return;
      expect(await Share.door(context, sampleOrder(), sampleShop), isFalse);
      await settle(tester);
      expect(find.textContaining('copied'), findsNothing);
    });

    testWidgets('copies the words when the menu does not open', (tester) async {
      hush();
      final copied = clipboard(tester);
      final context = await screen(tester);
      trouble = PlatformException(code: 'no');
      expect(await Share.text(context, 'Hello'), isFalse);
      await settle(tester);
      expect(copied, ['Hello']);
      expect(find.textContaining('the text is copied'), findsOneWidget);
      await settle(tester, 6000);
    });

    test('writes tables that spreadsheets read, and that run nothing', () {
      expect(
        csvText([
          ['Product', 'Sold', 'Amount', 'On'],
          ['Metformin 500, 20 tablets', 3, Money.of(1249.5), DateTime(2026, 12, 24, 18, 40)],
          ['5" bandage', null, Money.of(-40), 0.5],
          ['=HYPERLINK("http://example.com")', '+91 98765 43210', '-', 'two\nlines'],
        ]),
        'Product,Sold,Amount,On\r\n'
        '"Metformin 500, 20 tablets",3,1249.50,2026-12-24 18:40\r\n'
        '"5"" bandage",,-40.00,0.5\r\n'
        '"\'=HYPERLINK(""http://example.com"")",\'+91 98765 43210,\'-,"two\nlines"\r\n',
      );
    });

    testWidgets('sends a table as a named file', (tester) async {
      final context = await screen(tester);
      await Share.csv(
        context,
        name: 'Sales 1/12 to 24/12',
        rows: [
          ['Total'],
          [Money.of(5)],
        ],
      );
      expect(sent.single.fileNameOverrides, ['Sales 1-12 to 24-12.csv']);
      final bytes = (await tester.runAsync(() => sent.single.files!.single.readAsBytes()))!;
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes), 'Total\r\n5.00\r\n');

      hush();
      trouble = PlatformException(code: 'no');
      if (!context.mounted) return;
      expect(await Share.csv(context, name: 'Sales', rows: const []), isFalse);
      await settle(tester);
      expect(find.text('The file could not be shared. Please try again.'), findsOneWidget);
      await settle(tester, 6000);
    });
  });

  group('invoice', () {
    test('reads amounts out in lakh and crore', () {
      String words(num rupees) => amountInWords(Money.of(rupees));
      expect(words(0), 'Zero rupees only');
      expect(words(1), 'One rupee only');
      expect(words(45.5), 'Forty-five rupees and fifty paise only');
      expect(words(100), 'One hundred rupees only');
      expect(words(1250), 'One thousand two hundred and fifty rupees only');
      expect(
        words(120506.05),
        'One lakh twenty thousand five hundred and six rupees and five paise only',
      );
      expect(words(20000019), 'Two crore and nineteen rupees only');
      expect(
        words(12345678900),
        'One thousand two hundred and thirty-four crore '
        'fifty-six lakh seventy-eight thousand nine hundred rupees only',
      );
      expect(words(-12), 'Minus twelve rupees only');
    });

    test('names the file after the shop and the order', () {
      expect(invoiceFileName(sampleOrder(), sampleShop), 'Copperpod-Pharmacy-P-1042.pdf');
      final other = sampleShop.copyWith(name: 'Sri Ram / Medicals: 24×7');
      expect(invoiceFileName(sampleOrder(), other), 'Sri-Ram-Medicals-24-7-P-1042.pdf');
    });

    test('says everything a tax invoice must', () async {
      final order = sampleOrder(
        coupon: 'WELCOME20',
        couponOff: 100,
        points: 40,
        delivery: 0,
        express: 15,
        tip: 20,
        wallet: 50,
      );
      final [page] = pdfPages(await invoiceBytes(order, sampleShop));
      for (final words in [
        'Copperpod Pharmacy', 'Tax invoice', 'P-1042', '214, 100 Feet Road, Indiranagar', //
        'KA-DEMO-20B-0001', 'DEMO-29-GSTIN-0001', '90000 00000', 'hello@example.com',
        'Asha Rao', '98765 43210', '23 Dec 2026, 6:40 pm',
        'Metformin 500', 'Strip of 20 tablets', 'Sold on prescription', 'CP2417, Mar 2028',
        '₹45.00', '₹38.00', '₹114.00', '5%', 'CGST', 'SGST',
        'Coupon WELCOME20', '-₹100.00', '40 points', 'Delivery Free', 'Tip for the rider ₹20.00',
        order.bill.total.format(decimals: true),
        'Paid from wallet ₹50.00',
        'Paid by UPI ${order.bill.payable.format(decimals: true)}',
        'rupees only', 'Thank you for choosing Copperpod Pharmacy', 'Page 1 of 1',
      ]) {
        expect(page, contains(words));
      }
      expect(page, contains(amountInWords(order.bill.total)));
      expect(page, isNot(contains('Scan to pay')));
    });

    test('writes times the way this phone does', () async {
      addTearDown(() => use24HourClock = false);
      final order = sampleOrder();
      expect(pdfPages(await invoiceBytes(order, sampleShop)).single, contains('6:40 pm'));
      use24HourClock = true;
      final page = pdfPages(await invoiceBytes(order, sampleShop)).single;
      expect(page, contains('23 Dec 2026, 18:40'));
      expect(page, isNot(contains(' pm')));
    });

    test('grows to more pages, each with its own heading', () async {
      final order = sampleOrder(
        lines: [for (var i = 1; i <= 46; i++) sampleLine('Medicine number $i')],
      );
      final pages = pdfPages(await invoiceBytes(order, sampleShop));
      expect(pages, hasLength(3));
      for (final (i, page) in pages.indexed) {
        expect(page, contains('Page ${i + 1} of 3'));
        expect(page, contains('Tax invoice P-1042'));
        expect(page, contains('Batch and expiry'));
      }
      expect(pages.join(' '), stringContainsInOrder([for (var i = 1; i <= 46; i++) 'number $i']));
      expect(pages.last, contains('Total ${order.bill.total.format(decimals: true)}'));
    });

    test('asks for money only when it is owed', () async {
      Future<String> read(Order order, [ShopSettings? shop]) async =>
          pdfPages(await invoiceBytes(order, shop ?? sampleShop)).join();
      final due = await read(sampleOrder(paid: PayStatus.due, status: OrderStatus.packed));
      expect(due, contains('Scan to pay ₹321.00'));
      expect(due, contains('To pay by UPI ₹321.00'));
      final cash = await read(sampleOrder(paid: PayStatus.due, method: PayMethod.cash));
      expect(cash, isNot(contains('Scan to pay')));
      final off = await read(
        sampleOrder(
          status: OrderStatus.cancelled,
          paid: PayStatus.refunded,
          refunded: Money.of(321),
        ),
        sampleShop.copyWith(gstin: ''),
      );
      expect(off, allOf(contains('Cancelled'), contains('To pay ₹0.00'), contains('Refunded')));
      expect(off, isNot(contains('Tax invoice')));
      expect(off, isNot(contains('Thank you')));
      expect(off, isNot(contains('GSTIN')));
      final counter = await read(sampleOrder(channel: OrderChannel.counter));
      expect(counter, contains('Our counter'));
    });

    test('shows no GST for a shop that has no GST number', () async {
      final page = pdfPages(await invoiceBytes(sampleOrder(), sampleShop.copyWith(gstin: '')))
          .single;
      expect(page, contains('Invoice'));
      expect(page, isNot(contains('GST')));
      expect(page, contains('Total ${sampleOrder().bill.total.format(decimals: true)}'));
    });

    test('says where the money went when it was given back', () async {
      Future<String> read(Order order) async =>
          pdfPages(await invoiceBytes(order, sampleShop)).single;
      final app = sampleOrder(
        status: OrderStatus.cancelled,
        paid: PayStatus.refunded,
        refunded: Money.of(321),
      );
      expect(await read(app), contains('Refunded to the wallet ₹321.00'));

      // The way the engine writes down a sale at the counter that was undone.
      final undone =
          sampleOrder(
            channel: OrderChannel.counter,
            method: PayMethod.cash,
            status: OrderStatus.cancelled,
            paid: PayStatus.refunded,
            refunded: Money.of(291),
          ).copyWith(
            customer: const Contact(id: '', name: 'Walk-in customer', phone: ''),
          );
      final paper = await read(undone);
      expect(paper, allOf(contains('Sale undone'), contains('Refunded in cash ₹291.00')));
      expect(paper, isNot(contains('wallet')));

      // Somebody with an account can have it in cash too.
      final kept = sampleOrder(refunded: Money.of(40));
      final cash = Refund(at: kept.createdAt, amount: Money.of(40), how: RefundWay.cash);
      expect(await read(kept.copyWith(refunds: [cash])), contains('Refunded in cash ₹40.00'));
    });

    test('names the doctor under what needed a prescription, and nowhere else', () async {
      final order = sampleOrder().copyWith(doctorName: 'Dr. S. Hegde');
      final [page] = pdfPages(await invoiceBytes(order, sampleShop));
      expect(page, contains('Metformin 500 Strip of 20 tablets Prescribed by Dr. S. Hegde'));
      expect('Hegde'.allMatches(page), hasLength(1));
    });

    test('says who a prescription is for, who made the medicine and who signs', () async {
      Future<String> read(Order order) async =>
          pdfPages(await invoiceBytes(order, sampleShop)).single;
      final usual = sampleOrder();
      final order = usual.copyWith(
        patientName: 'Lakshmi Rao',
        checkedBy: 'Ravi Shenoy',
        lines: [for (final l in usual.lines) l.copyWith(maker: 'Kolvanta Pharma')],
      );
      final paper = await read(order);
      expect(paper, contains('Patient Lakshmi Rao'));
      expect(paper, contains('Strip of 20 tablets, Kolvanta Pharma'));
      expect(paper, contains('Ravi Shenoy, pharmacist'));
      expect(paper, isNot(contains('without a signature')));
      // Nobody has to sign for what anyone can buy, and the customer is named already.
      final own = await read(
        order.copyWith(patientName: 'Asha Rao', lines: [sampleLine('Paracetamol 650')]),
      );
      expect(own, isNot(anyOf(contains('Patient'), contains('pharmacist'))));
      expect(own, contains('valid without a signature'));
    });

    test('says what was rounded, or the sum would not add up', () async {
      final usual = sampleOrder();
      Future<String> read(int paise) async {
        final bill = usual.bill.copyWith(
          roundOff: Money(paise),
          total: usual.bill.total + Money(paise),
        );
        return pdfPages(await invoiceBytes(usual.copyWith(bill: bill), sampleShop)).single;
      }

      expect(await read(40), contains('Round off +₹0.40'));
      expect(await read(-30), contains('Round off -₹0.30'));
      expect(await read(0), isNot(contains('Round off')));
    });

    test('survives odd characters in names', () async {
      final order = sampleOrder(lines: [sampleLine('Vitamin D₃ 60K µg → मेटफ़ॉर्मिन 🙂')]);
      expect(pdfPages(await invoiceBytes(order, sampleShop)).single, contains('Vitamin D'));
    });

    group('on its way out', () {
      const channel = MethodChannel('net.nfet.printing');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final context = _NoContext();
      Map<Object?, Object?> told(MethodCall call) => call.arguments as Map<Object?, Object?>;
      void phone(Future<Object?> Function(MethodCall call) answer) {
        messenger.setMockMethodCallHandler(channel, answer);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }

      test('has its own name in the share menu', () async {
        final calls = <MethodCall>[];
        phone((call) async {
          calls.add(call);
          return 1;
        });
        await InvoiceActions.share(context, sampleOrder(), sampleShop);
        expect(calls.single.method, 'sharePdf');
        final sent = told(calls.single);
        expect(sent['name'], 'Copperpod-Pharmacy-P-1042.pdf');
        expect(sent['subject'], 'Copperpod Pharmacy, order P-1042');
        expect(pdfPages(sent['doc']! as Uint8List).single, contains('P-1042'));
      });

      test('goes to the printer as it is, and may be called off there', () async {
        Uint8List? printed;
        // The phone asks for the pages, and then says that its print screen was closed.
        Future<Object?> back(String method, Map<String, Object?> args) async {
          final reply = Completer<ByteData?>();
          await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, args)),
            reply.complete,
          );
          final envelope = await reply.future;
          return envelope == null ? null : channel.codec.decodeEnvelope(envelope);
        }

        phone((call) async {
          final {'job': job, 'width': width, 'height': height, 'dynamic': dynamic} = told(call);
          expect(dynamic, isFalse);
          final paper = {
            for (final side in ['Left', 'Top', 'Right', 'Bottom']) 'margin$side': 0.0,
          };
          printed = await back('onLayout', {
            'job': job,
            'width': width,
            'height': height,
            ...paper,
          }) as Uint8List?;
          await back('onCompleted', {'job': job, 'completed': false, 'error': null});
          return 1;
        });
        await InvoiceActions.print(context, sampleOrder(), sampleShop);
        expect(pdfPages(printed!).single, contains('Tax invoice'));
      });

      test('explains itself when the phone cannot do it', () async {
        hush();
        phone((_) async => throw PlatformException(code: 'no'));
        Matcher says(String words) =>
            throwsA(isA<AppFault>().having((f) => f.message, 'message', contains(words)));
        await expectLater(
          InvoiceActions.share(context, sampleOrder(), sampleShop),
          says('Could not share the invoice'),
        );
        await expectLater(
          InvoiceActions.print(context, sampleOrder(), sampleShop),
          says('Could not open the print screen'),
        );
      });
    });
  });

  group('UPI', () {
    test('writes the link the way the apps expect it', () {
      final uri = upiUri(
        upiId: ' copperpod@example ',
        name: 'Copperpod Pharmacy',
        amount: Money.of(1249.5),
        note: 'Order P-1042: 3 × tablets & syrup',
      );
      expect(
        '$uri',
        'upi://pay?pa=copperpod@example&pn=Copperpod%20Pharmacy&am=1249.50&cu=INR'
            '&tn=Order%20P-1042%203%20tablets%20syrup',
      );
      expect(uri.queryParameters['pa'], 'copperpod@example');
      expect('$uri', isNot(contains('+')));
    });

    test('leaves the amount to the payer when it is zero, and keeps the note short', () {
      final uri = upiUri(upiId: 'a@b', name: 'A', amount: Money.zero, note: 'word ' * 30);
      expect(uri.queryParameters.containsKey('am'), isFalse);
      expect(uri.queryParameters['tn']!.length, lessThanOrEqualTo(50));
      expect(uri.queryParameters['tn'], endsWith('word'));
      expect(
        '${upiUri(upiId: 'a@b', name: 'A', amount: Money.of(5), note: '₹')}',
        endsWith('cu=INR'),
      );
    });

    test('knows a UPI address when it sees one', () {
      for (final good in ['copperpod@example', '98765-43210@ok.bank', ' a.b_c@upi ']) {
        expect(isUpiId(good), isTrue, reason: good);
      }
      for (final bad in ['', 'copperpod', '@bank', 'a b@bank', 'shop@', 'x@y@z', 'shop@1']) {
        expect(isUpiId(bad), isFalse, reason: bad);
      }
    });

    testWidgets('shows a code that says who is paid, and follows the amount', (tester) async {
      final handle = tester.ensureSemantics();
      Uri pay(double amount) =>
          upiUri(upiId: 'a@b', name: 'Copperpod', amount: Money.of(amount), note: 'P-1042');
      await tester.pumpWidget(app(Center(child: UpiQr(pay(321))), backend: FakeBackend()));
      expect(tester.getSize(find.byType(UpiQr)), const Size.square(240));
      expect(
        find.bySemanticsLabel('QR code to pay ₹321.00 to Copperpod with any UPI app'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(Center(child: UpiQr(pay(0))), backend: FakeBackend()));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('QR code to pay to Copperpod with any UPI app'), findsOneWidget);
      handle.dispose();
    });

    test('draws a code that scanners read, mark and all', () {
      for (var extra = 0; extra <= 130; extra += 13) {
        final link =
            '${upiUri(upiId: 'shop${'x' * extra}@bank', name: 'Sri Lakshmi Medical and General Stores', amount: Money.of(20119.95), note: 'Order P-1042')}';
        final (:text, :blocks) = scan(QrModules.encode(link));
        expect(text, link);
        for (final (:lost, :spare) in blocks) {
          // At least a third of what can be repaired is left for glare and dirt.
          expect(lost, lessThanOrEqualTo(spare * 2 / 3), reason: '${link.length} letters');
        }
      }
    });
  });
}

class _NoContext extends Fake implements BuildContext {
  @override
  RenderObject? findRenderObject() => null;
}
