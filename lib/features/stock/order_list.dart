import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import '../common/pickers.dart';
import '../common/swipe_away.dart';
import '../staff/moving_list.dart';
import '../staff/shelves.dart';
import 'buying.dart';
import 'widgets/count_field.dart';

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
    final product = await pickProduct(context, title: 'Add to the list');
    if (product == null || !context.mounted) return;
    final listed = ref.read(buyListProvider).where((l) => l.product.id == product.id).firstOrNull;
    if (listed == null) {
      final sold = ref.read(unitsSoldProvider)[product.id] ?? 0;
      final now = ref.read(clockProvider)();
      final packs = packsToBuy(product, sold: sold, now: now);
      ref.read(buyChangesProvider.notifier).setQty(product, packs == 0 ? 10 : packs);
    }
    await _askHowMany(context, product.id);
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
      title: 'Who sends it?',
      body: 'These products leave the list and wait on the stock page until the box is here.',
      hint: 'Name of the wholesaler',
      confirm: 'Save',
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
        '${sent.number} is on its way',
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
    final lines = ref.watch(buyListProvider);
    final changed = ref.watch(buyChangesProvider.select((c) => c.isNotEmpty));
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final packs = lines.fold(0, (sum, l) => sum + l.qty);
    final asText = CapsuleButton(
      label: 'Share as text',
      icon: Icons.ios_share_rounded,
      celebrate: false,
      onPressed: () =>
          Share.text(context, buyListText(lines, shop, now), subject: 'Order from ${shop.name}'),
    );
    final asTable = CapsuleButton(
      label: 'As a table',
      tone: ButtonTone.soft,
      celebrate: false,
      onPressed: () => Share.csv(
        context,
        name: 'Order from ${shop.name} ${fullDateLabel(now)}',
        rows: buyListTable(lines),
      ),
    );
    // Two buttons in large letters would leave no room for the list.
    final roomy = context.roomy;
    return AppPage(
      title: 'Order list',
      actions: [
        RoundButton(
          icon: Icons.add_rounded,
          label: 'Add something else',
          onTap: () => _add(context, ref),
        ),
      ],
      bottom: lines.isEmpty
          ? null
          : roomy
          ? ButtonRow(buttons: [(3, asText), (2, asTable)])
          : asText,
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: lines.isEmpty
                ? _Enough(changed: changed, onAdd: () => _add(context, ref))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        howMuchToBuy,
                        style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                      ),
                      const SizedBox(height: Gap.l),
                      Text(
                        '${count(lines.length, 'product')}, ${count(packs, 'pack')}',
                        style: context.text.titleLarge,
                      ),
                      const SizedBox(height: Gap.m),
                      CapsuleButton(
                        label: 'I have ordered this',
                        icon: Icons.local_shipping_outlined,
                        tone: ButtonTone.soft,
                        celebrate: false,
                        onPressed: () => _ordered(context, ref, lines).ignore(),
                      ),
                      const SizedBox(height: Gap.s),
                    ],
                  ),
          ),
        ),
        PageSliver(
          child: MovingList(
            items: lines,
            idOf: (l) => l.product.id,
            gap: Gap.s,
            builder: (context, l) => _Line(l, now),
          ),
        ),
        if (lines.isNotEmpty && !roomy)
          PageSliver(
            top: Gap.m,
            child: SliverToBoxAdapter(child: asTable),
          ),
        if (lines.isNotEmpty && changed)
          PageSliver(
            child: SliverToBoxAdapter(
              child: Center(
                child: CapsuleButton(
                  label: 'Start again with the suggestions',
                  small: true,
                  expand: false,
                  tone: ButtonTone.soft,
                  onPressed: ref.read(buyChangesProvider.notifier).startAgain,
                ),
              ),
            ),
          ),
      ],
    );
  }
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
      '${p.name} taken off the list',
      icon: Icons.delete_outline_rounded,
      action: 'Undo',
      onAction: () => keeper.restore(p.id, before),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = line.product, left = p.stockOn(now);
    final roomy = context.roomy;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(p.name, style: context.text.titleMedium),
        Text('${p.pack}, ${p.maker}', style: context.text.bodySmall),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: left == 0 ? 'Sold out' : '$left left',
                style: !p.isLowOn(now)
                    ? null
                    : TextStyle(color: context.pal.bad, fontWeight: FontWeight.w600),
              ),
              TextSpan(text: line.sold == 0 ? ', none sold lately' : ', ${line.sold} a month'),
            ],
          ),
          style: context.text.bodySmall!.copyWith(color: context.pal.ink),
        ),
      ],
    );
    final stepper = QuantityStepper(
      small: true,
      name: p.name,
      value: line.qty,
      max: 999,
      onChanged: (qty) =>
          qty == 0 ? _takeOff(context, ref) : ref.read(buyChangesProvider.notifier).setQty(p, qty),
    );
    return ClipRRect(
      borderRadius: Corner.medium,
      child: ColoredBox(
        color: context.pal.surface,
        child: SwipeAway(
          label: 'Take ${p.name} off the list',
          onAway: () => _takeOff(context, ref),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Pressable(
                        onTap: () => _askHowMany(context, p.id),
                        hint: 'Opens a field for the number of packs',
                        depth: 0.98,
                        shape: const RoundedRectangleBorder(borderRadius: Corner.small),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              if (roomy) ...[
                                MedicineArt.product(p, size: 46),
                                const SizedBox(width: 12),
                              ],
                              Expanded(child: words),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (roomy) ...[const SizedBox(width: 8), stepper],
                  ],
                ),
                if (!roomy) Align(alignment: Alignment.centerRight, child: stepper),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Everything is in stock, or everything was taken off.
class _Enough extends ConsumerWidget {
  const _Enough({required this.changed, required this.onAdd});

  final bool changed;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: Gap.xl),
    child: changed
        ? EmptyState(
            art: const Spot(SpotKind.allDone),
            title: 'Nothing on the list',
            body: 'You took everything off.',
            action: 'Start again',
            onAction: ref.read(buyChangesProvider.notifier).startAgain,
          )
        : EmptyState(
            art: const Spot(SpotKind.allDone),
            title: 'Enough of everything',
            body: 'What runs low shows here by itself, with a suggestion for how much to buy.',
            action: 'Add something else',
            onAction: onAdd,
          ),
  );
}

/// A sheet to type a larger number or step to it. It also shows how the suggestion was worked out.
Future<void> _askHowMany(BuildContext context, String productId) =>
    showAppSheet<void>(context, title: 'How many packs?', builder: (_) => _HowMany(productId));

class _HowMany extends ConsumerWidget {
  const _HowMany(this.productId);

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final line = ref.watch(buyListProvider).where((l) => l.product.id == productId).firstOrNull;
    final product = line?.product ?? ref.watch(onShelfProvider(productId));
    if (product == null) return const Text('This product is no longer here.');
    final now = ref.watch(clockProvider)();
    final sold = ref.watch(unitsSoldProvider.select((s) => s[productId] ?? 0));
    final qty = line?.qty ?? 0;
    final sum = buySum(product, sold: sold, now: now);
    final keeper = ref.read(buyChangesProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${product.name}, ${product.maker}',
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.l),
        CountField(
          label: 'Packs to buy',
          value: qty,
          max: 9999,
          onChanged: (qty) => keeper.setQty(product, qty),
        ),
        const SizedBox(height: Gap.l),
        Panel(
          color: context.pal.sunken,
          child: Column(
            children: [
              ReceiptLine('Sells in $paceDays days', '${sum.sells}'),
              ReceiptLine('Low-stock level', '+ ${sum.reserve}'),
              if (sum.spare > 0) ReceiptLine('To be above that level', '+ ${sum.spare}'),
              ReceiptLine(
                sum.usable == product.stockOn(now)
                    ? 'On the shelf'
                    : 'On the shelf, without what expires first',
                '\u2212 ${sum.usable}',
              ),
              const ReceiptRule(),
              ReceiptLine('Suggested', '${sum.packs}', strong: true),
            ],
          ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(label: 'Done', onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}
