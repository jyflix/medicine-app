import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../common/shelf.dart';
import '../glance.dart';
import 'shelf_parts.dart';

/// The same medicine from other makers for less, with one tap to take it instead. Takes no
/// room when there is none.
class Twins extends ConsumerWidget {
  const Twins({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final twins = ref.watch(twinsProvider(product.id));
    if (twins.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Same medicine, ${product.inStock ? 'better price' : 'in stock'}'),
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
      ),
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
    final saved = old.price * wanted - twin.price * got;
    final pay = saved.isZero
        ? 'The price is the same'
        : saved.isNegative
        ? 'You pay ${-saved} more'
        : 'You pay $saved less';
    Toast.show(
      context,
      got < wanted
          ? 'Swapped. There are only $got of these'
          : old.needsRx
          ? 'Swapped. $pay. The pharmacist checks it against your prescription'
          : 'Swapped. $pay',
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
    final cheaper = priceBeside(twin, old) < 1;
    final beside = _beside(twin, old);
    final action = Swap(
      child: mine > 0 && others == 0
          ? _SwapButton(key: const ValueKey('swap'), name: twin.maker, onTap: _swap)
          : BasketStepper(key: const ValueKey('add'), product: twin, pack: _pack),
    );
    const tile = 64.0, gap = 14.0;
    // With large words the button gets a line of its own under them.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    return LayoutBuilder(
      builder: (context, box) {
        final aside = QuantityStepper.sizeOf(small: true).width + Gap.s;
        final about = Pressable(
          onTap: () => _pack.currentState?.open(),
          label: '${twin.name} from ${twin.maker}, ${twin.price}, $beside',
          depth: 0.98,
          child: Row(
            crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              PackPicture(key: _pack, product: twin, size: tile),
              const SizedBox(width: gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      twin.maker,
                      style: context.text.titleMedium,
                      textScaler: wholeWords(
                        context,
                        twin.maker,
                        style: context.text.titleMedium!,
                        room: box.maxWidth - tile - gap - (large ? 0 : aside),
                        most: 2,
                      ),
                    ),
                    if (unitsIn(twin) != unitsIn(old))
                      Text(twin.pack, style: context.text.bodySmall),
                    const SizedBox(height: 1),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${twin.price}',
                            style: numberStyle(16, color: pal.ink),
                          ),
                          TextSpan(
                            text: '  $beside',
                            style: context.text.bodySmall!.copyWith(
                              color: cheaper ? pal.good : pal.muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (large) const SizedBox(height: 54),
                  ],
                ),
              ),
            ],
          ),
        );
        return large
            ? Stack(
                children: [
                  about,
                  Positioned(left: tile + gap, bottom: 0, child: action),
                ],
              )
            : Row(
                children: [
                  Expanded(child: about),
                  const SizedBox(width: Gap.s),
                  action,
                ],
              );
      },
    );
  }

  /// "₹7.30 less", or "12% less for the same amount" when there is more or less in the pack.
  static String _beside(Product twin, Product old) {
    final gap = 1 - priceBeside(twin, old);
    if (gap.abs() < 0.005) return 'same price';
    final way = gap > 0 ? 'less' : 'more';
    return unitsIn(twin) == unitsIn(old)
        ? '${Money((twin.price - old.price).minor.abs())} $way'
        : '${(gap.abs() * 100).round()}% $way for the same amount';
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
