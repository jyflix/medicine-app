import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import 'decisions.dart';
import 'large_text.dart';
import 'order_sheets.dart';
import 'order_steps.dart' show firstNameOf;

/// Packs in an order that the maker called back. They cannot leave the shop, and there are two
/// ways out: other packs from the shelf, or going without them.
class RecalledPacks extends StatelessWidget {
  const RecalledPacks(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => Column(
    spacing: Gap.m,
    children: [
      for (final line in order.lines)
        if (line.hasRecalled) _Recalled(order, line, key: ValueKey(line.productId)),
    ],
  );
}

class _Recalled extends ConsumerWidget {
  const _Recalled(this.order, this.line, {super.key});

  final Order order;
  final OrderLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, packs = line.batches.where((b) => b.recalled);
    final numbers = joinWords([for (final b in packs) b.batchNo]);
    final qty = packs.fold(0, (sum, b) => sum + b.qty);
    final why = ref
        .row(Col.products, line.productId)
        ?.batches
        .where((b) => packs.any((p) => p.batchNo == b.batchNo))
        .map((b) => b.recalled?.reason)
        .nonNulls
        .firstOrNull;
    return Panel(
      color: pal.badSoft,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          _Words(
            title: packs.length == 1
                ? 'Batch $numbers is recalled'
                : 'Batches $numbers are recalled',
            text:
                'Put ${qty == 1 ? 'the pack' : 'the $qty packs'} of ${line.name} aside.'
                '${why == null || why.isEmpty ? '' : ' The reason: $why'}',
          ),
          ButtonRow(
            least: 230,
            buttons: [
              (
                1,
                CapsuleButton(
                  label: 'Swap it',
                  small: true,
                  tone: ButtonTone.light,
                  onPressed: () => swapRecalled(context, ref, order, line),
                ),
              ),
              (
                1,
                CapsuleButton(
                  label: 'Take it off',
                  small: true,
                  tone: ButtonTone.light,
                  onPressed: () => takeOffOrder(context, order, productId: line.productId),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Something in a bag was recalled while it was on the road. The rider was told not to hand it
/// over. Now it either comes back, or it was too late.
class RecalledOnRoad extends ConsumerWidget {
  const RecalledOnRoad(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, who = customerOf(order);
    final rider = firstNameOf(order.rider?.name ?? '', unknown: 'The rider');
    final what = shortList([
      for (final l in order.lines)
        if (l.hasRecalled) l.name,
    ]);
    return Panel(
      color: pal.badSoft,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          _Words(title: '$what is recalled', text: '$rider was told to bring the whole bag back.'),
          ButtonRow(
            least: 440,
            buttons: [
              (
                1,
                CapsuleButton(
                  label: 'It is coming back',
                  small: true,
                  tone: ButtonTone.light,
                  onPressed: () => askToCloseDelivery(context, ref, order, isRecalled: true),
                ),
              ),
              (
                1,
                CapsuleButton(
                  label: '$who has it already',
                  small: true,
                  tone: ButtonTone.light,
                  onPressed: () => askWhetherHandedOver(context, ref, order),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The hand that says stop, and why.
class _Words extends StatelessWidget {
  const _Words({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isLargeText(context)) ...[
          Icon(Icons.front_hand_rounded, size: 24, color: context.pal.bad),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(title, style: context.text.titleMedium),
              Text(text, style: context.text.bodySmall!.copyWith(color: context.pal.ink)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Takes packs of another batch for what is recalled in [order], or only in one [line] of it,
/// and says which.
Future<void> swapRecalled(
  BuildContext context,
  WidgetRef ref,
  Order order, [
  OrderLine? line,
]) async {
  final api = ref.read(apiProvider), backend = ref.read(backendProvider);
  // The shop may not know yet what was decided a moment ago.
  await ref.read(decisionsProvider.notifier).send();
  final lines = [
    for (final l in order.lines)
      if (l.hasRecalled && (line == null || l.productId == line.productId)) l,
  ];
  for (final l in lines) {
    await api.swapBatch(order.id, l.productId);
  }
  if (!context.mounted) return;
  final now = backend.db.find(Col.orders, order.id)?.lines ?? const [];
  final fresh = {
    for (final old in lines)
      for (final l in now)
        if (l.productId == old.productId)
          for (final b in l.batches)
            if (!b.recalled && old.batches.every((o) => o.batchNo != b.batchNo || o.qty < b.qty))
              '${b.batchNo}, ${monthLabel(b.expiry)}',
  };
  Toast.show(
    context,
    fresh.isEmpty ? 'Swapped' : 'Take ${joinWords(fresh.toList())} instead',
    tone: Tone.good,
    stay: const Duration(seconds: 6),
  );
}
