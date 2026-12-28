// The parts that every card, row and page of a product is made of: its picture, its price and the
// button that puts it into the basket.

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/shelf.dart';
import '../glance.dart';
import 'pack_flight.dart';

/// The picture of a product on a shelf. A copy of it flies to the basket when one is added,
/// and it travels to the product's own page when it is opened.
class PackPicture extends StatefulWidget {
  const PackPicture({
    super.key,
    required this.product,
    required this.size,
    this.large = false,
    this.plain = false,
  });

  final Product product;
  final double size;

  /// The one the others travel to, on the product's own page. It is a little alive.
  final bool large;

  /// Leaves out the badge, for where the picture is too small to read it.
  final bool plain;

  @override
  State<PackPicture> createState() => PackPictureState();
}

/// What a card does with its picture, through a [GlobalKey]: [open] the page of the product, or
/// [toss] a pack into the basket.
class PackPictureState extends State<PackPicture> with SingleTickerProviderStateMixin {
  /// Dips as a pack leaves, and the next one moves up.
  late final _next = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void dispose() {
    _next.dispose();
    super.dispose();
  }

  /// Opens the page of the product, and the picture travels there.
  void open() {
    Animation<double> cover = kAlwaysDismissedAnimation;
    // Pops nothing, only looks at the page on top. In a tab that is the one around the tabs.
    Navigator.of(context, rootNavigator: true).popUntil((page) {
      if (page is TransitionRoute) cover = page.secondaryAnimation ?? cover;
      return true;
    });
    _tripOf(context).value = (pack: this, cover: cover);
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
    return AnimatedBuilder(
      animation: _next,
      builder: (context, tile) => Transform.scale(
        // The well stays and only gives a little. More would look like a button.
        scale: 1 - (1 - _next.value) * 0.16,
        child: tile,
      ),
      child: ValueListenableBuilder(
        valueListenable: _tripOf(context),
        builder: (context, trip, _) => MedicineTile(
          product: widget.plain ? p.copyWith(needsRx: false, fromYears: () => null) : p,
          size: widget.size,
          hero: widget.large || trip?.pack == this,
          alive: widget.large,
        ),
      ),
    );
  }
}

/// The picture a page was left by, and how far the page that covers it has come.
typedef _Trip = ({PackPictureState pack, Animation<double> cover});

/// One for each page. The same product can stand in several rows of it, and only one of
/// them may travel.
final _trips = Expando<ValueNotifier<_Trip?>>();

ValueNotifier<_Trip?> _tripOf(BuildContext context) =>
    _trips[ModalRoute.of(context) ?? context] ??= ValueNotifier(null);

/// Something that lies on a [PackPicture] and does not travel with it, such as a heart. It
/// goes when the picture leaves and comes back once that has landed. Otherwise the landing
/// picture would cover it for a moment and then let it pop out again.
class StaysHere extends StatelessWidget {
  const StaysHere({super.key, required this.on, required this.child});

  final GlobalKey<PackPictureState> on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Nothing travels when less movement is asked for.
    if (Motion.reduced(context)) return child;
    return ValueListenableBuilder(
      valueListenable: _tripOf(context),
      builder: (context, trip, child) {
        final mine = trip != null && trip.pack == on.currentState;
        final cover = mine ? trip.cover : kAlwaysDismissedAnimation;
        return AnimatedBuilder(
          animation: cover,
          builder: (context, child) => AnimatedOpacity(
            opacity: cover.isDismissed ? 1 : 0,
            duration: Motion.quick,
            child: child,
          ),
          child: child,
        );
      },
      child: child,
    );
  }
}

/// What it costs, with the printed price struck through when that is more. A medicine on
/// prescription is no offer: there the printed price is a fact beside the other.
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
    final cut = p.offPercent > 0, offer = mayPraise(p);
    final price = Text('${p.price}', maxLines: 1, style: numberStyle(_size, color: pal.ink));
    final small = context.text.bodySmall!.copyWith(fontSize: _small, height: 1.25);
    final before = offer
        ? Text(
            '${p.mrp}',
            maxLines: 1,
            semanticsLabel: 'instead of ${p.mrp}',
            style: small.copyWith(
              decoration: TextDecoration.lineThrough,
              decorationColor: pal.muted,
            ),
          )
        : Text('MRP ${p.mrp}', maxLines: 1, style: small);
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
          if (cut && percent && offer)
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
/// When there is none in the shop it offers to keep an eye on it instead, and what no rider may
/// carry it leaves to the counter.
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
    if (product.schedule.counterOnly && hold.now == 0) return _AtTheShop(product);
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

/// Stands where the button would be on what is only handed over in the shop. A tap says why.
class _AtTheShop extends StatelessWidget {
  const _AtTheShop(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) => _InsteadOfAdd(
    words: 'In the shop',
    label: 'Only in the shop',
    ink: context.pal.muted,
    color: context.pal.sunken,
    onTap: () => Toast.show(context, product.limitBeside(const [])),
  );
}

/// For what is out of stock: saves it, and the home page shows it first when it is back.
class TellMe extends ConsumerWidget {
  const TellMe({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final saved = ref.watch(isSavedProvider(product.id));
    return _InsteadOfAdd(
      icon: saved ? Icons.check_rounded : Icons.notifications_none_rounded,
      words: saved ? 'Saved' : 'Tell me',
      label: saved
          ? '${product.name} is saved. Tap to stop watching it'
          : 'Tell me when ${product.name} is back',
      ink: saved ? pal.muted : pal.onSoft,
      color: saved ? pal.sunken : pal.soft,
      onTap: () => attempt(
        context,
        () => ref.read(apiProvider).toggleFavourite(product.id),
        done: saved ? null : 'Saved. Your home page shows it as soon as it is back.',
      ),
    );
  }
}

/// As large as the closed stepper whose place it takes.
class _InsteadOfAdd extends StatelessWidget {
  const _InsteadOfAdd({
    this.icon,
    required this.words,
    required this.label,
    required this.ink,
    required this.color,
    required this.onTap,
  });

  final IconData? icon;
  final String words;
  final String label;
  final Color ink, color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: QuantityStepper.sizeOf(small: true),
    child: Pressable(
      shape: const StadiumBorder(),
      label: label,
      onTap: onTap,
      child: Center(
        child: AnimatedContainer(
          duration: Motion.quick,
          height: 40,
          alignment: Alignment.center,
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.25,
            child: Swap(
              child: Padding(
                key: ValueKey(words),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      if (icon != null) Icon(icon, size: 18, color: ink),
                      Text(words, style: context.text.titleSmall!.copyWith(color: ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
