import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../shelf.dart';
import 'shelf_parts.dart';

/// The same medicine from other makers for less, with one tap to take it instead. Takes no
/// room when there is none.
class Twins extends ConsumerWidget {
  const Twins({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final twins = ref.watch(cheaperTwinsProvider(product.id));
    if (twins.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Same medicine, better price'),
        const SizedBox(height: 2),
        Text(
          'Same ingredient, strength and form. Only the maker is different.'
          '${product.needsRx ? ' The pharmacist checks the change against your prescription.' : ''}',
          style: context.text.bodySmall,
        ),
        for (final twin in twins)
          Padding(
            key: ValueKey(twin.id),
            padding: const EdgeInsets.only(top: Gap.l),
            child: _Twin(twin, insteadOf: product),
          ),
      ],
    );
  }
}

class _Twin extends ConsumerStatefulWidget {
  const _Twin(this.twin, {required this.insteadOf});

  final Product twin, insteadOf;

  @override
  ConsumerState<_Twin> createState() => _TwinState();
}

class _TwinState extends ConsumerState<_Twin> {
  final _pack = GlobalKey<PackPictureState>();

  void _swap() {
    final cart = ref.read(cartProvider.notifier);
    final before = ref.read(cartProvider);
    final old = widget.insteadOf, twin = widget.twin;
    final wanted = cart.qtyOf(old.id);
    // Out with the old one first: the limit counts for the medicine, whoever makes it.
    cart.setQty(old, 0);
    final got = cart.setQty(twin, wanted);
    ref.read(lastPacksProvider.notifier).touch(twin.id);
    _pack.currentState?.toss();
    Haptics.success();
    final less = old.price * wanted - twin.price * got;
    Toast.show(
      context,
      got < wanted
          ? 'Swapped. There are only $got of these'
          : old.needsRx
          ? 'Swapped, $less less. The pharmacist checks it against your prescription'
          : 'Swapped. You pay $less less',
      action: 'Undo',
      onAction: () => cart.change((_) => before),
    );
  }

  @override
  Widget build(BuildContext context) {
    final twin = widget.twin, old = widget.insteadOf, pal = context.pal;
    final (mine, others) = (
      ref.watch(holdProvider(old.id)).now,
      ref.watch(holdProvider(twin.id)).now,
    );
    final samePack = unitsIn(twin) == unitsIn(old);
    final less = samePack
        ? '${old.price - twin.price} less'
        : '${((1 - priceBeside(twin, old)) * 100).round()}% less for the same amount';
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(twin.maker, style: context.text.titleMedium),
        if (!samePack) Text(twin.pack, style: context.text.bodySmall),
        const SizedBox(height: 1),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${twin.price}',
                style: numberStyle(16, color: pal.ink),
              ),
              TextSpan(
                text: '  $less',
                style: context.text.bodySmall!.copyWith(
                  color: pal.good,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final action = Swap(
      child: mine > 0 && others == 0
          ? _SwapButton(key: const ValueKey('swap'), name: twin.maker, onTap: _swap)
          : BasketStepper(key: const ValueKey('add'), product: twin, pack: _pack),
    );
    return Row(
      children: [
        Expanded(
          child: Pressable(
            onTap: () => _pack.currentState?.open(),
            label: '${twin.name} from ${twin.maker}, ${twin.price}, $less',
            depth: 0.98,
            child: Row(
              children: [
                PackPicture(key: _pack, product: twin, size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: large
                      ? Padding(padding: const EdgeInsets.only(bottom: 4), child: words)
                      : words,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: Gap.s),
        action,
      ],
    );
  }
}

/// As large as the stepper that takes its place afterwards.
class _SwapButton extends StatelessWidget {
  const _SwapButton({super.key, required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: QuantityStepper.sizeOf(small: true),
    child: Pressable(
      onTap: onTap,
      label: 'Swap for the one from $name',
      shape: const StadiumBorder(),
      child: Center(
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.primary),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.25,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Icon(Icons.swap_horiz_rounded, size: 19, color: context.pal.onPrimary),
                Text(
                  'Swap',
                  style: context.text.titleSmall!.copyWith(color: context.pal.onPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
