import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/order_parts.dart' show PayMethodWords;
import 'pack_chips.dart';

// Money that went back to customers, in words and as a list.

/// The picture for each way to give money back.
extension RefundWayIcon on RefundWay {
  /// The one of the same way to pay.
  IconData get icon => PayMethod.values.byName(name).icon;
}

/// What went back, in words.
extension RefundWords on Refund {
  /// "₹31", or "120 points" when nothing else was paid.
  String get sum => amount.isPositive ? '$amount' : count(points, 'point');

  /// "Zinc 20 and 2 packs of Baby wipes". Empty when it was not about single items.
  String whatOf(Order order) => joinWords([
    for (final item in items)
      if (order.lineOf(item.productId) case final line?) packsOf(line, item.qty),
  ]);
}

/// Every time something went back for an order: how much and how, what for, and by whom.
/// The latest stands on top.
class RefundList extends StatelessWidget {
  const RefundList(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.m,
    children: [for (final refund in order.refunds.reversed) _row(context, refund)],
  );

  Widget _row(BuildContext context, Refund r) {
    final pal = context.pal, what = r.whatOf(order);
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.m,
        children: [
          if (context.roomy) Icon(r.how.icon, size: 22, color: pal.primaryText),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r.sum} went back ${r.how.phrase}', style: context.text.titleMedium),
                if (r.reason.isNotEmpty || what.isNotEmpty)
                  Text([if (r.reason.isNotEmpty) r.reason, if (what.isNotEmpty) what].join(': ')),
                Text(
                  [
                    '${dayTimeLabel(r.at, now)}${r.byName.isEmpty ? '' : ', by ${r.byName}'}',
                    if (r.restocked) 'Back on the shelf',
                  ].join('. '),
                  style: context.text.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
