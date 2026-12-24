import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pillion_core/pillion_core.dart';
import 'package:printing/printing.dart';

import '../format.dart';
import '../theme/palette.dart';
import 'upi_qr.dart';

/// Shares or prints the invoice of an order.
///
/// Both throw an [AppFault] in plain words when the phone cannot do it, so hand them to a
/// CapsuleButton, or to `attempt`:
///
/// ```dart
/// CapsuleButton(
///   label: 'Share invoice',
///   celebrate: false,
///   onPressed: () => InvoiceActions.share(context, order, shop),
/// )
/// ```
///
/// The doctor is named under the medicines that need a prescription. An order from the app
/// has that name on its prescription, so fill it in first:
/// `order.copyWith(doctorName: rx.doctorName)`.
abstract final class InvoiceActions {
  /// Opens the phone's share menu with the PDF, to save it or send it on.
  static Future<void> share(BuildContext context, Order order, ShopSettings shop) async {
    // Where the menu points on an iPad. Read before the wait, while the button is there.
    final box = context.findRenderObject();
    final from = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    await _try(
      () async => Printing.sharePdf(
        bytes: await invoiceBytes(order, shop),
        filename: invoiceFileName(order, shop),
        subject: '${shop.name}, order ${order.number}',
        bounds: from,
      ),
      sorry: 'The invoice could not be shared. Please try again.',
    );
  }

  /// Opens the phone's print screen, which can also save the PDF.
  static Future<void> print(BuildContext context, Order order, ShopSettings shop) => _try(() async {
    final bytes = await invoiceBytes(order, shop);
    return Printing.layoutPdf(
      onLayout: (_) => bytes,
      name: invoiceFileName(order, shop),
      // The page is drawn for A4 and must not be laid out again for other paper.
      dynamicLayout: false,
    );
  }, sorry: 'The print screen did not open. Please try again.');

  static Future<void> _try(Future<bool> Function() work, {required String sorry}) async {
    try {
      await work();
    } on Object catch (e) {
      debugPrint('Invoice: $e');
      throw AppFault('invoice', sorry);
    }
  }
}

/// `Copperpod-Pharmacy-P-1042.pdf`
String invoiceFileName(Order order, ShopSettings shop) =>
    '${'${shop.name} ${order.number}'.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-')}.pdf';

/// Draws the invoice for [order] as an A4 PDF: one page for most orders, more for a long one.
///
/// The work happens away from the UI thread, so a button can keep moving meanwhile.
Future<Uint8List> invoiceBytes(Order order, ShopSettings shop) async {
  final fonts = [
    // Body, bold body, labels, titles.
    for (final file in const [
      'AtkinsonHyperlegibleNext-400',
      'AtkinsonHyperlegibleNext-700',
      'Lexend-600',
      'Lexend-700',
    ])
      await rootBundle.load('assets/fonts/$file.ttf'),
  ];
  return compute(_draw, (order: order, shop: shop, fonts: fonts), debugLabel: 'invoice');
}

typedef _Job = ({Order order, ShopSettings shop, List<ByteData> fonts});

Future<Uint8List> _draw(_Job job) {
  // An isolate starts with the default currency.
  Money.symbol = job.shop.currency;
  return _Invoice(job).build().save();
}

/// Reads [amount] out the Indian way, in lakh and crore: "One lakh twenty thousand five
/// hundred and six rupees and fifty paise only".
String amountInWords(Money amount) {
  final rupees = amount.minor.abs() ~/ 100, paise = amount.minor.abs() % 100;
  final words = [
    if (amount.isNegative) 'minus',
    '${numberInWords(rupees)} ${rupees == 1 ? 'rupee' : 'rupees'}',
    if (paise > 0) 'and ${numberInWords(paise)} paise',
    'only',
  ].join(' ');
  return words[0].toUpperCase() + words.substring(1);
}

/// "twelve lakh thirty-four thousand and five", for whole numbers from zero.
String numberInWords(int n) {
  if (n < 20) return _small[n];
  if (n < 100) return '${_tens[n ~/ 10]}${n % 10 == 0 ? '' : '-${_small[n % 10]}'}';
  for (final (size, name) in const [
    (10000000, 'crore'),
    (100000, 'lakh'),
    (1000, 'thousand'),
    (100, 'hundred'),
  ]) {
    if (n < size) continue;
    final rest = n % size;
    return [
      numberInWords(n ~/ size),
      name,
      if (rest > 0 && rest < 100) 'and',
      if (rest > 0) numberInWords(rest),
    ].join(' ');
  }
  throw RangeError.value(n);
}

const _small = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', //
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen',
  'eighteen', 'nineteen',
];
const _tens = [
  '', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety', //
];

/// One line of the GST table. Central and state GST are half of the tax each.
typedef GstRow = ({int percent, Money taxable, Money cgst, Money sgst});

/// The GST that is already inside an order's prices, rate by rate, after its discounts.
///
/// The rows add up exactly: tax to `bill.gstIncluded`, tax and value together to what was
/// paid for the goods.
List<GstRow> gstByRate(Order order) {
  final gross = <int, int>{};
  for (final line in order.lines) {
    gross.update(line.gstPercent, (t) => t + line.total.minor, ifAbsent: () => line.total.minor);
  }
  final all = gross.values.fold(0, (t, v) => t + v);
  if (all <= 0) return const [];
  final rates = gross.keys.toList()..sort();
  final goods = (all - (order.bill.couponOff + order.bill.pointsOff).minor).clamp(0, all);
  final paid = [for (final r in rates) gross[r]! * goods / all];
  final values = _settle(paid, goods);
  final taxes = _settle([
    for (final (i, r) in rates.indexed) paid[i] * r / (100 + r),
  ], order.bill.gstIncluded.minor);
  var before = 0;
  return [
    for (final (i, r) in rates.indexed)
      () {
        // Halves of the running total, so an odd paisa goes to each side in turn.
        final central = (before + taxes[i]) ~/ 2 - before ~/ 2;
        before += taxes[i];
        return (
          percent: r,
          taxable: Money(values[i] - taxes[i]),
          cgst: Money(central),
          sgst: Money(taxes[i] - central),
        );
      }(),
  ];
}

/// Rounds [parts] to whole paise that add up to [sum], giving the odd ones to the parts
/// that lost most by rounding down.
List<int> _settle(List<double> parts, int sum) {
  final whole = [for (final p in parts) p.floor()];
  final byLoss = List.generate(parts.length, (i) => i)
    ..sort((a, b) => (parts[b] - whole[b]).compareTo(parts[a] - whole[a]));
  final left = sum - whole.fold(0, (t, v) => t + v);
  for (var i = 0; i < left; i++) {
    whole[byLoss[i % byLoss.length]]++;
  }
  return whole;
}

final class _Invoice {
  _Invoice(_Job job) : order = job.order, shop = job.shop {
    final [body, bold, label, title] = [for (final f in job.fonts) pw.Font.ttf(f)];
    // Each font fills in the few signs the other does not have.
    _body = pw.TextStyle(font: body, fontBold: bold, fontSize: 9, color: _ink, lineSpacing: 1.6);
    _label = pw.TextStyle(font: label, fontSize: 7.6, color: _muted);
    _title = pw.TextStyle(font: title, fontSize: 19, color: _ink, letterSpacing: -0.3);
    _theme = pw.ThemeData.withFont(base: body, bold: bold, fontFallback: [label]);
  }

  final Order order;
  final ShopSettings shop;
  late final pw.TextStyle _body, _label, _title;
  late final pw.ThemeData _theme;

  static final _pal = Pal.of(Role.customer, Brightness.light);
  static PdfColor _pdf(Color c) => PdfColor.fromInt(c.toARGB32());
  static final _ink = _pdf(_pal.ink), _muted = _pdf(_pal.muted), _line = _pdf(_pal.line);

  /// Quiet panels. A little lighter than on screen, to save the customer's printer.
  static final _wash = _pdf(_pal.bg);

  late final _strong = _body.copyWith(fontWeight: pw.FontWeight.bold);
  late final _quiet = _body.copyWith(color: _muted);
  late final _figure = _label.copyWith(fontSize: 9, color: _ink);

  Bill get _bill => order.bill;
  DateTime? get _delivered => order.timeOf(OrderStatus.delivered);
  bool get _failed => order.status.isFailed;
  bool get _hasAccount => !order.isCounter && order.customer.id.isNotEmpty;

  /// Only a registered shop may call it a tax invoice.
  String get _name => shop.gstin.isEmpty ? 'Invoice' : 'Tax invoice';

  static String _money(Money m) => m.format(decimals: true);
  static String _when(DateTime t) => '${fullDateLabel(t)}, ${clockLabel(t)}';

  pw.Document build() {
    final doc = pw.Document(
      theme: _theme,
      title: '$_name ${order.number}',
      author: shop.name,
      creator: 'Pillion',
    );
    return doc..addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(40, 38, 40, 28),
        maxPages: 200,
        header: (page) => page.pageNumber == 1 ? pw.SizedBox() : _runningHead(),
        footer: _foot,
        build: (_) => [
          _letterhead(),
          pw.SizedBox(height: 22),
          _facts(),
          pw.SizedBox(height: 18),
          _items(),
          pw.SizedBox(height: 18),
          pw.Inseparable(child: _sums()),
        ],
      ),
    );
  }

  // ── Top ───────────────────────────────────────────────────────────────────

  /// The same capsule as on screen, tilted like the app's icon.
  static final _mark =
      '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><g transform="rotate(-45 50 50)">
<path d="M50 27H27A23 23 0 0 0 27 73H50Z" fill="${_hex(_pal.primary)}"/>
<path d="M50 27H73A23 23 0 0 1 73 73H50Z" fill="${_hex(_pal.accent)}"/>
<path d="M4.6 56A23 23 0 0 0 27 73H73A23 23 0 0 0 95.4 56C92 62 84 64 73 64H27C16 64 8 62 4.6 56Z"
 fill="#000000" fill-opacity="0.1"/>
<path d="M27 37.6H45M55 37.6H73" stroke="#ffffff" stroke-opacity="0.45" stroke-width="4.6"
 stroke-linecap="round" fill="none"/></g></svg>''';

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  pw.Widget _letterhead() => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SvgImage(svg: _mark, width: 38, height: 38),
      pw.SizedBox(width: 12),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(shop.name, style: _title.copyWith(fontSize: 16)),
            pw.SizedBox(height: 4),
            for (final line in [
              shop.addressLine,
              [phoneLabel(shop.phone), shop.email].where((s) => s.isNotEmpty).join('   '),
              if (shop.licenceNo.isNotEmpty) 'Drug licence ${shop.licenceNo}',
              if (shop.gstin.isNotEmpty) 'GSTIN ${shop.gstin}',
            ])
              if (line.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 1.5),
                  child: pw.Text(line, style: _quiet),
                ),
          ],
        ),
      ),
      pw.SizedBox(width: 20),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text(_name, style: _title),
          pw.SizedBox(height: 3),
          pw.Text(order.number, style: _figure.copyWith(fontSize: 11)),
          if (_failed) ...[
            pw.SizedBox(height: 7),
            _pill(order.status.label, _pal.badSoft, _pal.bad),
          ],
        ],
      ),
    ],
  );

  pw.Widget _pill(String words, Color back, Color ink) => pw.Container(
    height: 17,
    padding: const pw.EdgeInsets.symmetric(horizontal: 9),
    decoration: pw.BoxDecoration(color: _pdf(back), borderRadius: pw.BorderRadius.circular(8.5)),
    child: pw.Center(
      widthFactor: 1,
      child: pw.Text(words, style: _label.copyWith(color: _pdf(ink))),
    ),
  );

  /// On every page after the first, so a loose sheet can still be matched.
  pw.Widget _runningHead() => pw.Container(
    padding: const pw.EdgeInsets.only(bottom: 10),
    margin: const pw.EdgeInsets.only(bottom: 14),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6)),
    ),
    child: pw.Row(
      children: [
        pw.SvgImage(svg: _mark, width: 16, height: 16),
        pw.SizedBox(width: 7),
        pw.Expanded(child: pw.Text(shop.name, style: _figure)),
        pw.Text('$_name ${order.number}', style: _figure),
      ],
    ),
  );

  // ── Who, where and when ───────────────────────────────────────────────────

  pw.Widget _facts() {
    final to = order.address;
    final person = order.customer;
    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(16, 13, 16, 14),
      decoration: pw.BoxDecoration(color: _wash, borderRadius: pw.BorderRadius.circular(14)),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 9,
            child: _fact('Billed to', [
              person.name.trim().isEmpty ? 'Walk-in customer' : person.name,
              if (person.phone.isNotEmpty) phoneLabel(person.phone),
            ]),
          ),
          pw.SizedBox(width: 16),
          pw.Expanded(
            flex: 13,
            child: to == null
                ? _fact('Sold at', ['Our counter'])
                : _fact(_delivered == null ? 'Deliver to' : 'Delivered to', [
                    if (to.recipient.trim() != person.name.trim()) to.recipient,
                    to.line1,
                    to.line2,
                    to.landmark,
                    '${to.city} ${to.pincode}',
                  ]),
          ),
          pw.SizedBox(width: 16),
          pw.Expanded(
            flex: 10,
            child: _fact(
              order.isCounter ? 'Date' : 'Ordered',
              [_when(order.createdAt)],
              then: order.isCounter || _delivered == null
                  ? null
                  : _fact('Delivered', [_when(_delivered!)]),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _fact(String label, List<String> lines, {pw.Widget? then}) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(label, style: _label),
      pw.SizedBox(height: 3),
      for (final line in lines)
        if (line.trim().isNotEmpty) pw.Text(line, style: _body),
      if (then != null) ...[pw.SizedBox(height: 7), then],
    ],
  );

  // ── Items ─────────────────────────────────────────────────────────────────

  pw.Widget _items() {
    pw.Widget head(String words, {bool right = true}) => pw.Padding(
      padding: pw.EdgeInsets.fromLTRB(right ? 6 : 0, 0, 0, 6),
      child: pw.Text(
        words,
        style: _label,
        textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
    pw.Widget cell(pw.Widget child) =>
        pw.Padding(padding: const pw.EdgeInsets.fromLTRB(6, 6.5, 0, 6.5), child: child);
    pw.Widget figure(String words, {pw.TextStyle? style}) =>
        cell(pw.Text(words, style: style ?? _body, textAlign: pw.TextAlign.right));

    return pw.Table(
      columnWidths: const {
        0: pw.FlexColumnWidth(),
        1: pw.FixedColumnWidth(92),
        2: pw.FixedColumnWidth(32),
        3: pw.FixedColumnWidth(56),
        4: pw.FixedColumnWidth(56),
        5: pw.FixedColumnWidth(32),
        6: pw.FixedColumnWidth(66),
      },
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(color: _line, width: 0.6),
        bottom: pw.BorderSide(color: _line, width: 0.6),
      ),
      children: [
        pw.TableRow(
          repeat: true,
          verticalAlignment: pw.TableCellVerticalAlignment.bottom,
          children: [
            head('Item', right: false),
            head('Batch and expiry', right: false),
            head('Qty'),
            head('MRP'),
            head('Price'),
            head('GST'),
            head('Amount'),
          ],
        ),
        for (final line in order.lines)
          pw.TableRow(
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.fromLTRB(0, 6.5, 12, 6.5),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(line.name, style: _strong),
                    for (final words in _about(line))
                      pw.Text(words, style: _quiet.copyWith(fontSize: 8)),
                  ],
                ),
              ),
              pw.Padding(
                // Smaller type, so a little lower to stand on the same line.
                padding: const pw.EdgeInsets.only(top: 7.4, bottom: 6.5),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    for (final b in line.batches)
                      pw.Text(
                        '${line.batches.length > 1 ? '${b.qty} × ' : ''}${b.batchNo}, '
                        '${monthLabel(b.expiry)}',
                        style: _body.copyWith(fontSize: 8),
                      ),
                  ],
                ),
              ),
              figure('${line.qty}'),
              figure(_money(line.mrp), style: _quiet),
              figure(_money(line.price)),
              figure('${line.gstPercent}%', style: _quiet),
              figure(_money(line.total), style: _strong),
            ],
          ),
      ],
    );
  }

  List<String> _about(OrderLine line) {
    final doctor = order.doctorName.trim();
    return switch (line.needsRx) {
      true when doctor.isNotEmpty => [line.pack, 'Prescribed by $doctor'],
      true => ['${line.pack}, sold on prescription'],
      false => [line.pack],
    };
  }

  // ── Sums ──────────────────────────────────────────────────────────────────

  pw.Widget _sums() => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        flex: 12,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (_bill.gstIncluded.isPositive) ...[_gst(), pw.SizedBox(height: 16)],
            // Paise and lakh only mean something in rupees.
            if (shop.currency == '₹') ...[
              pw.Text('Total in words', style: _label),
              pw.SizedBox(height: 3),
              pw.Text(amountInWords(_bill.total), style: _body),
              pw.SizedBox(height: 16),
            ],
            if (_payCode case final code?) ...[code, pw.SizedBox(height: 16)],
            if (!_failed) pw.Text('Thank you for choosing ${shop.name}.', style: _strong),
          ],
        ),
      ),
      pw.SizedBox(width: 30),
      pw.Expanded(flex: 10, child: _totals()),
    ],
  );

  pw.Widget _gst() {
    pw.Widget cell(String words, {bool first = false, pw.TextStyle? style}) => pw.Padding(
      padding: pw.EdgeInsets.fromLTRB(first ? 0 : 6, 4.5, 0, 4.5),
      child: pw.Text(
        words,
        style: style ?? _body.copyWith(fontSize: 8.5),
        textAlign: first ? pw.TextAlign.left : pw.TextAlign.right,
      ),
    );
    final rows = gstByRate(order);
    Money sum(Money Function(GstRow) of) => Money.sum(rows.map(of));
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Table(
          border: pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.6)),
          columnWidths: const {
            0: pw.FlexColumnWidth(9),
            1: pw.FlexColumnWidth(11),
            2: pw.FlexColumnWidth(9),
            3: pw.FlexColumnWidth(9),
          },
          children: [
            pw.TableRow(
              children: [
                cell('GST rate', first: true, style: _label),
                cell('Taxable value', style: _label),
                cell('CGST', style: _label),
                cell('SGST', style: _label),
              ],
            ),
            for (final r in rows)
              pw.TableRow(
                children: [
                  cell('${r.percent}%', first: true),
                  cell(_money(r.taxable)),
                  cell(_money(r.cgst)),
                  cell(_money(r.sgst)),
                ],
              ),
            if (rows.length > 1)
              pw.TableRow(
                children: [
                  cell('Total', first: true, style: _strong.copyWith(fontSize: 8.5)),
                  cell(_money(sum((r) => r.taxable)), style: _strong.copyWith(fontSize: 8.5)),
                  cell(_money(sum((r) => r.cgst)), style: _strong.copyWith(fontSize: 8.5)),
                  cell(_money(sum((r) => r.sgst)), style: _strong.copyWith(fontSize: 8.5)),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'The item prices already include this GST of ${_money(_bill.gstIncluded)}, half of it '
          'central (CGST) and half state (SGST).',
          style: _quiet.copyWith(fontSize: 8),
        ),
      ],
    );
  }

  pw.Widget _totals() {
    final b = _bill;
    final due = order.payStatus == PayStatus.due;
    pw.Widget row(String name, String amount, {pw.TextStyle? style}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.6),
      child: pw.Row(
        children: [
          pw.Expanded(child: pw.Text(name, style: style ?? _quiet)),
          pw.Text(amount, style: style ?? _body),
        ],
      ),
    );
    pw.Widget? extra(String name, Money amount) =>
        amount.isPositive ? row(name, _money(amount)) : null;
    pw.Widget? off(String name, Money amount) =>
        amount.isPositive ? row(name, _money(-amount)) : null;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (b.mrpTotal > b.subtotal) ...[
          row('MRP total', _money(b.mrpTotal)),
          ?off('Shop discount', b.mrpTotal - b.subtotal),
        ],
        row('Items', _money(b.subtotal), style: _strong),
        ?off(b.couponCode == null ? 'Coupon' : 'Coupon ${b.couponCode}', b.couponOff),
        ?off(count(b.pointsUsed, 'point'), b.pointsOff),
        if (!order.isCounter)
          row('Delivery', b.deliveryFee.isZero ? 'Free' : _money(b.deliveryFee)),
        ?extra('Express delivery', b.expressFee),
        ?extra('Handling', b.handlingFee),
        ?extra('Tip for the rider', b.tip),
        pw.SizedBox(height: 8),
        _totalCapsule(),
        pw.SizedBox(height: 8),
        if (_failed)
          row('To pay', _money(Money.zero), style: _strong)
        else ...[
          ?extra('Paid from wallet', b.walletUsed),
          if (b.payable.isPositive)
            row(
              '${due ? 'To pay' : 'Paid'} by ${_method(order.payMethod)}',
              _money(b.payable),
              style: due ? _strong : null,
            ),
        ],
        // Only an account has a wallet. The money of an undone sale went back at the counter.
        ?extra(_hasAccount ? 'Refunded to wallet' : 'Given back', order.refunded),
        if (b.saved.isPositive && !_failed) ...[
          pw.SizedBox(height: 8),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: _pill('You saved ${_money(b.saved)}', _pal.goodSoft, _pal.good),
          ),
        ],
      ],
    );
  }

  static String _method(PayMethod m) => switch (m) {
    PayMethod.cash => 'cash',
    PayMethod.upi => 'UPI',
    PayMethod.card => 'card',
    PayMethod.wallet => 'wallet',
  };

  /// Two halves again: what it is, and how much.
  pw.Widget _totalCapsule() {
    const round = pw.Radius.circular(17);
    pw.Widget half(String words, Color back, Color ink, {bool left = false}) => pw.Container(
      height: 34,
      padding: const pw.EdgeInsets.symmetric(horizontal: 16),
      alignment: left ? pw.Alignment.centerLeft : pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: _pdf(back),
        borderRadius: left
            ? const pw.BorderRadius.horizontal(left: round)
            : const pw.BorderRadius.horizontal(right: round),
      ),
      child: pw.Text(words, style: _title.copyWith(fontSize: 13, color: _pdf(ink))),
    );
    return pw.Row(
      children: [
        pw.Expanded(child: half('Total', _pal.primary, _pal.onPrimary, left: true)),
        half(_money(_bill.total), _pal.accent, _pal.onAccent),
      ],
    );
  }

  /// Lets a customer who chose UPI pay straight from the paper in the bag.
  pw.Widget? get _payCode {
    if (order.payMethod != PayMethod.upi ||
        order.payStatus != PayStatus.due ||
        _failed ||
        !_bill.payable.isPositive ||
        !isUpiId(shop.upiId)) {
      return null;
    }
    return pw.Row(
      children: [
        pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(errorCorrectLevel: pw.BarcodeQRCorrectionLevel.medium),
          data:
              '${upiUri(upiId: shop.upiId, name: shop.name, amount: _bill.payable, note: 'Order ${order.number}')}',
          width: 74,
          height: 74,
          drawText: false,
        ),
        pw.SizedBox(width: 12),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Scan to pay ${_money(_bill.payable)}', style: _strong),
              pw.SizedBox(height: 2),
              pw.Text('With any UPI app, to ${shop.upiId}', style: _quiet),
            ],
          ),
        ),
      ],
    );
  }

  // ── Bottom ────────────────────────────────────────────────────────────────

  pw.Widget _foot(pw.Context page) {
    final ways = [
      if (shop.phone.isNotEmpty) 'call ${phoneLabel(shop.phone)}',
      if (shop.email.isNotEmpty) 'write to ${shop.email}',
    ];
    final style = _quiet.copyWith(fontSize: 8);
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 16),
      padding: const pw.EdgeInsets.only(top: 9),
      decoration: pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _line, width: 0.6)),
      ),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              [
                if (ways.isNotEmpty) 'Questions? Please ${ways.join(' or ')}.',
                'Made by computer, valid without a signature.',
              ].join(' '),
              style: style,
            ),
          ),
          pw.SizedBox(width: 16),
          pw.Text('Page ${page.pageNumber} of ${page.pagesCount}', style: style),
        ],
      ),
    );
  }
}
