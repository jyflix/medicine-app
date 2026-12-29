import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/panel.dart';

/// Money or points in and out on one card, newest first. Used for a customer's wallet and a rider's
/// earnings.
class LedgerPanel extends StatelessWidget {
  const LedgerPanel({super.key, required this.entries, required this.now, this.orderPath});

  final List<LedgerEntry> entries;
  final DateTime now;

  /// See [LedgerRow.orderPath].
  final String Function(String orderId)? orderPath;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final entry in [...entries]..sort((a, b) => b.at.compareTo(a.at)))
        LedgerRow(entry, now: now, orderPath: orderPath),
    ],
  );
}

/// What it was for, when, and how much.
class LedgerRow extends StatelessWidget {
  const LedgerRow(this.entry, {super.key, required this.now, this.orderPath});

  final LedgerEntry entry;
  final DateTime now;

  /// Where a row about an order leads. Null makes it plain text.
  final String Function(String orderId)? orderPath;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final LedgerEntry(:amount, :kind, :orderId) = entry;
    final into = amount >= 0;
    final sign = into ? '+' : '-';
    final points = kind == LedgerKind.points;
    return PanelRow(
      // At the largest text the words and a big amount need the whole row. The sign says the same.
      leading: !context.roomy
          ? null
          : IconWell(
              into ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: into ? pal.goodSoft : pal.sunken,
              ink: into ? pal.good : pal.muted,
            ),
      title: entry.title,
      subtitle: dayTimeLabel(entry.at, now),
      onTap: orderPath == null || orderId == null
          ? null
          : () => context.push<void>(orderPath!(orderId)).ignore(),
      trailing: Text(
        '$sign${points ? amount.abs() : Money(amount.abs())}',
        // On the page it stands among the points.
        semanticsLabel: points ? '$sign${count(amount.abs(), 'point')}' : null,
        style: numberStyle(16, weight: FontWeight.w700, color: into ? pal.good : pal.ink),
      ),
    );
  }
}
