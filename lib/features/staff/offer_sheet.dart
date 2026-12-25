import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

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
      title: 'Instead of ${line.name}',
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
      return '${customerOf(order)} has not answered yet about '
          '${order.lineOf(open.productId)?.name ?? 'another item'}. One question at a time.';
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
          label: 'Offer another one',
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
    final found = await pickProduct(context, title: 'Find another one');
    if (found == null || !mounted) return;
    _found = found.id;
    _choose(found.id);
  }

  Future<void> _ask(Order order, OrderLine line, Product other, int qty) async {
    await ref.read(decisionsProvider.notifier).send();
    await ref.read(apiProvider).offerInstead(order.id, line.productId, other.id, qty);
    if (!mounted) return;
    Navigator.pop(context, true);
    Toast.show(
      context,
      '${customerOf(order)} has ${offerOpenFor.inMinutes} minutes to answer',
      tone: Tone.good,
    );
  }

  /// "₹43 for 2", so that all of them can be compared.
  static String _price(Product p, int qty) => '${p.price * qty}${qty > 1 ? ' for $qty' : ''}';

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(orderNowProvider(widget.orderId));
    final line = order?.lineOf(widget.productId);
    if (order == null || line == null || order.status != OrderStatus.accepted) {
      return const MovedOn('There is nothing to choose for this item any more.');
    }
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final find = ref.watch(findProductProvider), wanted = find(line.productId);
    final who = customerOf(order), large = isLargeText(context);
    final beside = <PricedItem>[
      for (final l in order.lines)
        if (l.productId != line.productId)
          if (find(l.productId) case final product?) (product: product, qty: l.qty),
    ];
    String? problemOf(Product p, int qty) => p.stockOn(now) < 1
        ? '${p.name} is sold out too. Choose another one.'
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
        if (twins.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.m),
            child: Text(
              'The same medicine from another maker is not on the shelf.',
              style: context.text.bodySmall,
            ),
          ),
        PanelGroup(
          children: [
            for (final p in choices)
              PanelRow(
                key: ValueKey(p.id),
                leading: large ? null : MedicineArt.product(p, size: 48),
                title: p.name,
                subtitle: [
                  [p.maker, p.pack].where((s) => s.isNotEmpty).join(', '),
                  _price(p, p == other ? qty : line.qty),
                ].join('\n'),
                trailing: QuantityStepper(
                  small: true,
                  name: p.name,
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
              title: choices.isEmpty ? 'Find it on the shelf' : 'Something else',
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
                    title: 'Not this one',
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
                        ? 'It costs $who the same'
                        : change.more.isNegative
                        ? '${-change.more} less for $who'
                        : '${change.more} more for $who',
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
