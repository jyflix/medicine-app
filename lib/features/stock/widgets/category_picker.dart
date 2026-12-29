import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'category_sheet.dart';

/// Asks where customers find a product. The shelves look as they do in the shop, and a new one can
/// be made on the spot. Completes with the id, or null when nothing was chosen.
Future<String?> pickCategory(BuildContext context, String chosen) =>
    showAppSheet<String>(context, title: 'Category', builder: (_) => _CategoryPicker(chosen));

class _CategoryPicker extends ConsumerWidget {
  const _CategoryPicker(this.chosen);

  final String chosen;

  Future<void> _new(BuildContext context) async {
    final id = await editCategory(context, null);
    if (id != null && context.mounted) popIfOnTop(context, id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = [
      for (final c in ref.watch(categoriesProvider))
        _Tile(
          name: c.name,
          chosen: c.id == chosen,
          onTap: () => Navigator.pop(context, c.id),
          art: CategoryArt(c.art, size: 64, tint: Color(c.tint)),
        ),
    ];
    final perRow = context.roomy ? 3 : 2;
    return Column(
      spacing: Gap.s,
      children: [
        for (var i = 0; i < tiles.length; i += perRow)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.s,
            children: [
              for (var k = i; k < i + perRow; k++)
                Expanded(child: k < tiles.length ? tiles[k] : const SizedBox.shrink()),
            ],
          ),
        const SizedBox(height: Gap.s),
        CapsuleButton(
          label: 'New category',
          icon: Icons.add_rounded,
          tone: ButtonTone.soft,
          celebrate: false,
          onPressed: () => _new(context),
        ),
      ],
    );
  }
}

/// A shelf with its picture. The chosen one is tinted.
class _Tile extends StatelessWidget {
  const _Tile({required this.name, required this.chosen, required this.onTap, required this.art});

  final String name;
  final bool chosen;
  final VoidCallback onTap;
  final Widget art;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: onTap,
      label: name,
      selected: chosen,
      depth: 0.94,
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: chosen ? pal.soft : null,
          borderRadius: Corner.medium,
          border: Border.all(color: chosen ? pal.primaryText : Colors.transparent, width: 2),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          child: Column(
            spacing: Gap.s,
            children: [
              art,
              WholeWords(
                child: Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleSmall!.copyWith(color: chosen ? pal.onSoft : pal.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
