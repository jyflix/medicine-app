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
          SectionTitle(product.inStock ? 'Cheaper alternatives' : 'Alternatives in stock'),
          const SizedBox(height: 2),
          Text(
            product.needsRx
                ? 'The pharmacist confirms the change'
                : 'Same medicine, another maker',
            style: context.text.bodySmall,
          ),
          const SizedBox(height: Gap.m),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (final (i, twin) in twins.indexed) ...[
                  if (i > 0) const Divider(),
                  Padding(
                    key: ValueKey(twin.id),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: _Twin(twin, insteadOf: product),
                  ),
                ],
              ],
            ),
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
        ? 'Same price'
        : saved.isNegative
        ? 'You pay ${-saved} more'
        : 'You pay $saved less';
    Toast.show(
      context,
      got < wanted ? 'Swapped. Only $got in stock' : 'Swapped. $pay',
      action: 'Undo',
      onAction: () => cart.change((_) => before),
    );
  }

  static const double _tile = 72, _gap = 14, _foot = 48;

  @override
  Widget build(BuildContext context) {
    final twin = widget.twin, old = widget.insteadOf, pal = context.pal;
    final (mine, others) = (
      ref.watch(holdProvider(old.id)).now,
      ref.watch(holdProvider(twin.id)).now,
    );
    final beside = _beside(twin, old);
    final words = [
      twin.maker,
      if (unitsIn(twin) != unitsIn(old)) twin.pack,
    ].join('\n');
    return Stack(
      children: [
        Pressable(
          onTap: () => _pack.currentState?.open(),
          label: '${twin.name} from ${twin.maker}, ${twin.price}, $beside',
          depth: 0.98,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PackPicture(key: _pack, product: twin, size: _tile),
              const SizedBox(width: _gap),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: _foot + 4),
                  child: Text(words, style: context.text.titleSmall),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: _tile + _gap,
          right: 0,
          bottom: 0,
          height: _foot,
          child: PriceRow(
            price: _Price(
              twin.price,
              beside: beside,
              tone: priceBeside(twin, old) < 1 ? pal.good : pal.muted,
            ),
            action: Swap(
              alignment: Alignment.centerRight,
              child: mine > 0 && others == 0
                  ? _SwapButton(key: const ValueKey('swap'), name: twin.maker, onTap: _swap)
                  : BasketStepper(key: const ValueKey('add'), product: twin, pack: _pack),
            ),
          ),
        ),
      ],
    );
  }

  /// "₹7.30 less", or "12% less per unit" when there is more or less in the pack.
  static String _beside(Product twin, Product old) {
    final gap = 1 - priceBeside(twin, old);
    if (gap.abs() < 0.005) return 'same price';
    final way = gap > 0 ? 'less' : 'more';
    return unitsIn(twin) == unitsIn(old)
        ? '${Money((twin.price - old.price).minor.abs())} $way'
        : '${(gap.abs() * 100).round()}% $way per unit';
  }
}

/// What it costs, and under that how much less that is.
class _Price extends StatelessWidget {
  const _Price(this.price, {required this.beside, required this.tone});

  final Money price;
  final String beside;
  final Color tone;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$price', style: numberStyle(16, color: context.pal.ink).copyWith(height: 1.25)),
        Text(
          beside,
          style: context.text.labelMedium!.copyWith(color: tone, height: 1.25),
        ),
      ],
    ),
  );
}

/// As large as the stepper that takes its place afterwards.
class _SwapButton extends StatelessWidget {
  const _SwapButton({super.key, required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: QuantityStepper.sizeOf(small: true, round: true),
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
