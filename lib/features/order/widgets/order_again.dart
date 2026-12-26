import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';

/// Puts everything from an old order into the basket and goes there. Says what could not
/// come along, or came in a smaller number.
void orderAgain(BuildContext context, WidgetRef ref, Order order) {
  final before = ref.read(cartProvider);
  final cart = ref.read(cartProvider.notifier);
  final short = cart.addAll([
    for (final l in order.lines) CartItem(productId: l.productId, qty: l.qty),
  ]);
  if (ref.read(cartProvider).units == before.units) {
    Toast.show(
      context,
      order.lines.every((l) => (before.items[l.productId] ?? 0) > 0)
          ? 'All of it is in your basket already'
          : 'None of this is in the shop right now',
      tone: Tone.warn,
      icon: Icons.inventory_2_outlined,
    );
    return;
  }
  context.push<void>(Paths.cart).ignore();
  if (short.isEmpty) return;
  Toast.show(
    context,
    short.length > 2
        ? '${count(short.length, 'item')} could not be added in full'
        : '${joinWords(short)} could not be added in full',
    tone: Tone.warn,
    icon: Icons.inventory_2_outlined,
    stay: const Duration(seconds: 5),
  );
}
