import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../../core/state/store.dart';
import '../../staff/cautions.dart';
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
  /// Set once somebody has pulled a bill off, so nobody has to tell them again.
  static const _knows = 'pulled-a-bill';

  final _scroll = ScrollController();
  late final bool _explain = ref.read(storeProvider).read(_knows) == null;
  bool _ripped = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onRip() {
    ref.read(storeProvider).write(_knows, 'yes');
    setState(() => _ripped = true);
  }

  @override
  Widget build(BuildContext context) {
    final Sold(:given) = widget.sold;
    final order = ref.row(Col.orders, widget.sold.order.id) ?? widget.sold.order;
    final till = ref.read(tillProvider.notifier);
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final undone = order.status.isFailed;
    final change = given - order.bill.total;
    return AppPage(
      title: undone ? 'Sale undone' : 'Sale finished',
      subtitle: [
        order.number,
        if (order.customer.phone.isNotEmpty || order.customer.name != walkInCustomer)
          order.customer.name,
      ].join(', '),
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
              NoticePanel(
                icon: Icons.undo_rounded,
                title: 'Give ${order.bill.total} back',
                text: 'The packs count as on the shelf again.',
              ),
              CapsuleButton(
                label: 'Put the items back on the bill',
                icon: Icons.receipt_long_rounded,
                tone: ButtonTone.soft,
                onPressed: till.putBack,
              ),
            ]
          : [
              if (change.isPositive)
                _fading(PayAmount('Give back', change, color: context.pal.good, place: 'back')),
              // Painted from the bottom up, because the paper falls in front of the rest.
              Column(
                verticalDirection: VerticalDirection.up,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.l,
                children: [
                  _fading(
                    PanelGroup(
                      children: [
                        PanelRow(
                          icon: Icons.undo_rounded,
                          tone: Tone.bad,
                          title: 'Undo this sale',
                          subtitle:
                              'Until '
                              '${midSentence(dayTimeLabel(order.createdAt.add(undoSaleFor), now))}',
                          onTap: () => askToUndoSale(context, ref, order),
                        ),
                      ],
                    ),
                  ),
                  if (_explain && !Motion.reduced(context))
                    _fading(
                      Text(
                        'Pull the bill off, or tap "Next customer".',
                        textAlign: TextAlign.center,
                        style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                      ),
                    ),
                  BillPrinter(
                    key: widget.printer,
                    mayPull: () => !_scroll.hasClients || _scroll.offset <= 0,
                    onRip: _onRip,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(shop.name, textAlign: TextAlign.center, style: context.text.titleMedium),
        const SizedBox(height: 2),
        Text(
          '${order.number}, ${fullDateLabel(order.createdAt)}, ${clockLabel(order.createdAt)}',
          textAlign: TextAlign.center,
          style: context.text.bodySmall,
        ),
        const ReceiptRule(),
        for (final line in order.lines) ReceiptLine('${line.qty} x ${line.name}', '${line.total}'),
        const ReceiptRule(),
        if (!bill.roundOff.isZero) ReceiptLine('Round off', bill.roundOff.format(plus: true)),
        ReceiptLine('Total', '${bill.total}', strong: true),
        // Only a registered shop may collect GST.
        if (shop.gstin.isNotEmpty) ReceiptLine('GST in these prices', '${bill.gstIncluded}'),
        if (given > bill.total) ...[
          ReceiptLine('Cash', '$given'),
          ReceiptLine('Change', '${given - bill.total}'),
        ] else
          ReceiptLine('Paid by', order.payMethod.label),
      ],
    );
  }
}
