import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/due_doses.dart';
import '../common/promo_pager.dart';
import '../common/shelf.dart';
import 'category_screen.dart' show popularShelf;
import 'kept.dart';
import 'widgets/home_header.dart';
import 'widgets/live_order.dart';
import 'widgets/needs.dart';
import 'widgets/quick_card.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// The customer's front door: what is on its way and what is due, what they buy again and
/// again, and the shelves.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Whoever has bought before most likely wants the same again. For somebody new, that
    // others buy a thing says something.
    final regular = ref.watch(buyAgainProvider.select((all) => all.isNotEmpty));
    final running = ref.watch(openOrdersProvider.select((all) => all.isNotEmpty));
    final sections = <Widget>[
      const DueDoses(),
      const _BackInStock(),
      if (regular) const _BuyAgain(),
      const _PrescriptionCard(),
      const PromoPager(),
      const _Inset(top: _Inset.titled, child: ShopByNeed()),
      const _Deals(),
    ];
    return ShopPage(
      header: (context) => const HomeHeader(),
      slivers: [
        SliverToBoxAdapter(
          child: HomeHeaderEnd(
            reaches: running,
            child: const Arrive(child: LiveOrders()),
          ),
        ),
        for (final (i, section) in sections.indexed)
          SliverToBoxAdapter(
            child: i < 6 ? Arrive(index: i + 1, child: section) : section,
          ),
        if (!regular) ...[
          SliverToBoxAdapter(
            child: _Inset(
              top: _Inset.titled,
              child: SectionTitle(
                'Popular',
                action: 'See all',
                onAction: () => context.push<void>(Paths.category(popularShelf.id)).ignore(),
              ),
            ),
          ),
          PageSliver(
            top: Gap.m,
            child: Consumer(
              builder: (context, ref, _) =>
                  ShelfGrid(products: ref.watch(popularProvider), least: 6),
            ),
          ),
        ],
      ],
    );
  }
}

/// Page margins, and the space above a section. Sections that have nothing to show take up
/// no room at all, so each brings its own.
class _Inset extends StatelessWidget {
  const _Inset({this.top = 0, required this.child});

  static const double section = 26;

  /// The same above a [SectionTitle], which brings a part of it.
  static const double titled = section - Gap.s;

  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: child);
  }
}

/// Saved things that had run out and can be bought again.
class _BackInStock extends ConsumerWidget {
  const _BackInStock();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final back = ref.watch(backInStockProvider);
    return Unfold(
      child: back.isEmpty
          ? null
          : _Shelf(
              key: const ValueKey('back'),
              title: SectionTitle(
                'Back in stock',
                action: 'Hide',
                onAction: () {
                  for (final p in back) {
                    ref.read(waitingProvider.notifier).seen(p.id);
                  }
                },
              ),
              shelf: QuickShelf(products: back),
            ),
    );
  }
}

/// What this person buys, one tap away.
class _BuyAgain extends ConsumerWidget {
  const _BuyAgain();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Shelf(
    title: const SectionTitle('Buy again'),
    shelf: QuickShelf(products: [for (final b in ref.watch(buyAgainProvider).take(20)) b.product]),
  );
}

/// The strongest price cuts of the day.
class _Deals extends ConsumerWidget {
  const _Deals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(goodPricesProvider);
    if (products.isEmpty) return const SizedBox.shrink();
    return _Shelf(
      title: SectionTitle(
        "Today's deals",
        action: 'See all',
        onAction: () => context.push<void>(Paths.offers).ignore(),
      ),
      shelf: ShelfRow(products: products.take(10).toList()),
    );
  }
}

/// A heading within the margins of the page, and below it products that run off both edges.
class _Shelf extends StatelessWidget {
  const _Shelf({super.key, required this.title, required this.shelf});

  final SectionTitle title;
  final Widget shelf;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _Inset(top: _Inset.titled, child: title),
      SizedBox(height: title.action == null ? Gap.m : Gap.xs),
      shelf,
    ],
  );
}

/// The quickest way through a long list from the doctor.
class _PrescriptionCard extends StatelessWidget {
  const _PrescriptionCard();

  static const double _art = 112;

  @override
  Widget build(BuildContext context) {
    void open() => context.push<void>(Paths.newPrescription).ignore();
    // Very large letters need the whole card.
    final pictured = context.roomy;
    // Read aloud as the name of the whole card, and once is enough.
    final title = ExcludeSemantics(
      child: Text('Upload prescription', style: context.text.titleLarge),
    );
    return _Inset(
      top: _Inset.section,
      child: Panel(
        onTap: open,
        nested: true,
        label: 'Upload prescription',
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
        child: Stack(
          children: [
            if (pictured)
              const Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Spot(SpotKind.prescription, size: _art),
                ),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (pictured)
                  Padding(
                    // The corner of the picture is empty, so a large title may reach into it.
                    padding: const EdgeInsets.only(right: _art * 0.84),
                    child: FittedBox(fit: BoxFit.scaleDown, child: title),
                  )
                else
                  title,
                const SizedBox(height: 2),
                Padding(
                  padding: EdgeInsets.only(right: pictured ? _art : 0),
                  child: Text('We fill your basket', style: context.text.bodySmall),
                ),
                const SizedBox(height: Gap.m),
                CapsuleButton(
                  label: 'Upload',
                  icon: Icons.photo_camera_rounded,
                  small: true,
                  expand: false,
                  onPressed: open,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
