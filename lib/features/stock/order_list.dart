import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/pickers.dart';
import '../common/swipe_away.dart';
import '../staff/moving_list.dart';
import '../staff/shelves.dart';
import 'buying.dart';
import 'widgets/chip_button.dart';
import 'widgets/count_field.dart';
import 'widgets/product_name.dart';

/// Opens the list of what to buy.
void openOrderList(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => const OrderListScreen())).ignore();

/// What to buy from the wholesaler: suggested from what sold, changed by hand and shared as a
/// message or a table.
class OrderListScreen extends ConsumerWidget {
  const OrderListScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final product = await pickProduct(context, title: 'Add product');
    if (product == null || !context.mounted) return;
    final listed = ref.read(buyListProvider).where((l) => l.product.id == product.id).firstOrNull;
    if (listed == null) {
      final sold = ref.read(unitsSoldProvider)[product.id] ?? 0;
      final now = ref.read(clockProvider)();
      final packs = packsToBuy(product, sold: sold, now: now);
      ref.read(buyChangesProvider.notifier).setQty(product, packs == 0 ? 10 : packs);
    }
    await _askHowMany(context, product);
  }

  /// Hands the list to another app, as words for a chat or as a table for a computer.
  Future<void> _share(BuildContext context, WidgetRef ref, List<BuyLine> lines) async {
    final asTable = await showAppSheet<bool>(
      context,
      title: 'Share order list',
      padding: EdgeInsets.zero,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PanelRow(
            icon: Icons.chat_rounded,
            title: 'Message',
            onTap: () => Navigator.pop(context, false),
          ),
          PanelRow(
            icon: Icons.table_chart_rounded,
            title: 'Spreadsheet',
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (asTable == null || !context.mounted) return;
    final shop = ref.read(shopProvider), now = ref.read(clockProvider)();
    await (asTable
        ? Share.csv(
            context,
            name: 'Order from ${shop.name} ${fullDateLabel(now)}',
            rows: buyListTable(lines),
          )
        : Share.text(context, buyListText(lines, shop, now), subject: 'Order from ${shop.name}'));
  }

  /// Saves the list as an order that is on its way. Its products leave the list, which starts again
  /// for the next one.
  Future<void> _ordered(BuildContext context, WidgetRef ref, List<BuyLine> lines) async {
    final before = [...ref.read(backendProvider).db.all(Col.purchases)]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final known = {
      for (final p in before)
        if (p.supplier.isNotEmpty) p.supplier,
    };
    final supplier = await askText(
      context,
      title: 'Supplier',
      hint: 'Name (optional)',
      confirm: 'Mark as ordered',
      initial: known.firstOrNull ?? '',
      suggestions: known.length < 2 ? const [] : [...known.take(4)],
      required: false,
      maxLength: 60,
    );
    if (supplier == null || !context.mounted) return;
    final anywhere = Overlay.of(context, rootOverlay: true).context;
    final api = ref.read(apiProvider), keeper = ref.read(buyChangesProvider.notifier);
    final changes = ref.read(buyChangesProvider);
    await attempt(anywhere, () async {
      final sent = await api.savePurchase({
        for (final l in lines) l.product.id: l.qty,
      }, supplier: supplier);
      keeper.startAgain();
      if (!anywhere.mounted) return;
      Toast.show(
        anywhere,
        'Marked as ordered',
        tone: Tone.good,
        action: 'Undo',
        onAction: () => attempt(anywhere, () async {
          await api.deletePurchase(sent.id);
          keeper.restoreAll(changes);
        }).ignore(),
      );
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(buyListProvider), now = ref.watch(clockProvider)();
    final changed = ref.watch(buyChangesProvider.select((c) => c.isNotEmpty));
    final reset = ref.read(buyChangesProvider.notifier).startAgain;
    return AppPage(
      title: 'Order list',
      actions: [
        RoundButton(icon: Icons.add_rounded, label: 'Add product', onTap: () => _add(context, ref)),
      ],
      bottom: lines.isEmpty
          ? null
          : Row(
              spacing: Gap.m,
              children: [
                RoundButton(
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  color: context.pal.soft,
                  ink: context.pal.onSoft,
                  onTap: () => _share(context, ref, lines).ignore(),
                ),
                Expanded(
                  child: CapsuleButton(
                    label: 'Mark as ordered',
                    celebrate: false,
                    onPressed: () => _ordered(context, ref, lines).ignore(),
                  ),
                ),
              ],
            ),
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: lines.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: Gap.xl),
                    child: EmptyState(
                      art: const Spot(SpotKind.allDone),
                      title: 'Nothing to order',
                      // Everything was taken off, or there is enough of everything.
                      action: changed ? 'Reset list' : 'Add product',
                      onAction: changed ? reset : () => _add(context, ref),
                    ),
                  )
                : _Sums(lines, onReset: changed ? reset : null),
          ),
        ),
        PageSliver(
          child: MovingList(
            items: lines,
            idOf: (l) => l.product.id,
            builder: (context, l) => _Line(l, now),
          ),
        ),
      ],
    );
  }
}

/// How much is on the list, and the way back to what was suggested.
class _Sums extends StatelessWidget {
  const _Sums(this.lines, {required this.onReset});

  final List<BuyLine> lines;

  /// Null while nothing was changed by hand.
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Row(
      spacing: Gap.m,
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${count(lines.length, 'product')}, ${packs(lines.fold(0, (sum, l) => sum + l.qty))}',
              style: context.text.titleMedium,
            ),
          ),
        ),
        Swap(
          alignment: Alignment.centerRight,
          child: switch (onReset) {
            null => const SizedBox(),
            final reset => ChipButton(
              icon: Icons.restart_alt_rounded,
              label: 'Reset',
              onTap: reset,
            ),
          },
        ),
      ],
    ),
  );
}

class _Line extends ConsumerWidget {
  const _Line(this.line, this.now);

  final BuyLine line;
  final DateTime now;

  void _takeOff(BuildContext context, WidgetRef ref) {
    final p = line.product;
    final keeper = ref.read(buyChangesProvider.notifier);
    final before = ref.read(buyChangesProvider)[p.id];
    keeper.setQty(p, 0);
    Toast.show(
      context,
      '${p.name} removed',
      icon: Icons.delete_outline_rounded,
      action: 'Undo',
      onAction: () => keeper.restore(p.id, before),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = line.product, left = p.stockOn(now);
    return ClipRRect(
      borderRadius: Corner.medium,
      child: ColoredBox(
        color: context.pal.surface,
        child: SwipeAway(
          label: 'Remove ${p.name}',
          onAway: () => _takeOff(context, ref),
          child: Pressable(
            onTap: () => _askHowMany(context, p),
            hint: 'Opens the number of packs',
            nested: true,
            depth: 0.985,
            shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (context.roomy) ...[
                    MedicineArt.product(p, size: 56),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ProductName(p),
                        const SizedBox(height: Gap.s),
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Tag(
                                  left == 0 ? 'Out of stock' : '$left left',
                                  tone: left == 0
                                      ? Tone.bad
                                      : p.isLowOn(now)
                                      ? Tone.warn
                                      : Tone.plain,
                                ),
                              ),
                            ),
                            const SizedBox(width: Gap.m),
                            QuantityStepper(
                              small: true,
                              name: p.name,
                              value: line.qty,
                              max: 999,
                              onChanged: (qty) => qty == 0
                                  ? _takeOff(context, ref)
                                  : ref.read(buyChangesProvider.notifier).setQty(p, qty),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet to type a larger number or step to it. It also shows how the suggestion was worked out.
Future<void> _askHowMany(BuildContext context, Product product) =>
    showAppSheet<void>(context, title: product.name, builder: (_) => _HowMany(product.id));

class _HowMany extends ConsumerWidget {
  const _HowMany(this.productId);

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final line = ref.watch(buyListProvider).where((l) => l.product.id == productId).firstOrNull;
    final product = line?.product ?? ref.watch(onShelfProvider(productId));
    if (product == null) return const Text('Product not found');
    final now = ref.watch(clockProvider)();
    final sold = ref.watch(unitsSoldProvider.select((s) => s[productId] ?? 0));
    final sum = buySum(product, sold: sold, now: now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Packs to order', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        CountField(
          label: 'Packs to order',
          value: line?.qty ?? 0,
          max: 9999,
          onChanged: (qty) => ref.read(buyChangesProvider.notifier).setQty(product, qty),
        ),
        const SizedBox(height: Gap.xl),
        Panel(
          color: context.pal.sunken,
          child: Column(
            children: [
              ReceiptLine('Sold in $paceDays days', '${sum.sells}'),
              ReceiptLine('Low stock level', '+ ${sum.reserve}'),
              if (sum.spare > 0) ReceiptLine('Extra', '+ ${sum.spare}'),
              ReceiptLine(
                sum.usable == product.stockOn(now) ? 'In stock' : 'In stock, not expiring',
                '\u2212 ${sum.usable}',
              ),
              const ReceiptRule(),
              ReceiptLine('Suggested', packs(sum.packs), strong: true),
            ],
          ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(label: 'Done', onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}
