import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/order_sheets.dart';
import '../till.dart';
import 'bill_printer.dart';
import 'till_pay.dart';

/// Paid: the bill comes out of the printer, with the change to give back above it and
/// everything that may be done with the sale below.
class TillDone extends ConsumerStatefulWidget {
  const TillDone(this.sold, {super.key, required this.printer});

  final Sold sold;

  /// The button outside of this page tears the bill off with it.
  final GlobalKey<BillPrinterState> printer;

  @override
  ConsumerState<TillDone> createState() => _TillDoneState();
}

class _TillDoneState extends ConsumerState<TillDone> {
  final _scroll = ScrollController();
  bool _ripped = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Sold(:given) = widget.sold;
    final order = ref.row(Col.orders, widget.sold.order.id) ?? widget.sold.order;
    final till = ref.read(tillProvider.notifier);
    final shop = ref.watch(shopProvider);
    final undone = order.status.isFailed;
    final change = given - order.bill.total;
    return AppPage(
      title: undone ? 'Sale undone' : 'Sale complete',
      subtitle: order.customer.name == walkInCustomer ? null : order.customer.name,
      controller: _scroll,
      // Up here they stay in one place, however long the bill is.
      actions: [
        if (!undone) ...[
          RoundButton(
            icon: Icons.print_outlined,
            label: 'Print invoice',
            onTap: () => attempt(context, () => InvoiceActions.print(context, order, shop)),
          ),
          RoundButton(
            icon: Icons.ios_share_rounded,
            label: 'Share invoice',
            onTap: () => attempt(context, () => InvoiceActions.share(context, order, shop)),
          ),
        ],
      ],
      children: undone
          ? [
              PayAmount('Return to customer', order.bill.total, place: 'back'),
              CapsuleButton(
                label: 'Restore bill',
                icon: Icons.receipt_long_rounded,
                tone: ButtonTone.soft,
                onPressed: till.putBack,
              ),
            ]
          : [
              if (change.isPositive)
                _fading(PayAmount('Change', change, color: context.pal.good, place: 'back')),
              // Painted from the bottom up, because the paper falls in front of the rest.
              Column(
                verticalDirection: VerticalDirection.up,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.xl,
                children: [
                  _fading(
                    Center(
                      child: CapsuleButton(
                        label: 'Undo sale',
                        icon: Icons.undo_rounded,
                        tone: ButtonTone.danger,
                        small: true,
                        expand: false,
                        onPressed: () => askToUndoSale(context, ref, order).ignore(),
                      ),
                    ),
                  ),
                  BillPrinter(
                    key: widget.printer,
                    mayPull: () => !_scroll.hasClients || _scroll.offset <= 0,
                    onRip: () => setState(() => _ripped = true),
                    onTorn: till.next,
                    child: PrintedBill(order, given: given),
                  ),
                ],
              ),
            ],
    );
  }

  /// Everything but the paper belongs to the last customer, and goes as soon as it is off.
  Widget _fading(Widget child) => IgnorePointer(
    ignoring: _ripped,
    child: AnimatedOpacity(opacity: _ripped ? 0 : 1, duration: Motion.quick, child: child),
  );
}

/// The words on the paper.
class PrintedBill extends ConsumerWidget {
  const PrintedBill(this.order, {super.key, this.given = Money.zero});

  final Order order;

  /// Cash that was handed over. Zero when it was the exact amount or no cash at all.
  final Money given;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider), bill = order.bill;
    final at = '${fullDateLabel(order.createdAt)}, ${clockLabel(order.createdAt)}';
    final lines = [for (final line in order.lines) ('${line.qty} x ${line.name}', '${line.total}')];
    return LayoutBuilder(
      builder: (context, box) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: _lettersFor(context, lines, box.maxWidth),
        child: Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(shop.name, textAlign: TextAlign.center, style: context.text.titleMedium),
              const SizedBox(height: 2),
              for (final words in [order.number, at])
                Text(words, textAlign: TextAlign.center, style: context.text.bodySmall),
              const ReceiptRule(),
              for (final (name, sum) in lines) ReceiptLine(name, sum),
              const ReceiptRule(),
              if (!bill.roundOff.isZero) ReceiptLine('Round off', bill.roundOff.format(plus: true)),
              ReceiptLine('Total', '${bill.total}', strong: true),
              // Only a registered shop may collect GST.
              if (shop.gstin.isNotEmpty) ReceiptLine('GST included', '${bill.gstIncluded}'),
              if (given > bill.total) ...[
                ReceiptLine('Cash', '$given'),
                ReceiptLine('Change', '${given - bill.total}'),
              ] else
                ReceiptLine('Paid by', order.payMethod.label),
            ],
          ),
        ),
      ),
    );
  }

  /// How large the letters may be so that every product which has room in one line at the normal
  /// size still has it. The paper gets no wider with them.
  static double _lettersFor(BuildContext context, List<(String, String)> lines, double room) {
    final wanted = context.letters;
    if (wanted <= 1 || !context.roomy) return wanted;
    final painter = TextPainter(textDirection: Directionality.of(context));
    double widthOf(String words, TextStyle style) =>
        (painter
              ..text = TextSpan(text: words, style: style)
              ..layout())
            .width;
    var most = wanted;
    for (final (name, sum) in lines) {
      final width =
          widthOf(name, context.text.bodyMedium!) +
          widthOf(sum, numberStyle(15.5, weight: FontWeight.w600)) +
          Gap.l;
      if (width <= room) most = math.min(most, room / width);
    }
    painter.dispose();
    return math.max(1, most);
  }
}
