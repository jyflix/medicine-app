import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/capsule_face.dart';
import '../common/shelf.dart';
import 'widgets/picture_header.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// A shelf that is no category of the shop: what most people buy, out of all the others.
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
            title: 'Category not\u00a0found',
            body: 'Its products may have moved.',
            action: 'Search products',
            onAction: () => context.pushReplacement(Paths.search),
          ),
        ],
      );
    }
    final all = ref.watch(popular ? popularProvider : inCategoryProvider(widget.id));
    final filters = [...ShelfFilter.values.where((f) => f.parts(all))];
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
                      title: 'No products yet',
                      body: 'New products show up here.',
                      action: 'Search products',
                      onAction: () => context.push<void>(Paths.search).ignore(),
                    )
                  : EmptyState(
                      title: 'No matches',
                      body: 'The filters hide ${count(all.length, 'product')}.',
                      action: 'Clear filters',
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
    final art = (width * 0.37).clamp(112.0, 144.0);
    final beside = width - 2 * inset - art - Gap.s;
    final style = context.text.displaySmall!;
    final scaler = _asUsual(context, category.name, style: style, room: beside);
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
      picture: Arrive(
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

  /// The reader's text size for the [name], held back where it would take more lines than usual.
  static TextScaler _asUsual(
    BuildContext context,
    String name, {
    required TextStyle style,
    required double room,
  }) {
    int lines(double factor) {
      final painter = TextPainter(
        text: TextSpan(text: name, style: style),
        textScaler: TextScaler.linear(factor),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: room);
      final count = painter.computeLineMetrics().length;
      painter.dispose();
      return count;
    }

    final size = style.fontSize!;
    var factor = wholeWords(context, name, style: style, room: room).scale(size) / size;
    final usual = lines(1);
    while (factor > 1 && lines(factor) > usual) {
      factor = math.max(1, factor - 0.02);
    }
    return TextScaler.linear(factor);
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
