import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/shelf.dart';

/// The shelves by what they are good for: eight on the page, all of them in a sheet.
class ShopByNeed extends ConsumerWidget {
  const ShopByNeed({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(categoriesProvider), few = ref.watch(frontShelvesProvider);
    return Column(
      spacing: Gap.m,
      children: [
        SectionTitle(
          'Shop by need',
          action: all.length > few.length ? 'See all' : null,
          onAction: () => showAppSheet<void>(
            context,
            title: 'Shop by need',
            builder: (sheet) => Padding(
              padding: const EdgeInsets.only(bottom: Gap.l),
              child: _Shelves(
                all,
                onOpen: (path) {
                  Navigator.pop(sheet);
                  context.push<void>(path).ignore();
                },
              ),
            ),
          ).ignore(),
        ),
        _Shelves(few, onOpen: (path) => context.push<void>(path).ignore()),
      ],
    );
  }
}

class _Shelves extends StatelessWidget {
  const _Shelves(this.all, {required this.onOpen});

  final List<Category> all;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 1.7);
      // Four in a row on a phone and eight on a tablet, so the first eight always fill
      // their rows.
      final fit = box.maxWidth ~/ (68 * scale);
      final across = fit >= 8
          ? 8
          : fit >= 4
          ? 4
          : math.max(fit, 2);
      final width = box.maxWidth / across;
      return Wrap(
        runSpacing: Gap.l,
        children: [
          for (final c in all)
            SizedBox(
              width: width,
              child: Pressable(
                onTap: () => onOpen(Paths.category(c.id)),
                label: c.name,
                depth: 0.93,
                shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
                child: Column(
                  children: [
                    CategoryArt(c.art, tint: Color(c.tint), size: math.min(68, width - 14)),
                    const SizedBox(height: 7),
                    Text(
                      c.name,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.7),
                      style: context.text.bodySmall!.copyWith(
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: context.pal.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
