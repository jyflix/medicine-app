import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/pickers.dart';
import '../common/shelf.dart' show priceBeside;
import 'cautions.dart';
import 'decisions.dart';
import 'large_text.dart';
import 'order_sheets.dart';
import 'order_steps.dart';

/// Asks the customer whether something else will do for [line], which is not on the shelf. True
/// once they were asked.
Future<bool> offerAnother(BuildContext context, Order order, OrderLine line) async =>
    await showAppSheet<bool>(
      context,
      title: 'Offer replacement',
      builder: (context) => _Offer(orderId: order.id, productId: line.productId),
    ) ??
    false;

/// The way to [offerAnother] for [line], or why there is none. Nothing before the order is
/// accepted: until then nobody has promised anything.
class OfferAnother extends ConsumerWidget {
  const OfferAnother({
    super.key,
    required this.order,
    required this.line,
    required this.onAsked,
    this.tone = ButtonTone.soft,
  });

  final Order order;
  final OrderLine line;
  final VoidCallback onAsked;
  final ButtonTone tone;

  /// Why nothing can be offered for [line], whatever it is. Null when something can.
  static String? never(WidgetRef ref, Order order, OrderLine line) {
    if (order.offer case final open? when open.productId != line.productId) {
      return 'Waiting for ${customerOf(order)} to answer about '
          '${order.lineOf(open.productId)?.name ?? 'another item'}';
    }
    final wanted = ref.row(Col.products, line.productId);
    if (wanted == null || order.hasAccount && !line.needsRx) return null;
    return offerProblem(order, line, wanted, line.qty, shop: ref.watch(shopProvider));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What only goes over the counter is there. It just cannot go with a rider.
    final isHere = staysInShop(order, ref.watch(findProductProvider)).contains(line.productId);
    if (order.status != OrderStatus.accepted || isHere) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Gap.s),
      child: switch (never(ref, order, line)) {
        null => CapsuleButton(
          label: 'Offer replacement',
          tone: tone,
          celebrate: false,
          onPressed: () async {
            if (await offerAnother(context, order, line)) onAsked();
          },
        ),
        final why => Text(why, textAlign: TextAlign.center, style: context.text.bodySmall),
      },
    );
  }
}

class _Offer extends ConsumerStatefulWidget {
  const _Offer({required this.orderId, required this.productId});

  final String orderId, productId;

  @override
  ConsumerState<_Offer> createState() => _OfferState();
}

class _OfferState extends ConsumerState<_Offer> {
  /// What was found on the shelf by hand.
  String? _found;

  /// The one to offer. Null until somebody chooses: then it is the first on the list.
  String? _chosen;

  /// How many. Null until somebody counts: then as many as they had ordered.
  int? _packs;

  void _choose(String id) => setState(() {
    _chosen = id;
    _packs = null;
  });

  Future<void> _find() async {
    final found = await pickProduct(context, title: 'Search products');
    if (found == null || !mounted) return;
    _found = found.id;
    _choose(found.id);
  }

  Future<void> _ask(Order order, OrderLine line, Product other, int qty) async {
    await ref.read(decisionsProvider.notifier).send();
    await ref.read(apiProvider).offerInstead(order.id, line.productId, other.id, qty);
    if (!mounted) return;
    popIfOnTop(context, true);
    Toast.show(
      context,
      'Sent. ${customerOf(order)} has ${offerOpenFor.inMinutes} minutes to answer.',
      tone: Tone.good,
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(orderNowProvider(widget.orderId));
    final line = order?.lineOf(widget.productId);
    if (order == null || line == null || order.status != OrderStatus.accepted) {
      return const MovedOn('This item no longer needs a replacement.');
    }
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final find = ref.watch(findProductProvider), wanted = find(line.productId);
    final who = customerOf(order);
    final beside = <PricedItem>[
      for (final l in order.lines)
        if (l.productId != line.productId)
          if (find(l.productId) case final product?) (product: product, qty: l.qty),
    ];
    String? problemOf(Product p, int qty) => p.stockOn(now) < 1
        ? '${p.name} is out of stock too'
        : offerProblem(order, line, p, qty, shop: shop);

    // The same medicine from other makers, those that can be offered first and then by price.
    final twins = [
      if (wanted != null)
        for (final p in ref.watch(productsProvider))
          if (p.isSubstituteFor(wanted) && p.stockOn(now) >= line.qty) p,
    ];
    if (wanted != null) {
      int rank(Product p) => problemOf(p, line.qty) == null ? 0 : 1;
      twins.sort((a, b) {
        final first = rank(a) - rank(b);
        return first != 0 ? first : priceBeside(a, wanted).compareTo(priceBeside(b, wanted));
      });
    }
    final choices = [if (!twins.any((p) => p.id == _found)) ?find(_found ?? ''), ...twins.take(4)];
    final other = choices.where((p) => p.id == (_chosen ?? choices.first.id)).firstOrNull;
    int most(Product p) => math.max(1, math.min(p.stockOn(now), p.roomBeside(beside)));
    final qty = other == null ? 0 : (_packs ?? line.qty).clamp(1, most(other));

    final problem = other == null ? null : problemOf(other, qty);
    final change = other == null || problem != null
        ? null
        : offerPreview(order, line, other, qty, shop: shop);
    final cautions = other == null
        ? const <Caution>[]
        : [
            ...cautionsFor(
              [for (final i in beside) i.product, other],
              family: ref.row(Col.users, order.customer.id)?.patients ?? const [],
              catalogue: ref.watch(productsProvider),
              place: 'for this order',
            ).where((c) => c.productIds.contains(other.id)),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.m),
          child: Text(
            twins.isEmpty ? 'No other brand of ${line.name} in stock' : 'For ${line.name}',
            style: context.text.bodySmall,
          ),
        ),
        PanelGroup(
          children: [
            for (final p in choices)
              _Choice(
                p,
                key: ValueKey(p.id),
                line: line,
                qty: p == other ? qty : line.qty,
                stepper: QuantityStepper(
                  small: true,
                  name: nameBeside(p, line),
                  addLabel: 'Offer',
                  value: p == other ? qty : 0,
                  max: most(p),
                  onFull: () => Toast.show(
                    context,
                    p.stockOn(now) <= qty ? 'Only ${p.stockOn(now)} left' : p.limitBeside(beside),
                  ),
                  onChanged: (packs) => p != other
                      ? _choose(p.id)
                      : packs == 0
                      ? _choose('')
                      : setState(() => _packs = packs),
                ),
                onTap: p == other ? null : () => _choose(p.id),
              ),
            PanelRow(
              key: const ValueKey('find'),
              icon: Icons.search_rounded,
              title: 'Search products',
              onTap: () => _find().ignore(),
            ),
          ],
        ),
        Unfold(
          child: cautions.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('cautions'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: CautionList(cautions: cautions),
                ),
        ),
        Unfold(
          child: problem != null
              ? Padding(
                  key: const ValueKey('problem'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: NoticePanel(
                    icon: Icons.info_outline_rounded,
                    title: 'Cannot be offered',
                    text: problem,
                  ),
                )
              : change == null
              ? null
              : Padding(
                  key: const ValueKey('bill'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: NewBill(
                    order: order,
                    after: (bill: change.bill, back: change.back, points: change.points),
                    title: change.more.isZero
                        ? 'Same price'
                        : change.more.isNegative
                        ? '${-change.more} less'
                        : '${change.more} more',
                  ),
                ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'Ask $who',
          celebrate: false,
          onPressed: change == null ? null : () => _ask(order, line, other!, qty),
        ),
      ],
    );
  }
}

/// Something that can be offered in place of [line], and what [qty] packs of it cost.
class _Choice extends StatelessWidget {
  const _Choice(
    this.product, {
    super.key,
    required this.line,
    required this.qty,
    required this.stepper,
    required this.onTap,
  });

  final Product product;
  final OrderLine line;
  final int qty;
  final Widget stepper;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final title = brandBeside(product, line), maker = product.maker;
    final more = [
      if (title != maker) maker,
      // One price is not like the other if there is not as much in it.
      if (product.pack != line.pack) product.pack,
    ].where((words) => words.isNotEmpty).join(', ');
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, Gap.m, 12, Gap.m),
      child: Row(
        children: [
          if (!isLargeText(context)) ...[
            MedicineArt.product(product, size: 48),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                WholeWords(child: Text(title, style: context.text.titleMedium)),
                if (more.isNotEmpty) Text(more, style: context.text.bodySmall),
                Text(
                  // So that all of them can be compared.
                  '${product.price * qty}${qty > 1 ? ' for $qty' : ''}',
                  style: numberStyle(15, weight: FontWeight.w600, color: context.pal.ink),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          stepper,
        ],
      ),
    );
    return onTap == null ? row : Pressable(onTap: onTap, depth: 0.985, child: row);
  }
}
