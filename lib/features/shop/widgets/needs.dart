import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart' show widestWord;
import '../../common/shelf.dart';

/// The shelves by what they are good for: eight on the page and the others in a sheet, or [all] of
/// them on the page.
class ShopByNeed extends ConsumerWidget {
  const ShopByNeed({super.key, this.all = false});

  final bool all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelves = ref.watch(categoriesProvider);
    final front = all ? shelves : ref.watch(frontShelvesProvider);
    return Column(
      spacing: Gap.m,
      children: [
        SectionTitle(
          'Shop by need',
          action: shelves.length > front.length ? 'See all' : null,
          onAction: () => showAppSheet<void>(
            context,
            title: 'Shop by need',
            builder: (sheet) => Padding(
              padding: const EdgeInsets.only(bottom: Gap.l),
              child: _Shelves(
                shelves,
                onOpen: (path) {
                  Navigator.pop(sheet);
                  context.push<void>(path).ignore();
                },
              ),
            ),
          ).ignore(),
        ),
        _Shelves(front, onOpen: (path) => context.push<void>(path).ignore()),
      ],
    );
  }
}

class _Shelves extends StatelessWidget {
  const _Shelves(this.all, {required this.onOpen});

  final List<Category> all;
  final ValueChanged<String> onOpen;

  /// One size for all names, in which the longest word still fits below its picture. A name that
  /// is far too long for that only shrinks itself.
  TextStyle _names(BuildContext context, double room) {
    final style = context.text.labelMedium!.copyWith(height: 1.25);
    final scaler = MediaQuery.textScalerOf(context);
    final widest = all
        .map((c) => widestWord(_Shelf.inLines(c.name).replaceAll('\n', ' '), style, scaler))
        .fold(1.0, math.max);
    return style.copyWith(fontSize: style.fontSize! * (room / widest).clamp(0.8, 1.0));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Four in a row on every phone and eight on a tablet, so that the first eight always fill
      // their rows.
      final across = box.maxWidth < 560 ? 4 : 8;
      final names = _names(context, (box.maxWidth - (across - 1) * Gap.m) / across);
      return Column(
        spacing: Gap.l,
        children: [
          for (var first = 0; first < all.length; first += across)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              // Names keep this distance too, however large the letters are.
              spacing: Gap.m,
              children: [
                for (var i = first; i < first + across; i++)
                  Expanded(
                    child: i < all.length
                        ? _Shelf(all[i], style: names, onOpen: onOpen)
                        : const SizedBox(),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// The picture of a shelf on a tile of its own colour, and its name in two centred lines.
class _Shelf extends StatelessWidget {
  const _Shelf(this.category, {required this.style, required this.onOpen});

  final Category category;
  final TextStyle style;
  final ValueChanged<String> onOpen;

  /// "Pain &" above "fever" reads as one name and stays clear of its neighbours.
  static String inLines(String name) => name.replaceFirst(' & ', '\u00a0&\n');

  @override
  Widget build(BuildContext context) {
    final c = category, tint = Color(category.tint);
    return Pressable(
      onTap: () => onOpen(Paths.category(c.id)),
      label: c.name,
      depth: 0.93,
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: CategoryArt.wellOf(tint, context.pal.brightness),
                borderRadius: Corner.medium,
              ),
              child: LayoutBuilder(
                builder: (context, box) => Center(
                  child: CategoryArt(c.art, tint: tint, well: false, size: box.maxWidth * 0.76),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.s),
          WholeWords(
            child: Text(
              inLines(c.name),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}
