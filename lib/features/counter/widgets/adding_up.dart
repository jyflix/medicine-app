import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/staircase.dart';
import '../report.dart';

/// How the prices on the packs become the sales. The totals on the page have to differ, and
/// this is what lies between them.
Future<void> showAddingUp(BuildContext context, Report report, {required String when}) =>
    showAppSheet<void>(
      context,
      title: 'How it adds up',
      builder: (context) => _AddingUp(report, when: when),
    );

class _AddingUp extends StatelessWidget {
  const _AddingUp(this.report, {required this.when});

  final Report report;
  final String when;

  @override
  Widget build(BuildContext context) {
    final (:goods, :off, :fees, :rounded, :refunds, :tips) = report.adding;
    final tax = Money.sum(report.gst.map((g) => g.tax));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(when),
        const SizedBox(height: Gap.m),
        Staircase([
          (label: 'Goods at your prices', amount: goods, sum: true),
          if (!off.isZero) (label: 'Coupons and points', amount: -off, sum: false),
          if (!fees.isZero) (label: 'Delivery and packing', amount: fees, sum: false),
          if (!rounded.isZero) (label: 'Round off', amount: rounded, sum: false),
          if (!refunds.isZero) (label: 'Refunds', amount: -refunds, sum: false),
          (label: 'Sales', amount: report.sales.total, sum: true),
        ]),
        const SizedBox(height: Gap.l),
        Panel(
          color: context.pal.sunken,
          radius: Corner.m,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.xs,
            children: [
              Text(
                'There is $tax of GST in the goods. Without it, and after coupons and points, '
                'they were worth ${goods - off - tax}.',
              ),
              if (tips.isPositive)
                Text('Tips of $tips belong to the riders, so they are not counted.'),
            ],
          ),
        ),
      ],
    );
  }
}
