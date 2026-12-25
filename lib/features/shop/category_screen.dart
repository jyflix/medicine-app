import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/capsule_face.dart';
import '../common/shelf.dart';
import 'widgets/picture_header.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// The shelf that is on no wall: what most people buy, from all the others.
const popularShelf = Category(id: 'popular', name: 'Popular', art: 'capsule');

/// One shelf of the shop, in its own colour.
class CategoryScreen extends ConsumerStatefulWidget {
  const CategoryScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends ConsumerState<CategoryScreen> {
  ShelfSort _by = ShelfSort.popular;
  Set<ShelfFilter> _only = const {};

  Future<void> _sort() async {
    final by = await showAppSheet<ShelfSort>(
      context,
      title: 'Sort by',
      padding: EdgeInsets.zero,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final by in ShelfSort.values)
            PanelRow(
              title: by.label,
              trailing: Icon(
                by == _by ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: by == _by ? context.pal.primaryText : context.pal.muted,
                semanticLabel: by == _by ? 'Chosen' : null,
              ),
              onTap: () => Navigator.pop(context, by),
            ),
        ],
      ),
    );
    if (by != null && mounted) setState(() => _by = by);
  }

  @override
  Widget build(BuildContext context) {
    final popular = widget.id == popularShelf.id;
    final category = popular ? popularShelf : ref.row(Col.categories, widget.id);
    if (category == null) {
      return AppPage(
        children: [
          EmptyState(
            title: 'This shelf is no longer here',
            body: 'Its products may have moved to another one.',
            action: 'Search the shop',
            onAction: () => context.pushReplacement(Paths.search),
          ),
        ],
      );
    }
    final all = ref.watch(popular ? popularProvider : inCategoryProvider(widget.id));
    // A filter that every product or none of them passes is no choice at all.
    final filters = [
      for (final f in ShelfFilter.values)
        if (all.any(f.fits) && !all.every(f.fits)) f,
    ];
    final shown = arrange(all, only: _only, by: _by);
    return ShopPage(
      header: (context) => _Header(category, size: all.length),
      slivers: [
        if (all.length > 2)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: Gap.m),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(
                  horizontal: pageInset(MediaQuery.sizeOf(context).width),
                ),
                child: Row(
                  spacing: Gap.s,
                  children: [
                    _SortCapsule(_by, onTap: _sort),
                    ChoiceChips.multi(
                      wraps: true,
                      options: [for (final f in filters) Choice(f, f.label)],
                      values: _only,
                      onChanged: (only) => setState(() => _only = only),
                    ),
                  ],
                ),
              ),
            ),
          ),
        PageSliver(
          top: Gap.l,
          child: ShelfGrid(products: shown),
        ),
        if (shown.isEmpty)
          PageSliver(
            child: SliverToBoxAdapter(
              child: all.isEmpty
                  ? EmptyState(
                      art: const Spot(SpotKind.stock),
                      title: 'Nothing on this shelf yet',
                      body: 'Search the whole shop, or come back in a few days.',
                      action: 'Search the shop',
                      onAction: () => context.push<void>(Paths.search).ignore(),
                    )
                  : EmptyState(
                      title: 'None of them fit',
                      body: 'The filters hide ${count(all.length, 'product')}.',
                      action: 'Show all ${all.length}',
                      onAction: () => setState(() => _only = const {}),
                    ),
            ),
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.category, {required this.size});

  final Category category;
  final int size;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final inset = pageInset(width);
    final art = width < 360 ? 116.0 : 144.0;
    final beside = width - 2 * inset - art - Gap.s;
    final style = context.text.displaySmall!;
    final scaler = wholeWords(context, category.name, style: style, room: beside);
    final name = TextPainter(
      text: TextSpan(text: category.name, style: style),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
      maxLines: 4,
    )..layout(maxWidth: beside);
    final below = MediaQuery.textScalerOf(context).scale(context.text.bodyMedium!.fontSize!) * 1.42;
    final room = math.max(art + 6, name.height + below + 34);
    name.dispose();
    return PictureHeader(
      color: CategoryArt.wellOf(Color(category.tint), context.pal.brightness),
      title: category.name,
      room: room,
      rest: Rect.fromLTWH(width - inset - art + 4, (room - art) / 2 - 8, art, art),
      picture: (_) => Arrive(
        from: const Offset(36, 0),
        child: CategoryArt(category.art, tint: Color(category.tint), size: art, well: false),
      ),
      actions: [
        RoundButton(
          icon: Icons.search_rounded,
          label: 'Search',
          onTap: () => context.push<void>(Paths.search).ignore(),
        ),
      ],
      words: Padding(
        padding: EdgeInsets.only(right: art + Gap.s, bottom: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Semantics(
              header: true,
              child: Text(category.name, maxLines: 4, textScaler: scaler, style: style),
            ),
            Text(count(size, 'product'), style: context.text.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// Says how the shelf is sorted, and changes it.
class _SortCapsule extends StatelessWidget {
  const _SortCapsule(this.by, {required this.onTap});

  final ShelfSort by;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: 'Sorted by ${by.label.toLowerCase()}. Change',
    depth: 0.94,
    shape: const StadiumBorder(),
    child: CapsuleFace(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: CapsuleFace.pad),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Icon(Icons.swap_vert_rounded, size: 19, color: context.pal.primaryText),
            Stretch(
              duration: Motion.quick,
              alignment: Alignment.center,
              child: Text(by.label, style: context.text.titleSmall),
            ),
          ],
        ),
      ),
    ),
  );
}
