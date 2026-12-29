import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/ask.dart' show askPharmacist;
import '../common/pack_photo.dart';
import '../common/shelf.dart';
import 'widgets/heart.dart';
import 'widgets/picture_header.dart';
import 'widgets/product_facts.dart';
import 'widgets/reviews.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shelf_parts.dart';
import 'widgets/shop_frame.dart';
import 'widgets/tilt.dart';
import 'widgets/twins.dart';

/// Everything about one product: the pack itself, what it costs, the same medicine for less, and
/// what it is for.
class ProductScreen extends ConsumerStatefulWidget {
  const ProductScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends ConsumerState<ProductScreen> {
  final _pack = GlobalKey<PackPictureState>();
  final _reviews = GlobalKey();

  void _toReviews() {
    if (_reviews.currentContext case final reviews?) {
      Scrollable.ensureVisible(
        reviews,
        alignment: 0.2,
        duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
        curve: Motion.travel,
      ).ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.row(Col.products, widget.id);
    if (p == null || !p.active) return const _Gone();
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final twins = ref.watch(twinsProvider(p.id));
    final alike = [
      ...arrange(
        ref.watch(inCategoryProvider(p.categoryId)),
        only: const {ShelfFilter.inStock, ShelfFilter.noRx},
        by: ShelfSort.popular,
      ).where((other) => other.id != p.id && !twins.contains(other)),
    ];
    Widget section(Widget child, {double top = 0}) => SliverToBoxAdapter(
      child: Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: child),
    );
    return ShopFrame(
      dockHeight: _Dock.heightOf(context),
      dock: _Dock(p, pack: _pack),
      child: Scaffold(
        backgroundColor: context.pal.bg,
        body: Builder(
          builder: (context) => CustomScrollView(
            slivers: [
              _Header(p, pack: _pack),
              section(
                Arrive(child: _Title(p, onRating: _toReviews)),
                top: Gap.l,
              ),
              section(
                Arrive(
                  index: 1,
                  child: Column(
                    children: [
                      RxNote(product: p),
                      SafetyPanel(product: p),
                    ],
                  ),
                ),
              ),
              section(Arrive(index: 2, child: Twins(product: p))),
              section(Arrive(index: 3, child: Facts(product: p))),
              section(_Ask(p), top: Gap.m),
              if (p.mayPromote)
                section(
                  KeyedSubtree(
                    key: _reviews,
                    child: Reviews(product: p),
                  ),
                ),
              if (alike.isNotEmpty) ...[
                section(
                  SectionTitle(
                    'Similar products',
                    action: 'See all',
                    onAction: () => context.push<void>(Paths.category(p.categoryId)).ignore(),
                  ),
                  top: Gap.l,
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: Gap.xs, bottom: Gap.l),
                    child: ShelfRow(products: alike.take(10).toList()),
                  ),
                ),
              ],
              SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The pack in the colours of its shelf. It can be tilted, and shrinks into the bar. A photo
/// from the pharmacy stands beside it.
class _Header extends StatelessWidget {
  const _Header(this.product, {required this.pack});

  final Product product;
  final GlobalKey<PackPictureState> pack;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final screen = MediaQuery.sizeOf(context);
    final size = screen.height < 700
        ? 176.0
        : screen.width >= 600
        ? 268.0
        : 228.0;
    return PictureHeader(
      // Out of stock it stands on the page as a framed picture with a ribbon over it.
      color: product.inStock ? MedicineTile.wellOf(product, pal.brightness) : pal.bg,
      title: product.name,
      room: size - 28,
      rest: Rect.fromLTWH((screen.width - size) / 2, -36, size, size),
      picture: Tilt(
        child: PackPicture(key: pack, product: product, size: size, large: true),
      ),
      words: switch (product.photo) {
        final photo? => Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.only(bottom: Gap.m),
            child: PackPhoto(photo),
          ),
        ),
        null => null,
      },
      actions: [HeartButton(product: product)],
    );
  }
}

/// What it is, what others think of it, and what it costs.
class _Title extends StatelessWidget {
  const _Title(this.product, {required this.onRating});

  final Product product;
  final VoidCallback onRating;

  @override
  Widget build(BuildContext context) {
    final p = product, pal = context.pal;
    final cut = p.offPercent > 0, offer = p.mayPromote;
    final quiet = context.text.bodyMedium!.copyWith(color: pal.muted);
    final rated = p.ratingCount > 0 && offer;
    // On prescription, the doctor has thought of it.
    final years = p.needsRx ? null : p.fromYears;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(p.maker, style: quiet),
        LayoutBuilder(
          builder: (context, box) => Semantics(
            header: true,
            child: Text(
              p.name,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textScaler: wholeWords(
                context,
                p.name,
                style: context.text.headlineLarge!,
                room: box.maxWidth,
                most: 2,
              ),
              style: context.text.headlineLarge,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(p.pack, style: quiet),
        if (rated || years != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: Gap.s,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (rated) _Rating(p, onTap: onRating),
                if (years != null)
                  _Badge(
                    icon: Icons.face_rounded,
                    child: Text('Age $years+', style: context.text.titleSmall),
                  ),
              ],
            ),
          )
        else
          const SizedBox(height: Gap.s),
        const SizedBox(height: Gap.xs),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Text('${p.price}', style: numberStyle(30, color: pal.ink)),
            if (cut)
              Text(
                offer ? '${p.mrp}' : 'MRP ${p.mrp}',
                semanticsLabel: offer ? 'instead of ${p.mrp}' : null,
                style: context.text.bodyLarge!.copyWith(
                  color: pal.muted,
                  decoration: offer ? TextDecoration.lineThrough : null,
                  decorationColor: pal.muted,
                ),
              ),
            if (cut && offer) Tag('${p.offPercent}% off', color: pal.accent, ink: pal.onAccent),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          switch (_each(p)) {
            final each? => '$each, incl. of all taxes',
            null => 'Incl. of all taxes',
          },
          style: context.text.bodySmall,
        ),
      ],
    );
  }

  /// "₹1.92 per tablet", which makes strips of different sizes easy to compare.
  static String? _each(Product p) {
    final word = switch (p.form) {
      DosageForm.tablet => 'tablet',
      DosageForm.capsule => 'capsule',
      _ => null,
    };
    final units = unitsIn(p);
    if (word == null || units == null || units < 2) return null;
    return '${Money((p.price.minor / units).round())} per $word';
  }
}

/// The average of the stars, on a capsule that leads to the reviews.
class _Rating extends StatelessWidget {
  const _Rating(this.product, {required this.onTap});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stars = product.rating.toStringAsFixed(1).replaceFirst('.0', '');
    return Pressable(
      onTap: onTap,
      label: '$stars out of 5 stars, ${count(product.ratingCount, 'rating')}',
      hint: 'Go to the reviews',
      shape: const StadiumBorder(),
      child: _Badge(
        icon: Icons.star_rounded,
        child: Text.rich(
          TextSpan(
            text: stars,
            children: [
              TextSpan(text: '  (${product.ratingCount})', style: context.text.bodySmall),
            ],
          ),
          style: context.text.titleSmall,
        ),
      ),
    );
  }
}

/// A small fact on a white capsule. It is 34 high to the eye and 48 to the finger.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.child});

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: DecoratedBox(
        decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.surface),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(icon, size: 19, color: context.pal.primaryText),
              child,
            ],
          ),
        ),
      ),
    ),
  );
}

/// Always in reach: how many, and what that comes to.
class _Dock extends ConsumerWidget {
  const _Dock(this.product, {required this.pack});

  final Product product;
  final GlobalKey<PackPictureState> pack;

  static const double _price = 23, _note = 13.5;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

  static double heightOf(BuildContext context) =>
      math.max(50, _scaler(context).scale(_price) * 1.25 + _scaler(context).scale(_note) * 1.3);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product, pal = context.pal;
    final qty = ref.watch(holdProvider(p.id)).now;
    final scarce = p.inStock && p.stock <= 5;
    final (words, tone) = p.schedule.counterOnly
        ? ('Store only', pal.muted)
        : !p.inStock
        ? ('Out of stock', pal.warn)
        : scarce
        ? ('Only ${p.stock} left', pal.warn)
        : qty > 1
        ? ('$qty × ${p.price}', pal.muted)
        : (p.pack, pal.muted);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: _scaler(context)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RollingMoney(
                  value: p.price * math.max(1, qty),
                  style: numberStyle(_price, color: pal.ink),
                ),
                Swap(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    key: ValueKey(words),
                    fit: BoxFit.scaleDown,
                    child: Text(
                      words,
                      maxLines: 1,
                      style: context.text.bodySmall!.copyWith(
                        fontSize: _note,
                        height: 1.3,
                        color: tone,
                        fontWeight: tone == pal.muted ? null : FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          BasketStepper(product: p, pack: pack, place: AddPlace.page),
        ],
      ),
    );
  }
}

/// Below the facts: the way to somebody who knows more, and that the facts are general information
/// and no medical advice.
class _Ask extends ConsumerWidget {
  const _Ask(this.product);

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      PanelGroup(
        children: [
          PanelRow(
            title: 'Ask the pharmacist',
            icon: Icons.chat_bubble_rounded,
            onTap: () => askPharmacist(
              context,
              ref,
              subject: product.name,
              text: 'I have a question about ${product.name} (${product.maker}). ',
              productId: product.id,
            ).ignore(),
          ),
        ],
      ),
      const SizedBox(height: Gap.m),
      Text(
        // A narrow page breaks it at the comma.
        'General information, not\u00a0medical\u00a0advice.',
        textAlign: TextAlign.center,
        style: context.text.bodySmall,
      ),
    ],
  );
}

class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => AppPage(
    children: [
      EmptyState(
        art: const Spot(SpotKind.stock),
        title: 'Product not\u00a0available',
        body: 'Another maker may have it.',
        action: 'Search products',
        onAction: () => context.pushReplacement(Paths.search),
      ),
    ],
  );
}
