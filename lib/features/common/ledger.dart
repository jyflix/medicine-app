import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/panel.dart';

/// "₹50", or "20 points".
String ledgerAmount(LedgerKind kind, int amount) =>
    kind == LedgerKind.points ? count(amount, 'point') : '${Money(amount)}';

/// Money or points in and out, newest first, under a heading for each day. Used for a
/// customer's wallet and a rider's earnings.
class LedgerPanel extends StatelessWidget {
  const LedgerPanel({super.key, required this.entries, required this.now, this.orderPath});

  final List<LedgerEntry> entries;
  final DateTime now;

  /// Where a row about an order leads. Null makes rows plain text.
  final String Function(String orderId)? orderPath;

  @override
  Widget build(BuildContext context) {
    final sorted = [...entries]..sort((a, b) => b.at.compareTo(a.at));
    final days = <DateTime, List<LedgerEntry>>{};
    for (final e in sorted) {
      (days[dayOf(e.at)] ??= []).add(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(key: day, value: rows) in days.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, Gap.m, 4, Gap.s),
            child: Text(
              dayLabel(day, now),
              style: context.text.labelLarge!.copyWith(color: context.pal.muted),
            ),
          ),
          PanelGroup(children: [for (final e in rows) _row(context, e)]),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, LedgerEntry e) {
    final pal = context.pal;
    final into = e.amount >= 0;
    final open = orderPath != null && e.orderId != null;
    // At the largest text the words and a big amount need the whole row. The sign says the same.
    final hasRoom = MediaQuery.textScalerOf(context).scale(1) < 1.5;
    return PanelRow(
      leading: !hasRoom
          ? null
          : IconWell(
              into ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: into ? pal.goodSoft : pal.sunken,
              ink: into ? pal.good : pal.muted,
            ),
      title: e.title,
      subtitle: clockLabel(e.at),
      onTap: open ? () => context.push<void>(orderPath!(e.orderId!)).ignore() : null,
      trailing: Text(
        '${into ? '+' : '-'}${ledgerAmount(e.kind, e.amount.abs())}',
        style: numberStyle(15, weight: FontWeight.w700, color: into ? pal.good : pal.ink),
      ),
    );
  }
}
