import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// How the cash that should be in the drawer comes about.
class DrawerSums extends StatelessWidget {
  const DrawerSums(this.close, {super.key, this.onOpening, this.isCounted = false});

  final DayClose close;

  /// Changes the opening cash. Null once the day is closed.
  final VoidCallback? onOpening;

  /// Whether somebody has counted. Then what they found stands beside what was expected.
  final bool isCounted;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      _Line('Opening cash', '${close.opening}', onEdit: onOpening),
      _Line('Cash sales', '+ ${close.sales}'),
      if (!close.fromRiders.isZero) _Line('From riders', '+ ${close.fromRiders}'),
      if (!close.toRiders.isZero) _Line('Paid to riders', '- ${close.toRiders}'),
      if (!close.back.isZero) _Line('Refunds', '- ${close.back}'),
      if (isCounted) ...[
        _Line('Expected', '${close.expected}', isTotal: true),
        _Line('Counted', '${close.counted}', isTotal: true),
      ],
    ],
  );
}

class _Line extends StatelessWidget {
  const _Line(this.what, this.sum, {this.isTotal = false, this.onEdit});

  final String what, sum;
  final bool isTotal;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final line = MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Row(
                spacing: Gap.s,
                children: [
                  Flexible(
                    child: Text(
                      what,
                      style: isTotal ? context.text.titleMedium : context.text.bodyLarge,
                    ),
                  ),
                  if (onEdit != null) Icon(Icons.edit_rounded, size: 18, color: pal.primaryText),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Text(
              sum,
              style: numberStyle(
                17,
                weight: isTotal ? FontWeight.w700 : FontWeight.w600,
                color: pal.ink,
              ),
            ),
          ],
        ),
      ),
    );
    return onEdit == null
        ? line
        : Pressable(onTap: onEdit, depth: 0.985, label: 'Edit opening cash, $sum', child: line);
  }
}
