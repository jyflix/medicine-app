import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' show Barcode, BarcodeBar, BarcodeQRCorrectionLevel;
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../theme/app_theme.dart';
import '../widgets/capsule.dart';

/// Whether [text] looks like a UPI address, such as `shop@bank`. Check this before
/// offering to pay by UPI.
bool isUpiId(String text) =>
    RegExp(r'^[a-zA-Z0-9._-]{2,256}@[a-zA-Z][a-zA-Z0-9.-]{1,63}$').hasMatch(text.trim());

/// The link every UPI app understands, in the NPCI format. Show it with [UpiQr], or open
/// it with `Launch.upi` when the customer pays on this phone.
///
/// An [amount] of zero lets the payer type it.
Uri upiUri({
  required String upiId,
  required String name,
  required Money amount,
  required String note,
}) {
  // Some banks refuse a payment when its note holds anything but plain characters.
  final plain = note
      .replaceAll(RegExp('[^a-zA-Z0-9 .-]+'), ' ')
      .trim()
      .split(RegExp(' +'))
      .join(' ');
  final fields = {
    'pa': upiId.trim(),
    'pn': name.trim(),
    if (amount.isPositive)
      'am': '${amount.minor ~/ 100}.${'${amount.minor % 100}'.padLeft(2, '0')}',
    'cu': 'INR',
    if (plain.isNotEmpty) 'tn': plain.length > 50 ? plain.substring(0, 50).trim() : plain,
  };
  // Not Uri(queryParameters:), which writes spaces as "+". UPI apps show that plus sign.
  final query = [
    for (final MapEntry(:key, :value) in fields.entries)
      '$key=${Uri.encodeComponent(value).replaceAll('%40', '@')}',
  ].join('&');
  return Uri.parse('upi://pay?$query');
}

/// A UPI payment code to hold up to a customer's phone, with the capsule in the middle.
///
/// Always dark on white, in dark mode too, because many scanners cannot read it the
/// other way round.
///
/// ```dart
/// UpiQr(upiUri(upiId: shop.upiId, name: shop.name, amount: bill.payable, note: order.number))
/// ```
class UpiQr extends StatefulWidget {
  const UpiQr(this.uri, {super.key, this.size = 240, this.label});

  final Uri uri;

  /// Side of the white plate, including the quiet zone. Do not go below 200.
  final double size;

  /// Read aloud. Leave out to say who is paid and how much.
  final String? label;

  @override
  State<UpiQr> createState() => _UpiQrState();
}

class _UpiQrState extends State<UpiQr> with SingleTickerProviderStateMixin {
  late final _bloom = AnimationController(vsync: this, duration: Motion.slow);
  late QrModules _code = QrModules.encode('${widget.uri}');
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Motion.reduced(context) ? _bloom.value = 1 : _bloom.forward();
  }

  @override
  void didUpdateWidget(UpiQr old) {
    super.didUpdateWidget(old);
    if (old.uri == widget.uri) return;
    _code = QrModules.encode('${widget.uri}');
    if (!Motion.reduced(context)) _bloom.forward(from: 0);
  }

  @override
  void dispose() {
    _bloom.dispose();
    super.dispose();
  }

  String get _spoken {
    final to = widget.uri.queryParameters['pn'], amount = widget.uri.queryParameters['am'];
    return [
      'QR code to pay',
      if (amount != null) '₹$amount',
      if (to != null && to.isNotEmpty) 'to $to',
      'with any UPI app',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.label ?? _spoken,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _QrPainter(
          code: _code,
          bloom: _bloom,
          a: context.pal.primary,
          b: context.pal.accent,
          pixel: 1 / MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    ),
  );
}

/// The squares of a QR code. [UpiQr] draws them; tests read them back.
@visibleForTesting
final class QrModules {
  QrModules._(this.count, this._dark);

  /// Medium correction, because larger squares help a camera more than spare ones: codes
  /// with the mark in place read better from afar and out of focus than with high.
  factory QrModules.encode(String text) {
    final bars = Barcode.qrCode(errorCorrectLevel: BarcodeQRCorrectionLevel.medium)
        .make(text, width: 1, height: 1)
        .whereType<BarcodeBar>()
        .toList();
    final count = (1 / bars.first.height).round();
    final dark = List.filled(count * count, false);
    for (final bar in bars.where((b) => b.black)) {
      final row = (bar.top * count).round(), from = (bar.left * count).round();
      dark.fillRange(row * count + from, row * count + from + (bar.width * count).round(), true);
    }
    return QrModules._(count, dark);
  }

  /// Squares along one side, without the quiet zone.
  final int count;
  final List<bool> _dark;

  bool isDark(int x, int y) => x >= 0 && y >= 0 && x < count && y < count && _dark[y * count + x];

  /// Whether a square is left out to make room for the capsule, which lies on the
  /// rising diagonal like the app's icon.
  bool underMark(int x, int y) {
    final dx = x + 0.5 - count / 2, dy = y + 0.5 - count / 2;
    final along = (dx - dy) * math.sqrt1_2, across = (dx + dy) * math.sqrt1_2;
    final past = math.max(0, along.abs() - (markLength - markWidth) / 2);
    return math.sqrt(past * past + across * across) < markWidth / 2 + 1;
  }

  /// How long the capsule is, in squares. With the light edge around it the mark hides about 4% of
  /// the code.
  double get markLength => count * 0.24;

  /// How thick the capsule is, in squares.
  double get markWidth => markLength / 2.3;

  /// Side of the smallest square that the tilted mark fits in.
  double get markBox => markWidth + (markLength - markWidth) * math.sqrt1_2;

  /// The three big corner squares, drawn separately.
  bool inEye(int x, int y) =>
      (x < 7 && y < 7) || (x >= count - 7 && y < 7) || (x < 7 && y >= count - 7);

  static const _rings = 12;

  /// The squares in rings from the middle outwards, in units of one square, for the code to
  /// open ring by ring. The last entry holds everything, as one shape without seams.
  late final List<Path> _bands = () {
    // Even-odd leaves the light rings of the eyes open.
    final bands = List.generate(_rings + 1, (_) => Path()..fillType = PathFillType.evenOdd);
    bool dark(int x, int y) => isDark(x, y) && !underMark(x, y) && !inEye(x, y);
    // Rounder than this and some scanners no longer find the corners.
    const round = Radius.circular(0.3);
    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (!dark(x, y)) continue;
        final up = dark(x, y - 1), down = dark(x, y + 1);
        final left = dark(x - 1, y), right = dark(x + 1, y);
        // Only free corners are soft, so neighbours run into one another.
        final box = RRect.fromLTRBAndCorners(
          x.toDouble(),
          y.toDouble(),
          x + 1.0,
          y + 1.0,
          topLeft: up || left ? Radius.zero : round,
          topRight: up || right ? Radius.zero : round,
          bottomLeft: down || left ? Radius.zero : round,
          bottomRight: down || right ? Radius.zero : round,
        );
        final away = math.max((x + 0.5 - count / 2).abs(), (y + 0.5 - count / 2).abs());
        bands[(away / (count / 2) * _rings).floor().clamp(0, _rings - 1)].addRRect(box);
        bands.last.addRRect(box);
      }
    }
    for (final (x, y) in [(0.0, 0.0), (count - 7.0, 0.0), (0.0, count - 7.0)]) {
      for (final band in [bands[_rings - 1], bands.last]) {
        band
          ..addRRect(RRect.fromLTRBR(x, y, x + 7, y + 7, const Radius.circular(0.4)))
          ..addRRect(RRect.fromLTRBR(x + 1, y + 1, x + 6, y + 6, const Radius.circular(0.2)))
          ..addRRect(RRect.fromLTRBR(x + 2, y + 2, x + 5, y + 5, round));
      }
    }
    return bands;
  }();
}

class _QrPainter extends CustomPainter {
  _QrPainter({
    required this.code,
    required this.bloom,
    required this.a,
    required this.b,
    required this.pixel,
  }) : super(repaint: bloom);

  final QrModules code;
  final Animation<double> bloom;
  final Color a, b;

  /// One physical pixel, in logical ones.
  final double pixel;

  static const _ink = Color(0xFF0E1F19);
  static const _quiet = 4;

  /// Whole pixels per square keep every edge sharp.
  double _side(Size size) =>
      math.max(1, size.shortestSide / (code.count + _quiet * 2) / pixel).floor() * pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final t = bloom.value;
    final side = _side(size), whole = side * code.count;
    final start = ((size.shortestSide - whole) / 2 / pixel).round() * pixel;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(side * 5)),
      Paint()..color = Colors.white,
    );
    if (t == 1) {
      canvas
        ..save()
        ..translate(start, start)
        ..scale(side)
        ..drawPath(code._bands.last, Paint()..color = _ink)
        ..restore();
    } else {
      // The code opens outwards from the capsule, ring after ring.
      for (var i = 0; i < QrModules._rings; i++) {
        final p = Motion.out.transform((t * 1.7 - i / QrModules._rings * 0.7).clamp(0, 1));
        if (p == 0) continue;
        final scale = side * lerpDouble(0.86, 1, p)!;
        canvas
          ..save()
          ..translate(start + whole / 2, start + whole / 2)
          ..scale(scale)
          ..translate(-code.count / 2, -code.count / 2)
          ..drawPath(code._bands[i], Paint()..color = _ink.withValues(alpha: p))
          ..restore();
      }
    }
    // The halves start apart and click shut as the code appears around them.
    final box = code.markBox * side;
    canvas
      ..save()
      ..translate(start + (whole - box) / 2, start + (whole - box) / 2);
    CapsulePainter(
      a: a,
      b: b,
      split: 0.5 * (1 - Motion.pop.transform((t * 1.5).clamp(0, 1))).clamp(0.0, 1.0),
      angle: -math.pi / 4,
    ).paint(canvas, Size.square(box));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_QrPainter old) =>
      code != old.code || a != old.a || b != old.b || pixel != old.pixel;
}
