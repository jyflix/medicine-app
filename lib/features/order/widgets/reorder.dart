import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';

/// Puts everything from an old order into the basket. What is in there already counts, so a second
/// tap does not double it. The packs fly from the widget at [from], and a message says how many
/// came along or what is missing. With [offersBasket] it has a way to the basket, too.
///
/// Returns whether any of the order is in the basket now.
bool reorder(BuildContext from, WidgetRef ref, Order order, {bool offersBasket = true}) {
  final before = ref.read(cartProvider).items, cart = ref.read(cartProvider.notifier);
  cart.addAll([
    for (final l in order.lines)
      if (l.qty - (before[l.productId] ?? 0) case final more when more > 0)
        CartItem(productId: l.productId, qty: more),
  ]);
  final added = [
    for (final l in order.lines)
      if (cart.qtyOf(l.productId) > (before[l.productId] ?? 0)) l,
  ];
  final short = [
    for (final l in order.lines)
      if (cart.qtyOf(l.productId) < l.qty) l,
  ];
  final isIn = order.lines.any((l) => cart.qtyOf(l.productId) > 0);
  final router = GoRouter.of(from);
  Toast.show(
    from,
    !isIn
        ? 'None of these items are available'
        : short.isNotEmpty
        ? _missing(short, cart.qtyOf)
        : added.isEmpty
        ? 'Already in your basket'
        : '${count(added.length, 'item')} added',
    tone: short.isNotEmpty
        ? Tone.warn
        : added.isEmpty
        ? Tone.plain
        : Tone.good,
    icon: short.isNotEmpty ? Icons.info_outline_rounded : Icons.shopping_basket_rounded,
    action: offersBasket && isIn ? 'View basket' : null,
    onAction: () => router.push<void>(Paths.cart).ignore(),
    stay: const Duration(seconds: 5),
  );
  isIn ? _fly(from, added).ignore() : Haptics.error();
  return isIn;
}

/// "Vitamin C 500 is not available", or "Only 3 of ORS orange available" when a few came along.
String _missing(List<OrderLine> short, int Function(String productId) qtyOf) {
  if (short case [final line]) {
    final qty = qtyOf(line.productId);
    return qty == 0 ? '${line.name} is not available' : 'Only $qty of ${line.name} available';
  }
  final which = short.length > 2
      ? count(short.length, 'item')
      : joinWords([for (final line in short) line.name]);
  final gone = short.every((line) => qtyOf(line.productId) == 0);
  return '$which are not ${gone ? '' : 'fully '}available';
}

/// One after another, each in its own colours. A few are enough to tell the story.
Future<void> _fly(BuildContext from, List<OrderLine> lines) async {
  for (final line in lines.take(4)) {
    if (!from.mounted) return;
    FlyToCart.send(from, a: Color(line.colorA), b: Color(line.colorB)).ignore();
    await Future<void>.delayed(const Duration(milliseconds: 120));
  }
}

/// Puts an old order into the basket, and is the way there once it is in.
class ReorderButton extends ConsumerStatefulWidget {
  const ReorderButton(this.order, {super.key, this.tone = ButtonTone.primary});

  final Order order;
  final ButtonTone tone;

  @override
  ConsumerState<ReorderButton> createState() => _ReorderButtonState();
}

class _ReorderButtonState extends ConsumerState<ReorderButton> {
  bool _isIn = false;

  @override
  Widget build(BuildContext context) {
    // Until they take it all out again.
    final isIn = ref.watch(cartProvider.select((cart) => !cart.isEmpty)) && _isIn;
    return CapsuleButton(
      step: isIn,
      label: isIn ? 'View basket' : 'Reorder',
      icon: isIn ? Icons.shopping_basket_rounded : Icons.replay_rounded,
      tone: widget.tone,
      onPressed: isIn
          ? () => context.push<void>(Paths.cart).ignore()
          : () {
              final isIn = reorder(context, ref, widget.order, offersBasket: false);
              setState(() => _isIn = isIn);
            },
    );
  }
}
