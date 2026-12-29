import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart' show Ask;
import '../common/leave_guard.dart';
import '../staff/shelves.dart';
import 'product_draft.dart';
import 'stock_product_screen.dart' show ProductGone;
import 'widgets/batch_sheets.dart' show BatchEntry;
import 'widgets/category_picker.dart';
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

  /// Which of [ProductPart.more] are unfolded.
  final _open = <ProductPart>{};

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
      ProductChecks.lowAt(_lowAt) != null ||
      ProductChecks.maxPerOrder(_most) != null ||
      ProductChecks.fromYears(_texts.fromYears.text) != null;

  int? get _lowAt => int.tryParse(_texts.lowAt.text);
  int? get _most => int.tryParse(_texts.maxPerOrder.text);

  void _edit(Product Function(Product p) change) => setState(() => _draft.now = change(_draft.now));

  void _toggle(ProductPart part) =>
      setState(() => _open.contains(part) ? _open.remove(part) : _open.add(part));

  Future<void> _chooseCategory() async {
    final id = await pickCategory(context, _draft.now.categoryId);
    if (id != null && mounted) _edit((p) => p.copyWith(categoryId: id));
  }

  Future<void> _save() async {
    // What is folded away is not checked, so it opens when something in it is wrong.
    if (!_open.contains(ProductPart.customers) && ProductChecks.wrongForCustomers(_draft.now)) {
      _toggle(ProductPart.customers);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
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
      Toast.show(context, 'Product added', tone: Tone.good);
      return;
    }
    if (_draft.changed.isNotEmpty) {
      final latest = ref.read(backendProvider).db.find(Col.products, typed.id);
      await api.saveProduct(_draft.onto(latest ?? _draft.before));
      if (!mounted) return;
      Toast.show(context, 'Saved', tone: Tone.good);
    }
    setState(() => _saved = true);
    popIfOnTop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = _draft.now;
    final categories = ref.watch(categoriesProvider);
    final changed = _draft.isNew ? const <ProductPart>{} : _draft.changed;
    final flat = ProductPart.values.where((part) => !ProductPart.more.contains(part));
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    return LeaveGuard(
      // Every letter builds this page again.
      fields: const [],
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: AppPage(
          title: _draft.isNew ? 'Add product' : 'Edit product',
          bottom: CapsuleButton(
            label: _draft.isNew ? 'Add product' : 'Save',
            celebrate: false,
            onPressed: _save,
          ),
          slivers: [
            LivePack(p, stays: room > 460),
            PageSliver(
              top: 0,
              // One piece, so that every field stays alive while it is out of sight.
              child: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, part) in flat.indexed)
                      Arrive(
                        key: ValueKey(part),
                        index: i,
                        child: Ask(
                          _title(part),
                          top: i == 0 ? Gap.m : 28,
                          child: _fields(part, categories),
                        ),
                      ),
                    Ask(
                      'More details',
                      top: 28,
                      child: PanelGroup(
                        children: [
                          for (final part in ProductPart.more)
                            _Fold(
                              icon: part == ProductPart.look
                                  ? Icons.palette_rounded
                                  : Icons.notes_rounded,
                              title: _title(part),
                              changed: changed.contains(part),
                              open: _open.contains(part),
                              onTap: () => _toggle(part),
                              child: _fields(part, categories),
                            ),
                        ],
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
      onCategory: _chooseCategory,
      onOpen: (twin) => context.push<void>(Paths.shopProduct(twin.id)).ignore(),
    ),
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
    ProductPart.prescription => RxFields(_draft, _texts, _edit),
    ProductPart.details => DetailFields(
      _draft,
      _texts,
      _edit,
      products: ref.watch(shelvesProvider),
    ),
    ProductPart.look => LookFields(_draft.now, _edit, before: _draft.before),
    ProductPart.customers => CustomerFields(_draft.now, _texts, _edit),
  };

  static String _title(ProductPart part) => switch (part) {
    ProductPart.basics => 'Basics',
    ProductPart.price => 'Price',
    ProductPart.stock => 'Stock',
    ProductPart.prescription => 'Prescription',
    ProductPart.details => 'Details',
    ProductPart.look => 'Photo and colours',
    ProductPart.customers => 'Description',
  };
}

/// A part of the page that nobody has to fill in. It opens below its row, and a small capsule
/// marks it while something in it is not saved.
class _Fold extends StatelessWidget {
  const _Fold({
    required this.icon,
    required this.title,
    required this.changed,
    required this.open,
    required this.onTap,
    required this.child,
  });

  final IconData icon;
  final String title;
  final bool changed;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelRow(
          icon: icon,
          title: title,
          open: open,
          onTap: onTap,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (changed)
                Springy(
                  from: 0,
                  target: 1,
                  spring: Motion.bouncy,
                  builder: (context, t, _) => Semantics(
                    label: 'Not saved yet',
                    child: Transform.scale(
                      scale: t.clamp(0, 1.3),
                      child: CapsuleMark(size: 18, a: pal.primary, b: pal.accent),
                    ),
                  ),
                ),
              FoldArrow(open: open),
            ],
          ),
        ),
        Unfold(
          child: open
              ? Padding(
                  key: const ValueKey('open'),
                  padding: const EdgeInsets.fromLTRB(18, Gap.xs, 18, 18),
                  child: child,
                )
              : null,
        ),
      ],
    );
  }
}
