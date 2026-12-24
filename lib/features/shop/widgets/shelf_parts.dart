import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../glance.dart';
import '../shelf.dart';
import 'pack_flight.dart';

/// The picture of a product on a shelf. A copy of it flies to the basket when one is added,
/// and it travels to the product's own page when it is opened.
class PackPicture extends StatefulWidget {
  const PackPicture({
    super.key,
    required this.product,
    required this.size,
    this.percent = false,
    this.large = false,
  });

  final Product product;
  final double size;

  /// Whether to say on the picture how much is off.
  final bool percent;

  /// The one the others travel to, on the product's own page. It is a little alive.
  final bool large;

  @override
  State<PackPicture> createState() => PackPictureState();
}

class PackPictureState extends State<PackPicture> with SingleTickerProviderStateMixin {
  /// The picture each page was left by. The same product can stand in several rows of a
  /// page, and only one of them may travel.
  static final _leftBy = Expando<ValueNotifier<Object?>>();

  /// Dips as a pack leaves, and the next one moves up.
  late final _next = AnimationController.unbounded(vsync: this, value: 1);

  ValueNotifier<Object?> get _traveller =>
      _leftBy[ModalRoute.of(context) ?? context] ??= ValueNotifier(null);

  @override
  void dispose() {
    _next.dispose();
    super.dispose();
  }

  void open() {
    _traveller.value = this;
    context.push<void>(Paths.product(widget.product.id)).ignore();
  }

  /// Sends one to the basket.
  void toss() {
    PackFlight.launch(context, widget.product);
    if (Motion.reduced(context)) return;
    _next.animateWith(SpringSimulation(Motion.bouncy, 0.74, 1, 0, snapToEnd: true));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final pal = context.pal;
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        children: [
          AnimatedBuilder(
            animation: _next,
            builder: (context, tile) => Transform.scale(
              // The well stays and only gives a little. More would look like a button.
              scale: 1 - (1 - _next.value) * 0.16,
              child: tile,
            ),
            child: ValueListenableBuilder(
              valueListenable: _traveller,
              builder: (context, who, _) => MedicineTile(
                // The header of its page draws the badge, because this shrinks into the bar.
                product: widget.large ? p.copyWith(needsRx: false) : p,
                size: widget.size,
                hero: widget.large || who == this,
                alive: widget.large,
              ),
            ),
          ),
          if (widget.percent && p.inStock && p.offPercent > 0)
            Positioned(
              left: 8,
              bottom: 8,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Tag(
                  '${p.offPercent}% off',
                  color: p.offPercent >= kOfferPercent ? pal.accent : pal.surface,
                  ink: p.offPercent >= kOfferPercent ? pal.onAccent : pal.ink,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// What it costs, with the printed price struck through when that is more.
class PriceTag extends StatelessWidget {
  const PriceTag(this.product, {super.key, this.inline = false, this.percent = false});

  final Product product;

  /// Puts the printed price beside the price instead of under it.
  final bool inline;

  /// Adds how much is off, for places where the picture does not say it.
  final bool percent;

  static const double _size = 16;
  static const double _small = 13;

  static ({double line, double stacked}) heightOf(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    final line = text.scale(_size) * 1.25;
    return (line: line, stacked: line + text.scale(_small) * 1.25);
  }

  @override
  Widget build(BuildContext context) {
    final p = product, pal = context.pal;
    final cut = p.offPercent > 0;
    final price = Text('${p.price}', maxLines: 1, style: numberStyle(_size, color: pal.ink));
    final small = context.text.bodySmall!.copyWith(fontSize: _small, height: 1.25);
    final before = Text(
      '${p.mrp}',
      maxLines: 1,
      semanticsLabel: 'instead of ${p.mrp}',
      style: small.copyWith(decoration: TextDecoration.lineThrough, decorationColor: pal.muted),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [price, if (cut && inline) before],
          ),
          if (cut && !inline) before,
          if (cut && percent)
            Text(
              '${p.offPercent}% off',
              style: small.copyWith(color: pal.good, fontWeight: FontWeight.w700),
            ),
        ],
      ),
    );
  }
}

/// Puts a product into the basket. Every pack that is added is thrown there from [pack].
/// When there is none in the shop it offers to keep an eye on it instead.
class BasketStepper extends ConsumerWidget {
  const BasketStepper({
    super.key,
    required this.product,
    required this.pack,
    this.small = true,
    this.onAdded,
  });

  final Product product;
  final GlobalKey<PackPictureState> pack;
  final bool small;

  /// After every pack that went in.
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.read(cartProvider.notifier);
    final hold = ref.watch(holdProvider(product.id));
    if (hold.now == 0 && !product.inStock) return TellMe(product: product);
    return QuantityStepper(
      value: hold.now,
      max: hold.most,
      small: small,
      name: product.name,
      onChanged: (wanted) {
        if (cart.setQty(product, wanted) <= hold.now) return;
        ref.read(lastPacksProvider.notifier).touch(product.id);
        pack.currentState?.toss();
        onAdded?.call();
      },
      onFull: () => Toast.show(context, cart.whyNoMore(product)),
    );
  }
}

/// For what is out of stock: saves it, and the home page shows it first when it is back.
class TellMe extends ConsumerWidget {
  const TellMe({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final saved = ref.watch(isSavedProvider(product.id));
    final ink = saved ? pal.muted : pal.onSoft;
    return SizedBox.fromSize(
      size: QuantityStepper.sizeOf(small: true),
      child: Pressable(
        shape: const StadiumBorder(),
        label: saved
            ? '${product.name} is saved. Tap to stop watching it'
            : 'Tell me when ${product.name} is back',
        onTap: () => attempt(
          context,
          () => ref.read(apiProvider).toggleFavourite(product.id),
          done: saved ? null : 'Saved. Your home page shows it as soon as it is back.',
        ),
        child: Center(
          child: AnimatedContainer(
            duration: Motion.quick,
            height: 40,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: saved ? pal.sunken : pal.soft,
            ),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Swap(
                child: Row(
                  key: ValueKey(saved),
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Icon(
                      saved ? Icons.check_rounded : Icons.notifications_none_rounded,
                      size: 18,
                      color: ink,
                    ),
                    Text(
                      saved ? 'Saved' : 'Tell me',
                      style: context.text.titleSmall!.copyWith(color: ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
