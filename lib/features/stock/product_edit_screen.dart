import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/leave_guard.dart';
import '../staff/settings_parts.dart' show SettingsCard;
import '../staff/shelves.dart';
import 'product_draft.dart';
import 'stock_product_screen.dart' show ProductGone;
import 'widgets/batch_sheets.dart' show BatchEntry;
import 'widgets/category_sheet.dart';
import 'widgets/live_pack.dart';
import 'widgets/product_fields.dart';
import 'widgets/product_look.dart';
import 'widgets/product_terms.dart';

/// Adds a product, or changes one. The pack at the top is drawn while you type.
class ProductEditScreen extends ConsumerWidget {
  const ProductEditScreen({super.key, this.id});

  /// Null when creating a new one.
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id == null) return const _Editor(null);
    final product = ref.watch(onShelfProvider(id!));
    return product == null ? const ProductGone() : _Editor(product);
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.product);

  /// As it is right now. Null for a new one.
  final Product? product;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late final ProductDraft _draft = switch (widget.product) {
    final product? => ProductDraft(product),
    null => ProductDraft.fresh(ref.read(clockProvider)(), ref.read(shelvesProvider).length),
  };
  late final _texts = ProductTexts(_draft.now);

  /// A new product starts with what it cannot do without. Of one that is there already the
  /// folded parts say how things stand.
  late final _open = {
    if (_draft.isNew) ...[ProductPart.basics, ProductPart.price],
  };

  /// The first batch of a new product, and whether there is one. Switching it off for a moment
  /// loses nothing.
  final _batch = BatchEntry();
  bool _hasBatch = false;

  /// It is saved, so there is nothing left to lose.
  bool _saved = false;

  @override
  void dispose() {
    _texts.dispose();
    _batch.dispose();
    super.dispose();
  }

  bool get _dirty =>
      !_saved && (_draft.changed.isNotEmpty || _hasBatch && !_batch.isEmpty || _limitsWrong);

  /// A number that was wiped out is not in the draft, but it is not saved either.
  bool get _limitsWrong =>
      ProductChecks.lowAt(_lowAt) != null || ProductChecks.maxPerOrder(_most) != null;

  int? get _lowAt => int.tryParse(_texts.lowAt.text);
  int? get _most => int.tryParse(_texts.maxPerOrder.text);

  void _edit(Product Function(Product p) change) => setState(() => _draft.now = change(_draft.now));

  void _toggle(ProductPart part) =>
      setState(() => _open.contains(part) ? _open.remove(part) : _open.add(part));

  Future<void> _newCategory() async {
    final id = await editCategory(context, null);
    if (id != null && mounted) _edit((p) => p.copyWith(categoryId: id));
  }

  /// Unfolds the first part with something to put right, or the check would not see it.
  Future<void> _unfoldWrong() async {
    final db = ref.read(backendProvider).db;
    final wrong =
        ProductChecks.firstWrong(
          _draft.now,
          products: db.all(Col.products),
          categories: db.all(Col.categories),
          lowAt: _lowAt,
          maxPerOrder: _most,
        ) ??
        (_hasBatch ? ProductPart.stock : null);
    if (wrong == null || _open.contains(wrong)) return;
    _toggle(wrong);
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _save() async {
    await _unfoldWrong();
    if (!mounted) return;
    if (!_hasBatch) {
      if (checkForm(_form)) await _send(_draft.finished);
      return;
    }
    final batch = _batch.read(_form, const []);
    setState(() {});
    if (batch != null) await _send(_draft.finished.copyWith(batches: [batch]));
  }

  Future<void> _send(Product typed) async {
    final api = ref.read(apiProvider);
    if (_draft.isNew) {
      final product = await api.saveProduct(typed);
      if (!mounted) return;
      setState(() => _saved = true);
      context.pushReplacement(Paths.shopProduct(product.id));
      Toast.show(context, '${product.name} is in the shop', tone: Tone.good);
      return;
    }
    if (_draft.changed.isNotEmpty) {
      final latest = ref.read(backendProvider).db.find(Col.products, typed.id);
      await api.saveProduct(_draft.onto(latest ?? _draft.before));
      if (!mounted) return;
      Toast.show(context, '${typed.name} is saved', tone: Tone.good);
    }
    setState(() => _saved = true);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = _draft.now;
    final categories = ref.watch(categoriesProvider);
    final category = categories.where((c) => c.id == p.categoryId).firstOrNull?.name ?? '';
    final changed = _draft.isNew ? const <ProductPart>{} : _draft.changed;
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    return LeaveGuard(
      // Every letter builds this page again.
      fields: const [],
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: AppPage(
          title: _draft.isNew ? 'New product' : 'Edit product',
          bottom: CapsuleButton(
            label: _draft.isNew ? 'Add product' : 'Save changes',
            celebrate: false,
            onPressed: _save,
          ),
          slivers: [
            LivePack(p, stays: room > 460),
            PageSliver(
              // One piece, so that every field stays alive while it is out of sight.
              child: SliverToBoxAdapter(
                child: Column(
                  children: [
                    for (final (i, part) in ProductPart.values.indexed)
                      Padding(
                        key: ValueKey(part),
                        padding: const EdgeInsets.only(bottom: Gap.m),
                        child: Arrive(
                          index: i,
                          child: SettingsCard(
                            icon: _icon(part),
                            title: _title(part),
                            summary: partInWords(
                              part,
                              p,
                              category: category,
                              opening: _hasBatch ? _batch.qty : 0,
                            ),
                            changed: changed.contains(part),
                            open: _open.contains(part),
                            onTap: () => _toggle(part),
                            // These bring rows with margins of their own.
                            side: switch (part) {
                              ProductPart.stock || ProductPart.prescription => 0,
                              _ => 18,
                            },
                            child: _fields(part, categories),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fields(ProductPart part, List<Category> categories) => switch (part) {
    ProductPart.basics => BasicFields(
      _draft,
      _texts,
      _edit,
      products: ref.watch(shelvesProvider),
      categories: categories,
      onNewCategory: _newCategory,
      onOpen: (twin) => context.push<void>(Paths.shopProduct(twin.id)).ignore(),
    ),
    ProductPart.look => LookFields(_draft.now, _edit, before: _draft.before),
    ProductPart.price => PriceFields(_draft.now, _edit),
    ProductPart.stock => LimitFields(
      _draft,
      _texts,
      _edit,
      opening: _hasBatch ? _batch : null,
      now: ref.watch(clockProvider)(),
      onOpening: (on) => setState(() => _hasBatch = on),
      onStockChanged: () => setState(() {}),
    ),
    ProductPart.prescription => RxFields(_draft, _edit),
    ProductPart.customers => CustomerFields(_draft.now, _texts, _edit),
  };

  static IconData _icon(ProductPart part) => switch (part) {
    ProductPart.basics => Icons.label_rounded,
    ProductPart.look => Icons.palette_rounded,
    ProductPart.price => Icons.sell_rounded,
    ProductPart.stock => Icons.inventory_2_rounded,
    ProductPart.prescription => Icons.description_rounded,
    ProductPart.customers => Icons.chat_bubble_rounded,
  };

  static String _title(ProductPart part) => switch (part) {
    ProductPart.basics => 'Basics',
    ProductPart.look => 'Colours and photo',
    ProductPart.price => 'Price and tax',
    ProductPart.stock => 'Stock',
    ProductPart.prescription => 'Prescription',
    ProductPart.customers => 'For customers',
  };
}
