import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';

/// The way to the basket from the corner of a page, and the place packs fly to. Messages come out
/// below it, so that the packs can be seen as they land.
class BasketButton extends ConsumerWidget {
  const BasketButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(cartProvider.select((cart) => cart.units));
    return KeepClear(
      child: CartTarget(
        child: RoundButton(
          icon: Icons.shopping_basket_outlined,
          label: 'Basket',
          badge: units,
          badgeWords: units == 0 ? 'empty' : packs(units),
          onTap: () => context.push<void>(Paths.cart).ignore(),
        ),
      ),
    );
  }
}
