import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/ask.dart';
import '../common/layout.dart';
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

/// Everything about one product: the pack itself, what it costs, what it is for, and the same
/// medicine for less.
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
    final alike = [
      ...arrange(
        ref.watch(inCategoryProvider(p.categoryId)),
        only: const {ShelfFilter.inStock, ShelfFilter.noRx},
        by: ShelfSort.popular,
      ).where((other) => other.id != p.id),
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
                    'Also in ${ref.row(Col.categories, p.categoryId)?.name ?? 'this category'}',
                    action: 'See all',
                    onAction: () => context.push<void>(Paths.category(p.categoryId)).ignore(),
                  ),
                  top: Gap.l,
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: ShelfRow(products: alike.take(10).toList()),
                  ),
                ),
              ],
              section(_Small(p), top: 28),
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
      picture: (inBar) => Tilt(
        child: PackPicture(key: pack, product: product, size: size, large: true, plain: inBar),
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

/// What it is and what it costs.
class _Title extends StatelessWidget {
  const _Title(this.product, {required this.onRating});

  final Product product;
  final VoidCallback onRating;

  @override
  Widget build(BuildContext context) {
    final p = product, pal = context.pal;
    final cut = p.offPercent > 0, offer = p.mayPromote;
    final each = _each(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        Text('${p.pack} by ${p.maker}', style: context.text.bodyMedium!.copyWith(color: pal.muted)),
        // On prescription, the doctor has thought of it.
        if (p.fromYears case final years? when !p.needsRx)
          Text(
            'For people from $years years',
            style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w600),
          ),
        if (p.form != DosageForm.device && p.salt.isNotEmpty) ...[
          const SizedBox(height: 6),
          WholeWords(
            child: Text.rich(
              TextSpan(
                text: p.form == DosageForm.care ? 'What is in it: ' : 'Active ingredients: ',
                children: [
                  TextSpan(
                    text: [
                      p.salt,
                      wholeFigures(p.strength),
                    ].where((part) => part.isNotEmpty).join(' '),
                    style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              style: context.text.bodyMedium!.copyWith(color: pal.muted),
            ),
          ),
        ],
        if (p.ratingCount > 0 && offer)
          Pressable(
            onTap: onRating,
            label:
                '${p.rating.toStringAsFixed(1).replaceFirst('.0', '')} out of 5 stars, '
                '${count(p.ratingCount, 'rating')}',
            hint: 'Go to the reviews',
            shape: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                heightFactor: 1,
                child: StarRating(value: p.rating, size: 17, count: p.ratingCount),
              ),
            ),
          )
        else
          const SizedBox(height: Gap.m),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Text('${p.price}', style: numberStyle(28, color: pal.ink)),
            if (cut && offer) ...[
              Text(
                '${p.mrp}',
                semanticsLabel: 'instead of ${p.mrp}',
                style: context.text.bodyLarge!.copyWith(
                  color: pal.muted,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: pal.muted,
                ),
              ),
              Tag('${p.offPercent}% off', color: pal.accent, ink: pal.onAccent),
            ],
          ],
        ),
        const SizedBox(height: 2),
        if (cut && !offer) Text('MRP ${p.mrp}, you pay ${p.price}', style: context.text.bodySmall),
        Text(
          each == null ? 'The price includes all taxes.' : '$each. All taxes are included.',
          style: context.text.bodySmall,
        ),
      ],
    );
  }

  /// "₹1.92 a tablet", which makes strips of different sizes easy to compare.
  static String? _each(Product p) {
    final word = switch (p.form) {
      DosageForm.tablet => 'tablet',
      DosageForm.capsule => 'capsule',
      _ => null,
    };
    final units = unitsIn(p);
    if (word == null || units == null || units < 2) return null;
    return '${Money((p.price.minor / units).round())} a $word';
  }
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
        ? ('Only in the shop', pal.muted)
        : !p.inStock
        ? ('Out of stock', pal.warn)
        : scarce
        ? ('Only ${p.stock} left', pal.warn)
        : qty > 1
        ? ('$qty at ${p.price} each', pal.muted)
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
          BasketStepper(product: p, pack: pack, small: false),
        ],
      ),
    );
  }
}

/// The end of the page: a way to ask the pharmacist, and that this is general information and no
/// medical advice.
class _Small extends ConsumerWidget {
  const _Small(this.product);

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      AskLine(
        'Ask the pharmacist about this',
        onTap: () => askPharmacist(
          context,
          ref,
          subject: product.name,
          text: 'I have a question about ${product.name} (${product.maker}). ',
          productId: product.id,
        ).ignore(),
      ),
      const SizedBox(height: Gap.s),
      Text(
        'General information, not medical advice. '
        'Ask your doctor or the pharmacist what is right for you.',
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
        title: 'We no longer sell this',
        body: 'Search for the ingredient to find the same medicine from another maker.',
        action: 'Search the shop',
        onAction: () => context.pushReplacement(Paths.search),
      ),
    ],
  );
}
