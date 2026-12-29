import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// The money between a rider and the pharmacy as the two halves of a capsule: what they still
/// get paid, and the cash in their pocket that belongs to it. The halves click shut when the page
/// opens.
class PurseHalves extends StatelessWidget {
  const PurseHalves({super.key, required this.owed, required this.cash});

  final Money owed, cash;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final beside = context.roomy;
    const round = Radius.circular(44), lip = Radius.circular(8);
    final halves = [
      _Half(
        title: 'You earn',
        amount: owed,
        color: pal.primary,
        ink: pal.onPrimary,
        shape: beside
            ? const BorderRadius.horizontal(left: round, right: lip)
            : const BorderRadius.vertical(top: round, bottom: lip),
        inset: beside ? const EdgeInsets.fromLTRB(26, 24, 10, 24) : null,
      ),
      _Half(
        title: 'Cash to deposit',
        amount: cash,
        color: pal.accent,
        ink: pal.onAccent,
        shape: beside
            ? const BorderRadius.horizontal(left: lip, right: round)
            : const BorderRadius.vertical(top: lip, bottom: round),
        inset: beside ? const EdgeInsets.fromLTRB(20, 24, 12, 24) : null,
      ),
    ];
    return Springy(
      from: 16,
      target: 0,
      spring: Motion.bouncy,
      builder: (context, open, _) {
        // Past closed they would overlap, so there they only touch.
        final gap = 3 + (open < 0 ? 0.0 : open);
        return beside
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [for (final half in halves) Expanded(child: half)],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: halves,
              );
      },
    );
  }
}

/// The amount goes first, so that the two stand on the same line however long the names are.
class _Half extends StatelessWidget {
  const _Half({
    required this.title,
    required this.amount,
    required this.color,
    required this.ink,
    required this.shape,
    required this.inset,
  });

  final String title;
  final Money amount;
  final Color color, ink;
  final BorderRadius shape;
  final EdgeInsets? inset;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$title $amount',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: shape),
      child: Padding(
        padding: inset ?? const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: RollingMoney(
                value: amount,
                style: numberStyle(36, color: ink),
              ),
            ),
            const SizedBox(height: Gap.xs),
            // One line each and both in the same size, however large the letters are.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: context.roomy ? 1.1 : double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(title, style: context.text.titleSmall!.copyWith(color: ink)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
