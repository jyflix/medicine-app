import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../bill.dart';
import 'landing.dart';

/// Puts the bill at the counter aside: its paper shrinks to a slip in the row above the products.
void putBillAside(BuildContext context, WidgetRef ref) {
  final view = ref.read(billViewProvider);
  final aside = ref.read(asideBillsProvider.notifier).putAside();
  if (aside == null) {
    Haptics.error();
    Toast.show(context, 'Five bills are waiting already. Finish one of them first.');
    return;
  }
  Haptics.snap();
  _shrink(context, view, aside, ref.read(clockProvider)());
}

void _shrink(BuildContext context, BillView view, AsideBill aside, DateTime now) => Landing.travel(
  context,
  from: billPaper,
  to: _placeOf(aside),
  draw: (t) => _Folding(view, aside, now, small: t),
);

/// The [Landing] of the open bill.
const billPaper = 'paper';

String _placeOf(AsideBill aside) => 'aside/${aside.id}';

/// The bills that were put aside, as slips in a row. A tap opens one of them again, and what is
/// at the counter takes its place.
class AsideSlips extends ConsumerWidget {
  const AsideSlips({super.key, required this.onOpen});

  /// Called before a bill is opened, so that nobody is in the middle of a payment.
  final VoidCallback onOpen;

  void _open(BuildContext context, WidgetRef ref, AsideBill aside) {
    onOpen();
    final view = ref.read(asideViewProvider(aside.id)), before = ref.read(billViewProvider);
    final now = ref.read(clockProvider)();
    final place = _placeOf(aside), start = Landing.of(place);
    final swapped = ref.read(asideBillsProvider.notifier).open(aside);
    Haptics.snap();
    if (swapped != null) _shrink(context, before, swapped, now);
    if (start == null) return;
    Landing.travel(
      context,
      from: place,
      to: billPaper,
      draw: (t) => _Folding(view, aside, now, small: 1 - t),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bills = ref.watch(asideBillsProvider);
    final size = _Slip.sizeOf(context), step = size.width + Gap.s;
    return Unfold(
      child: bills.isEmpty
          ? null
          : LayoutBuilder(
              key: const ValueKey('slips'),
              builder: (context, box) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: EdgeInsets.fromLTRB(
                  pageInset(box.maxWidth),
                  0,
                  pageInset(box.maxWidth),
                  Gap.m,
                ),
                child: AnimatedContainer(
                  // With other letters everything is there in its new size at once.
                  key: ValueKey(size),
                  duration: Motion.reduced(context) ? Duration.zero : Motion.base,
                  curve: Motion.travel,
                  width: step * bills.length - Gap.s,
                  height: size.height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final (i, aside) in bills.indexed)
                        AnimatedPositioned(
                          key: ValueKey(aside.id),
                          duration: Motion.reduced(context) ? Duration.zero : Motion.base,
                          curve: Motion.travel,
                          left: step * i,
                          width: size.width,
                          height: size.height,
                          child: Landing(
                            _placeOf(aside),
                            child: _Slip(aside, onTap: () => _open(context, ref, aside)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _Slip extends ConsumerWidget {
  const _Slip(this.aside, {required this.onTap});

  final AsideBill aside;
  final VoidCallback onTap;

  static Size sizeOf(BuildContext context) {
    final scale = math.min(MediaQuery.textScalerOf(context).scale(10) / 10, 1.6);
    return Size(136 * scale, 20 + 42 * scale);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(asideViewProvider(aside.id)), now = ref.watch(clockProvider)();
    return Pressable(
      onTap: onTap,
      label:
          'Bill of ${view.total}, put aside at ${clockLabel(aside.since)}, '
          '${_who(aside, view)}. Open it.',
      depth: 0.94,
      shape: const RoundedRectangleBorder(borderRadius: Corner.small),
      child: ReceiptPaper(padding: EdgeInsets.zero, child: _SlipWords(view, aside, now)),
    );
  }
}

/// Whoever left their name is easier to find again than "2 items".
String _who(AsideBill aside, BillView view) =>
    aside.bill.customer.isEmpty ? packs(view.units) : aside.bill.customer.split(' ').first;

class _SlipWords extends StatelessWidget {
  const _SlipWords(this.view, this.aside, this.now);

  final BillView view;
  final AsideBill aside;
  final DateTime now;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.6,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(13, 8, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${view.total}', maxLines: 1, style: numberStyle(18, color: context.pal.ink)),
          Text(
            '${_who(aside, view)}, '
            '${dayOf(aside.since) == dayOf(now) ? clockLabel(aside.since) : midSentence(dayLabel(aside.since, now))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodySmall,
          ),
        ],
      ),
    ),
  );
}

/// The paper on its way between the open bill and the slip: what is written on it gets smaller
/// with it, until only the sum can be read.
class _Folding extends StatelessWidget {
  const _Folding(this.view, this.aside, this.now, {required this.small});

  final BillView view;
  final AsideBill aside;
  final DateTime now;

  /// 0 for the open bill, 1 for the slip.
  final double small;

  @override
  Widget build(BuildContext context) => ReceiptPaper(
    padding: EdgeInsets.zero,
    child: ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 1 - const Interval(0.4, 0.8).transform(small),
            child: _fit(
              350,
              Column(
                children: [
                  const SizedBox(height: 6),
                  for (final (:product, :qty, stock: _) in view.lines.take(8))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
                      child: Row(
                        spacing: 12,
                        children: [
                          MedicineArt.product(product, size: 46),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(product.name, maxLines: 1, style: context.text.titleMedium),
                                Text(
                                  '${product.price * qty}',
                                  style: numberStyle(17, color: context.pal.ink),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          Opacity(
            opacity: const Interval(0.6, 1).transform(small),
            child: _fit(_Slip.sizeOf(context).width, _SlipWords(view, aside, now)),
          ),
        ],
      ),
    ),
  );

  /// Laid out for this [width], and then made as wide as the paper is.
  static Widget _fit(double width, Widget child) => FittedBox(
    fit: BoxFit.fitWidth,
    alignment: Alignment.topCenter,
    child: SizedBox(width: width, child: child),
  );
}
