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
import '../../common/layout.dart' show lineWidth;
import '../../common/shelf.dart';
import '../glance.dart';
import 'pack_flight.dart';

/// The picture of a product on a shelf. A copy of it flies to the basket when one is added,
/// and it travels to the product's own page when it is opened.
class PackPicture extends StatefulWidget {
  const PackPicture({super.key, required this.product, required this.size, this.large = false});

  final Product product;
  final double size;

  /// The one the others travel to, on the product's own page. It is a little alive, and it has no
  /// badge, as the page says the same in words.
  final bool large;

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
          product: widget.large ? p.copyWith(needsRx: false, fromYears: () => null) : p,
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

/// The reader's text size for the [name] of a product. Where that is only a little too long for a
/// line of [room] pixels, its letters give way, down to [least] of their size, rather than leaving
/// "650" alone on a second line. They never grow beyond [most].
TextScaler nameScaler(
  BuildContext context,
  String name, {
  required TextStyle style,
  required double room,
  double least = 0.86,
  double most = 2,
}) {
  final whole = wholeWords(context, name, style: style, room: room, most: most);
  // The space between the letters stays as it is.
  final gaps = (style.letterSpacing ?? 0) * name.length;
  final wide = lineWidth(name, style, whole) - gaps, place = room - 0.5 - gaps;
  if (wide <= place || wide * least > place) return whole;
  final size = style.fontSize!;
  return TextScaler.linear(whole.scale(size) / size * place / wide);
}

/// What it costs, and under it the printed price, struck through, when that is more. A medicine on
/// prescription is no offer: there the printed price is only a fact.
class PriceTag extends StatelessWidget {
  const PriceTag(this.product, {super.key, this.percent = false});

  final Product product;

  /// Adds how much is off, for places where the picture does not say it.
  final bool percent;

  static const double _size = 16;
  static const double _small = 13;
  static const double _line = 1.25;

  /// How high it is with the printed price under the price.
  static double heightOf(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return (text.scale(_size) + text.scale(_small)) * _line;
  }

  @override
  Widget build(BuildContext context) {
    final p = product, pal = context.pal;
    final cut = p.offPercent > 0, offer = p.mayPromote;
    final small = context.text.bodySmall!.copyWith(fontSize: _small, height: _line);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${p.price}',
            maxLines: 1,
            style: numberStyle(_size, color: pal.ink).copyWith(height: _line),
          ),
          if (cut)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                offer
                    ? Text(
                        '${p.mrp}',
                        maxLines: 1,
                        semanticsLabel: 'instead of ${p.mrp}',
                        style: small.copyWith(
                          decoration: TextDecoration.lineThrough,
                          decorationColor: pal.muted,
                        ),
                      )
                    : Text('MRP ${p.mrp}', maxLines: 1, style: small),
                if (offer && percent)
                  Text(
                    '${p.offPercent}% off',
                    maxLines: 1,
                    style: small.copyWith(color: pal.good, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The price on the left and the button on the right, at the foot of a card or a row. It lies over
/// that, so that a tap on the button never opens the page. The price makes room as the button
/// opens, and a screen reader hears it with the name of the product.
class PriceRow extends StatelessWidget {
  const PriceRow({super.key, required this.price, required this.action, this.gap = 6});

  final Widget price, action;

  /// Between the two. On a card every pixel counts for the price.
  final double gap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Align(alignment: Alignment.centerLeft, child: price),
          ),
        ),
      ),
      SizedBox(width: gap),
      action,
    ],
  );
}

/// Where the button of a product stands, and with that how much room it has.
enum AddPlace {
  /// On a narrow card, beside the price. A symbol has to do.
  card,

  /// In a row. Only a plus until there is something to count, and words for anything else.
  row,

  /// The main button of a page.
  page,
}

/// Puts a product into the basket. Every pack that is added is thrown there from [pack].
/// When there is none in the shop it offers to keep an eye on it instead, and what no rider may
/// carry it leaves to the counter.
class BasketStepper extends ConsumerWidget {
  const BasketStepper({
    super.key,
    required this.product,
    required this.pack,
    this.place = AddPlace.row,
    this.onAdded,
  });

  final Product product;
  final GlobalKey<PackPictureState> pack;
  final AddPlace place;

  /// After every pack that went in.
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.read(cartProvider.notifier);
    final hold = ref.watch(holdProvider(product.id));
    if (hold.now == 0 && product.schedule.counterOnly) {
      // A card says it on its picture.
      return place == AddPlace.card ? const SizedBox.shrink() : _AtTheShop(product, place);
    }
    if (hold.now == 0 && !product.inStock) return TellMe(product: product, place: place);
    final small = place != AddPlace.page;
    return QuantityStepper(
      value: hold.now,
      max: hold.most,
      small: small,
      round: small,
      prominent: true,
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
  const _AtTheShop(this.product, this.place);

  final Product product;
  final AddPlace place;

  @override
  Widget build(BuildContext context) => _InsteadOfAdd(
    words: 'Store only',
    label: 'Only sold in the store',
    place: place,
    ink: context.pal.muted,
    color: context.pal.sunken,
    onTap: () => Toast.show(context, product.limitBeside(const [])),
  );
}

/// For what is out of stock: saves it, and the home page shows it first when it is back.
class TellMe extends ConsumerWidget {
  const TellMe({super.key, required this.product, this.place = AddPlace.row});

  final Product product;
  final AddPlace place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final saved = ref.watch(isSavedProvider(product.id));
    return _InsteadOfAdd(
      // In a row the words need the room beside the price.
      icon: saved
          ? Icons.check_rounded
          : place == AddPlace.row
          ? null
          : Icons.notifications_active_rounded,
      words: saved ? 'Saved' : 'Notify me',
      label: saved
          ? '${product.name} is saved. Tap to remove it'
          : 'Notify me when ${product.name} is back in stock',
      place: place,
      ink: saved ? pal.muted : pal.onSoft,
      color: saved ? pal.sunken : pal.soft,
      onTap: () => attempt(
        context,
        () => ref.read(apiProvider).toggleFavourite(product.id),
        done: saved ? null : 'Saved. You will see it on the home page when it is back',
      ),
    );
  }
}

/// Takes the place of the stepper and has its height: on a card a circle with the [icon], in a row a
/// capsule around the [words], and on a page one at least as wide as the stepper.
class _InsteadOfAdd extends StatelessWidget {
  const _InsteadOfAdd({
    this.icon,
    required this.words,
    required this.label,
    required this.place,
    required this.ink,
    required this.color,
    required this.onTap,
  });

  final IconData? icon;
  final String words;
  final String label;
  final AddPlace place;
  final Color ink, color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final small = place != AddPlace.page, circle = place == AddPlace.card;
    final box = QuantityStepper.sizeOf(small: small, round: small);
    return SizedBox(
      height: box.height,
      width: circle ? box.height : null,
      child: Pressable(
        shape: circle ? const CircleBorder() : const StadiumBorder(),
        label: label,
        onTap: onTap,
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: Motion.quick,
            height: small ? 40 : box.height,
            width: circle ? 40 : null,
            constraints: circle ? null : BoxConstraints(minWidth: box.width),
            padding: circle ? null : EdgeInsets.symmetric(horizontal: small ? 12 : 16),
            decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Center(
                widthFactor: 1,
                child: Swap(
                  child: Row(
                    key: ValueKey(words),
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      if (icon != null) Icon(icon, size: circle ? 20 : 18, color: ink),
                      if (!circle)
                        Text(words, style: context.text.titleSmall!.copyWith(color: ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
