import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'widgets/category_sheet.dart';

/// The shelves of the shop in the order customers see them. Drag them around, change them or
/// add one.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  /// The new order while it is being saved, so that the list does not jump back meanwhile.
  List<String>? _order;
  bool _saving = false;

  List<Category> _sorted(List<Category> all) {
    final order = _order;
    if (order == null) return all;
    int place(Category c) => order.contains(c.id) ? order.indexOf(c.id) : order.length;
    return [...all]..sort((a, b) => place(a) - place(b));
  }

  Future<void> _move(int from, int to) async {
    final next = _sorted(ref.read(categoriesProvider)).toList();
    if (from == to || from >= next.length) return;
    next.insert(to.clamp(0, next.length - 1), next.removeAt(from));
    setState(() => _order = [for (final c in next) c.id]);
    Haptics.snap();
    // Whoever moves another one meanwhile only changes what is being saved.
    if (_saving) return;
    _saving = true;
    await attempt(context, _save);
    _saving = false;
    if (mounted) setState(() => _order = null);
  }

  /// Writes the new places down, and starts again when the order has changed in the meantime.
  Future<void> _save() async {
    final db = ref.read(backendProvider).db, api = ref.read(apiProvider);
    List<String>? saved;
    while (!identical(saved, _order)) {
      final order = saved = _order!;
      for (final (i, id) in order.indexed) {
        // Whatever a colleague renamed stays as it is.
        final latest = db.find(Col.categories, id);
        if (latest == null || latest.sort == i + 1) continue;
        await api.saveCategory(latest.copyWith(sort: i + 1));
        if (!identical(order, _order)) break;
      }
    }
  }

  Future<void> _new() async {
    final id = await editCategory(context, null);
    if (id == null || !mounted) return;
    Toast.show(context, 'Category added', tone: Tone.good);
  }

  @override
  Widget build(BuildContext context) {
    final all = _sorted(ref.watch(categoriesProvider));
    final inside = <String, int>{};
    for (final p in ref.rows(Col.products)) {
      inside.update(p.categoryId, (n) => n + 1, ifAbsent: () => 1);
    }
    return AppPage(
      title: 'Categories',
      subtitle: all.length < 2 ? null : 'Drag to reorder',
      bottom: CapsuleButton(
        label: 'New category',
        icon: Icons.add_rounded,
        onPressed: _new,
        celebrate: false,
      ),
      slivers: [
        if (all.isEmpty)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: Spot(SpotKind.stock),
                title: 'No categories yet',
                body: 'Customers browse by category',
              ),
            ),
          ),
        PageSliver(
          top: Gap.m,
          child: SliverReorderableList(
            itemCount: all.length,
            onReorderStart: (_) => Haptics.snap(),
            onReorderItem: _move,
            proxyDecorator: (child, _, animation) => _Lifted(animation, child: child),
            itemBuilder: (context, i) => Padding(
              key: ValueKey(all[i].id),
              padding: const EdgeInsets.only(bottom: _between),
              child: Arrive(
                index: i,
                child: _Row(all[i], index: i, products: inside[all[i].id] ?? 0),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Between two rows. It belongs to the upper one, so that a gap opens as wide as the row is high.
const double _between = 10;

/// The picture on its own colour, the name, and the handle that moves it.
class _Row extends StatelessWidget {
  const _Row(this.category, {required this.index, required this.products});

  final Category category;
  final int index;
  final int products;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, c = category;
    final inside = products == 0 ? 'No products' : count(products, 'product');
    void open() => editCategory(context, c).ignore();
    // One name for the whole row, so that a screen reader finds the ways to move it there too.
    return Semantics(
      button: true,
      label: '${c.name}\n$inside',
      onTap: open,
      excludeSemantics: true,
      child: Pressable(
        onTap: open,
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: ClipRRect(
          borderRadius: Corner.medium,
          child: ColoredBox(
            color: pal.surface,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (context.roomy)
                    ColoredBox(
                      color: CategoryArt.wellOf(Color(c.tint), pal.brightness),
                      child: SizedBox(
                        width: 84,
                        height: 76,
                        child: Center(
                          child: CategoryArt(c.art, size: 54, tint: Color(c.tint), well: false),
                        ),
                      ),
                    ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(c.name, style: context.text.titleMedium),
                          Text(inside, style: context.text.bodySmall),
                        ],
                      ),
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: index,
                    child: SizedBox(
                      width: 56,
                      child: Icon(Icons.drag_indicator_rounded, color: pal.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row in the hand: a little larger, with a shadow under it.
class _Lifted extends StatelessWidget {
  const _Lifted(this.animation, {required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final t = Motion.reduced(context) ? 1.0 : Motion.out.transform(animation.value);
      return Transform.scale(
        scale: 1 + 0.03 * t,
        child: Stack(
          children: [
            Positioned.fill(
              bottom: _between,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: Corner.medium,
                  boxShadow: [
                    for (final s in context.pal.lift)
                      s.copyWith(color: s.color.withValues(alpha: s.color.a * t)),
                  ],
                ),
              ),
            ),
            child!,
          ],
        ),
      );
    },
    child: child,
  );
}
