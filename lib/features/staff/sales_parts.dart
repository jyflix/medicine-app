import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import 'sales_figures.dart';
import 'words.dart';

// What the overview and the reports both show about sales.

/// How sales moved against the time before: "up 12%, vs last Thursday". Where a share would say too
/// little it is the amount. Nothing at all as long as there is no time before.
class SalesTrend extends StatelessWidget {
  const SalesTrend({
    super.key,
    required this.now,
    required this.before,
    required this.share,
    required this.then,
  });

  final Money now;
  final Money? before;

  /// How much more it is, as a share of [before]. Null when that would be a joke, such as "3,000%
  /// more" than a single order.
  final double? share;

  /// What it is measured against: "last Thursday", "previous 7 days".
  final String then;

  @override
  Widget build(BuildContext context) {
    final before = this.before, share = this.share;
    if (before == null) return const SizedBox(width: double.infinity);
    final growth = whole(now) - whole(before), by = growth.minor.sign;
    final text = by == 0
        ? 'Same'
        : share == null
        ? '${by < 0 ? -growth : growth}'
        : ChartFormat.percent(share.abs());
    return Semantics(
      label: by == 0 ? 'As much as $then' : '${by > 0 ? 'Up' : 'Down'} ${spoken(text)} from $then',
      excludeSemantics: true,
      child: Swap(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          key: ValueKey((text, by, then)),
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: Gap.s,
            runSpacing: Gap.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tag(
                text,
                tone: switch (by) {
                  0 => Tone.plain,
                  > 0 => Tone.good,
                  _ => Tone.bad,
                },
                icon: switch (by) {
                  0 => Icons.east_rounded,
                  > 0 => Icons.arrow_upward_rounded,
                  _ => Icons.arrow_downward_rounded,
                },
              ),
              Text('vs $then', style: context.text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// A titled panel for one part of a report.
class ReportPanel extends StatelessWidget {
  const ReportPanel(this.title, {super.key, this.note, required this.child});

  final String title;

  /// One short line, where the figures would raise a question without it.
  final String? note;
  final Widget child;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: context.text.titleMedium)),
        if (note case final note?) Text(note, style: context.text.bodySmall),
        const SizedBox(height: Gap.l),
        child,
      ],
    ),
  );
}

/// Which kinds of goods were sold, as a ring.
class CategoryPanel extends StatelessWidget {
  const CategoryPanel(this.categories, {super.key});

  /// See [salesByCategory].
  final List<({String name, Money total})> categories;

  @override
  Widget build(BuildContext context) => ReportPanel(
    'Sales by category',
    child: RingChart(
      label: 'Sales by category',
      format: ChartFormat.moneyWhole,
      slices: [for (final c in categories) RingSlice(c.name, c.total.minor)],
    ),
  );
}

/// A medicine that sells well: its picture, how many packs, and what they brought in.
class SellerRow extends StatelessWidget {
  const SellerRow(this.seller, {super.key});

  final Seller seller;

  @override
  Widget build(BuildContext context) => PanelRow(
    leading: MedicineArt.line(seller.line, size: 48),
    title: seller.line.name,
    subtitle: '${seller.units} sold',
    value: '${whole(seller.total)}',
  );
}
