import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import 'basket_facts.dart';
import 'layout.dart';
import 'swipe_away.dart';

/// What is in the basket, on one card. Lines close up when they leave and open again where
/// they were when that is undone.
class BasketLines extends ConsumerStatefulWidget {
  const BasketLines({super.key});

  @override
  ConsumerState<BasketLines> createState() => _BasketLinesState();
}

class _BasketLinesState extends ConsumerState<BasketLines> {
  /// Every line shown so far, in order. One that has left keeps its place, closed.
  List<String> _places = const [];

  static List<String> _merge(List<String> before, List<String> now) {
    final places = [...now];
    for (final (i, id) in before.indexed) {
      if (now.contains(id)) continue;
      places.insert(i == 0 ? 0 : places.indexOf(before[i - 1]) + 1, id);
    }
    return places;
  }

  void _takeOut(Product product) {
    final cart = ref.read(cartProvider.notifier);
    final before = ref.read(cartProvider).items;
    cart.remove(product.id);
    Toast.show(
      context,
      '${product.name} removed',
      icon: Icons.delete_outline_rounded,
      action: 'Undo',
      onAction: () => cart.putBack(product.id, before),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = ref.watch(cartViewProvider.select((v) => v.lines));
    final byId = {for (final l in lines) l.product.id: l};
    _places = _merge(_places, [...byId.keys]);
    final first = lines.firstOrNull?.product.id;
    return ClipRRect(
      borderRadius: Corner.large,
      child: Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            for (final id in _places)
              Unfold(
                key: ValueKey(id),
                child: switch (byId[id]) {
                  null => null,
                  final line => Column(
                    children: [
                      if (id != first) const Divider(indent: 18, endIndent: 18),
                      SwipeAway(
                        label: 'Remove ${line.product.name}',
                        onAway: () => _takeOut(line.product),
                        child: _Line(line, onRemove: () => _takeOut(line.product)),
                      ),
                    ],
                  ),
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _Line extends ConsumerWidget {
  const _Line(this.line, {required this.onRemove});

  final CartLine line;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:product, :qty) = line;
    final cart = ref.read(cartProvider.notifier);
    final trouble = ref.watch(troubleProvider.select((all) => all[product.id]));
    final roomy = isRoomy(context);
    final stepper = QuantityStepper(
      small: true,
      name: product.name,
      value: qty,
      max: cart.mostOf(product),
      onChanged: (q) => q == 0 ? onRemove() : cart.setQty(product, q),
      onFull: () => Toast.show(context, cart.whyNoMore(product)),
    );
    final price = RollingMoney(
      value: product.price * qty,
      style: numberStyle(18, color: context.pal.ink),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.name, style: context.text.titleMedium),
        const SizedBox(height: 1),
        Text(
          qty > 1 ? '${product.pack}, ${product.price} each' : product.pack,
          style: context.text.bodySmall,
        ),
        Unfold(
          child: trouble == null ? null : _TroubleNote(product, trouble, key: ValueKey(trouble)),
        ),
        const SizedBox(height: 6),
        if (roomy)
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [price, stepper],
            ),
          )
        else
          price,
      ],
    );
    if (!roomy) return LargeItem(product: product, stepper: stepper, words: words);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Picture(product, size: 68),
          const SizedBox(width: 14),
          Expanded(child: words),
        ],
      ),
    );
  }
}

/// An item when text is very large: [words] get the whole width, and the picture and the
/// [stepper] stand above them.
class LargeItem extends StatelessWidget {
  const LargeItem({super.key, required this.product, required this.stepper, required this.words});

  final Product product;
  final Widget stepper;
  final Widget words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [_Picture(product, size: 56), stepper],
        ),
        const SizedBox(height: 8),
        words,
      ],
    ),
  );
}

/// The picture of a product. A tap leads to its page.
class _Picture extends StatelessWidget {
  const _Picture(this.product, {required this.size});

  final Product product;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => context.push<void>(Paths.product(product.id)).ignore(),
    label: 'About ${product.name}',
    child: MedicineTile(product: product, size: size),
  );
}

/// Says what is wrong with a line and puts it right in one tap.
class _TroubleNote extends ConsumerWidget {
  const _TroubleNote(this.product, this.trouble, {super.key});

  final Product product;
  final Trouble trouble;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final slot = ref.watch(cartProvider.select((c) => c.slot));
    final now = ref.watch(clockProvider)();
    final words = troubleWords(
      product,
      trouble,
      ref.watch(cartViewProvider.select((v) => v.lines)),
      slot,
      now,
    );
    final fix = switch (trouble) {
      (kind: TroubleKind.expires, left: _) => 'Deliver sooner',
      (kind: _, left: 0) => 'Remove',
      (kind: _, :final left) => 'Make it $left',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.small),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(words, style: context.text.labelMedium!.copyWith(color: pal.warn)),
                ),
              ),
              Pressable(
                onTap: () => ref.read(cartProvider.notifier).fix(product.id, trouble),
                shape: const StadiumBorder(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                  child: Text(
                    fix,
                    style: context.text.labelMedium!.copyWith(
                      color: pal.ink,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
