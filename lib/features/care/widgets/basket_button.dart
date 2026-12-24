import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';

/// The way to the basket from the corner of a care screen, and the place packs fly to.
class BasketButton extends ConsumerWidget {
  const BasketButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(cartProvider.select((c) => c.units));
    void open() => context.push<void>(Paths.cart).ignore();
    return CartTarget(
      // The badge of a round button counts what is new, and a basket counts what is in it.
      child: Semantics(
        button: true,
        label: units == 0 ? 'Basket, empty' : 'Basket, ${count(units, 'item')}',
        excludeSemantics: true,
        onTap: open,
        child: RoundButton(
          icon: Icons.shopping_basket_outlined,
          label: 'Basket',
          badge: units,
          onTap: open,
        ),
      ),
    );
  }
}

/// Puts [items] in the basket and lets every pack fly there from the widget at [context], one
/// after another. Says what could not be added in full.
Future<void> fillBasket(BuildContext context, WidgetRef ref, List<CartItem> items) async {
  final cart = ref.read(cartProvider.notifier), before = {...ref.read(cartProvider).items};
  final short = cart.addAll(items);
  final db = ref.read(backendProvider).db;
  final added = [
    for (final i in items)
      if (db.find(Col.products, i.productId) case final p?
          when cart.qtyOf(p.id) > (before[p.id] ?? 0))
        p,
  ];
  if (short.isEmpty) {
    Toast.show(
      context,
      '${count(added.length, 'medicine')} in your basket',
      tone: Tone.good,
      icon: Icons.shopping_basket_rounded,
    );
  } else {
    Haptics.error();
    Toast.show(
      context,
      '${added.isEmpty ? 'Nothing more was added.' : 'Added what we could.'} '
      'Not in full: ${joinWords(short.toSet().toList())}.',
      tone: Tone.warn,
      stay: const Duration(seconds: 6),
    );
  }
  for (final p in added) {
    if (!context.mounted) return;
    FlyToCart.send(context, a: Color(p.colorA), b: Color(p.colorB)).ignore();
    await Future<void>.delayed(const Duration(milliseconds: 130));
  }
}
