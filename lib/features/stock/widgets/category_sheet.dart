import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/leave_guard.dart';
import 'product_look.dart' show ColourDot;

/// Adds a category, or changes the one called [before]. Completes with its id once it is
/// saved, and with null when it was closed or deleted.
Future<String?> editCategory(BuildContext context, Category? before) => showAppSheet<String>(
  context,
  title: before == null ? 'New category' : 'Edit category',
  builder: (_) => _CategoryForm(before),
);

class _CategoryForm extends ConsumerStatefulWidget {
  const _CategoryForm(this.before);

  final Category? before;

  @override
  ConsumerState<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<_CategoryForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.before?.name);
  late final List<Category> _all = ref.read(categoriesProvider);

  /// The picture and colour it opened with. A new one starts with some that are still free.
  late final (String, int) _start = switch (widget.before) {
    final before? => (before.art, before.tint),
    null => (
      _unused(CategoryArt.keys, (c) => c.art),
      _unused([for (final (tint, _) in categoryTints) tint], (c) => c.tint),
    ),
  };
  late String _art = _start.$1;
  late int _tint = _start.$2;
  bool _saved = false;

  /// The first one that no other category has.
  T _unused<T>(List<T> all, T Function(Category c) of) {
    final taken = {for (final c in _all) of(c)};
    return all.firstWhere((one) => !taken.contains(one), orElse: () => all.first);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _dirty =>
      !_saved && (_name.text.trim() != (widget.before?.name ?? '') || (_art, _tint) != _start);

  String? _check(String? typed) {
    final name = typed!.trim();
    if (name.isEmpty) return 'Enter a name';
    final taken = _all.any(
      (c) => c.id != widget.before?.id && c.name.toLowerCase() == name.toLowerCase(),
    );
    return taken ? 'Name already used' : null;
  }

  Future<void> _save() async {
    if (!checkForm(_form)) return;
    final name = _name.text.trim();
    final db = ref.read(backendProvider).db;
    final latest = widget.before == null ? null : db.find(Col.categories, widget.before!.id);
    final last = _all.fold(0, (most, c) => c.sort > most ? c.sort : most);
    final category = (latest ?? Category(id: '', name: name, sort: last + 1)).copyWith(
      name: name,
      art: _art,
      tint: _tint,
    );
    await ref.read(apiProvider).saveCategory(category);
    if (!mounted) return;
    setState(() => _saved = true);
    // A new one gets its id from the shop. Names are unique, so the name finds it.
    final id = category.id.isNotEmpty
        ? category.id
        : db.all(Col.categories).where((c) => c.name == name).firstOrNull?.id;
    popIfOnTop(context, id);
  }

  Future<void> _delete(Category category) async {
    final sure = await askFirst(
      context,
      title: 'Delete ${category.name}?',
      body: 'Banners that open it are switched off.',
      confirm: 'Delete',
      cancel: 'Keep it',
      danger: true,
    );
    if (!sure || !mounted) return;
    final gone = await attempt(context, () => ref.read(apiProvider).deleteCategory(category.id));
    if (!gone || !mounted) return;
    setState(() => _saved = true);
    popIfOnTop(context);
    Toast.show(context, 'Category deleted');
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, before = widget.before;
    final inside = before == null
        ? 0
        : ref.rows(Col.products).where((p) => p.categoryId == before.id).length;
    return LeaveGuard(
      fields: [_name],
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                Swap(
                  child: CategoryArt(_art, key: ValueKey(_art), size: 60, tint: Color(_tint)),
                ),
                Expanded(
                  child: AppField(
                    label: 'Name',
                    hint: 'Elder care',
                    controller: _name,
                    autofocus: before == null,
                    capitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    maxLength: 40,
                    validator: _check,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.xl),
            Text('Colour', style: context.text.titleMedium),
            const SizedBox(height: Gap.xs),
            _Grid(
              perRow: 6,
              height: 58,
              children: [
                for (final (tint, name) in [
                  if (categoryTints.every((t) => t.$1 != _start.$2)) (_start.$2, 'Current'),
                  ...categoryTints,
                ])
                  ColourDot(
                    Color(tint),
                    name: name,
                    size: 54,
                    chosen: tint == _tint,
                    onTap: () => setState(() => _tint = tint),
                  ),
              ],
            ),
            const SizedBox(height: Gap.l),
            Text('Picture', style: context.text.titleMedium),
            const SizedBox(height: Gap.xs),
            _Grid(
              perRow: 4,
              height: 76,
              children: [
                for (final art in CategoryArt.keys)
                  _Pick(
                    label: _artName(art),
                    chosen: art == _art,
                    onTap: () => setState(() => _art = art),
                    child: CategoryArt(art, size: 58, tint: Color(_tint)),
                  ),
              ],
            ),
            const SizedBox(height: Gap.xl),
            CapsuleButton(
              label: before == null ? 'Add category' : 'Save',
              celebrate: false,
              onPressed: _save,
            ),
            if (before != null) ...[
              const SizedBox(height: Gap.s),
              if (inside == 0)
                CapsuleButton(
                  label: 'Delete category',
                  tone: ButtonTone.soft,
                  celebrate: false,
                  onPressed: () => _delete(before),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gap.s),
                  child: Text(
                    'To delete, move its ${count(inside, 'product')} first',
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall!.copyWith(color: pal.muted),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pale colours whose hues are spread out, as on the shelves of the shop.
const categoryTints = [
  (0xFFFFDCD4, 'Coral'),
  (0xFFFFEDBD, 'Yellow'),
  (0xFFE1F1C5, 'Lime'),
  (0xFFCBF1D9, 'Green'),
  (0xFFC6F1EC, 'Aqua'),
  (0xFFC6EEFE, 'Sky'),
  (0xFFD8E5F6, 'Steel blue'),
  (0xFFE0E4FF, 'Blue'),
  (0xFFEDE3FF, 'Violet'),
  (0xFFF6E0FD, 'Orchid'),
  (0xFFFDDBEE, 'Pink'),
  (0xFFFFDBE1, 'Rose'),
];

String _artName(String key) => switch (key) {
  'firstaid' => 'First aid',
  'care' => 'Personal care',
  'cream' => 'Cream tube',
  _ => key[0].toUpperCase() + key.substring(1),
};

/// Choices in lines of [perRow], more of them where there is room.
class _Grid extends StatelessWidget {
  const _Grid({required this.perRow, required this.height, required this.children});

  final int perRow;
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth / (box.maxWidth > 440 ? perRow * 2 : perRow);
      return Wrap(
        children: [
          for (final child in children)
            SizedBox(
              width: width,
              height: height,
              child: Center(child: child),
            ),
        ],
      );
    },
  );
}

/// One round choice. A ring closes around the chosen one.
class _Pick extends StatelessWidget {
  const _Pick({
    required this.label,
    required this.chosen,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool chosen;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: label,
    selected: chosen,
    depth: 0.9,
    shape: const CircleBorder(),
    child: Springy(
      target: chosen ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, child) => DecoratedBox(
        decoration: ShapeDecoration(
          shape: CircleBorder(
            side: BorderSide(
              color: context.pal.primaryText.withValues(alpha: t.clamp(0, 1)),
              width: 2.5,
            ),
          ),
        ),
        child: SizedBox.square(dimension: 70, child: Center(child: child)),
      ),
      child: child,
    ),
  );
}
