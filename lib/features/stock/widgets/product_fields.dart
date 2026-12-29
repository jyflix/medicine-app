import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../product_draft.dart';
import 'product_look.dart';

// The page on which a product is typed in has seven parts, in three files. What the product is
// stands here, how its pack looks in product_look.dart, and the price, the stock, the prescription
// and what customers read in product_terms.dart.

/// Changes the product on the page.
typedef EditProduct = void Function(Product Function(Product p) change);

/// The text fields of the page. They keep what was typed while their part is folded up.
final class ProductTexts {
  ProductTexts(Product p)
    : name = TextEditingController(text: p.name),
      strength = TextEditingController(text: p.strength),
      pack = TextEditingController(text: p.pack),
      maker = TextEditingController(text: p.maker),
      salt = TextEditingController(text: p.salt),
      barcode = TextEditingController(text: p.barcode),
      lowAt = TextEditingController(text: '${p.lowAt}'),
      maxPerOrder = TextEditingController(text: '${p.maxPerOrder}'),
      fromYears = TextEditingController(text: '${p.fromYears ?? ''}'),
      alsoKnownAs = TextEditingController(text: p.alsoKnownAs.join(', ')),
      about = TextEditingController(text: p.about),
      uses = TextEditingController(text: p.uses.join('\n')),
      howToUse = TextEditingController(text: p.howToUse),
      sideEffects = TextEditingController(text: p.sideEffects.join('\n')),
      warnings = TextEditingController(text: p.warnings.join('\n')),
      storage = TextEditingController(text: p.storage);

  final TextEditingController name, strength, pack, maker, salt, barcode, lowAt, maxPerOrder;
  final TextEditingController fromYears, alsoKnownAs;
  final TextEditingController about, uses, howToUse, sideEffects, warnings, storage;

  void dispose() {
    for (final text in [
      name, strength, pack, maker, salt, barcode, lowAt, maxPerOrder, //
      fromYears, alsoKnownAs, about, uses, howToUse, sideEffects, warnings, storage,
    ]) {
      text.dispose();
    }
  }
}

/// What it is, and where customers find it.
class BasicFields extends StatelessWidget {
  const BasicFields(
    this.draft,
    this.texts,
    this.edit, {
    super.key,
    required this.products,
    required this.categories,
    required this.onCategory,
    required this.onOpen,
  });

  final ProductDraft draft;
  final ProductTexts texts;
  final EditProduct edit;
  final List<Product> products;
  final List<Category> categories;

  /// Asks for another category.
  final VoidCallback onCategory;

  /// Opens a product that is on the shelves already.
  final ValueChanged<Product> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = draft.now, twin = draft.twinIn(products);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Name',
          hint: 'Paracetamol 650',
          controller: texts.name,
          capitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 80,
          validator: (name) => ProductChecks.name(name!),
          onChanged: (name) => edit((p) => p.copyWith(name: name)),
        ),
        Unfold(
          child: twin == null
              ? null
              : Padding(
                  key: const ValueKey('twin'),
                  padding: const EdgeInsets.only(top: Gap.s),
                  child: Panel(
                    color: context.pal.warnSoft,
                    padding: EdgeInsets.zero,
                    radius: Corner.m,
                    child: PanelRow(
                      leading: MedicineArt.product(twin, size: 44),
                      title: 'Already added',
                      subtitle: twin.maker.isEmpty ? twin.pack : twin.maker,
                      onTap: () => onOpen(twin),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: Gap.m),
        KindPicker(p, onChanged: (form) => edit((p) => p.copyWith(form: form))),
        const SizedBox(height: Gap.m),
        // One under the other, so that "Strip of 15 tablets" can be read in full.
        AppField(
          label: 'Pack size',
          hint: 'Strip of 15 tablets',
          controller: texts.pack,
          capitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 80,
          validator: (pack) => ProductChecks.pack(pack!),
          onChanged: (pack) => edit((p) => p.copyWith(pack: pack)),
        ),
        const SizedBox(height: Gap.m),
        AppField(
          label: 'Strength',
          hint: '650 mg',
          controller: texts.strength,
          textInputAction: TextInputAction.done,
          maxLength: 60,
          onChanged: (strength) => edit((p) => p.copyWith(strength: strength)),
        ),
        const SizedBox(height: Gap.m),
        _CategoryField(
          categories.where((c) => c.id == p.categoryId).firstOrNull,
          validator: () => ProductChecks.category(p.categoryId, categories),
          onTap: onCategory,
        ),
      ],
    );
  }
}

/// Where customers find it, with the picture they know from the shop. A tap offers the others.
class _CategoryField extends StatelessWidget {
  const _CategoryField(this.category, {required this.validator, required this.onTap});

  /// Null until one is chosen.
  final Category? category;
  final String? Function() validator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppField(
    // Starts afresh with every choice, so a complaint is gone once it is answered.
    key: ValueKey((category?.id, category?.name)),
    label: 'Category',
    initialValue: category?.name ?? '',
    leading: switch (category) {
      final c? => CategoryArt(c.art, size: 38, tint: Color(c.tint)),
      null => const Icon(Icons.category_rounded, size: 22),
    },
    leadingWidth: category == null ? 48 : 58,
    suffix: IgnorePointer(
      child: Icon(Icons.expand_more_rounded, color: context.pal.muted, size: 24),
    ),
    validator: (_) => validator(),
    onTap: onTap,
  );
}

/// Who makes it, what is in it, and the code a scanner reads.
class DetailFields extends StatelessWidget {
  const DetailFields(this.draft, this.texts, this.edit, {super.key, required this.products});

  final ProductDraft draft;
  final ProductTexts texts;
  final EditProduct edit;
  final List<Product> products;

  @override
  Widget build(BuildContext context) {
    final p = draft.now;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Maker',
          controller: texts.maker,
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: 80,
          onChanged: (maker) => edit((p) => p.copyWith(maker: maker)),
        ),
        _Known(
          typed: p.maker,
          all: products.map((p) => p.maker),
          onPick: (maker) {
            texts.maker.text = maker;
            edit((p) => p.copyWith(maker: maker));
          },
        ),
        // A device has nothing in it, but its field comes back with what was typed.
        Unfold(
          child: p.form == DosageForm.device
              ? null
              : Column(
                  key: const ValueKey('salt'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: Gap.m),
                    AppField(
                      label: p.form == DosageForm.care ? 'Contains' : 'Active ingredient',
                      helper: 'Finds cheaper alternatives',
                      controller: texts.salt,
                      capitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      maxLength: 300,
                      onChanged: (salt) => edit((p) => p.copyWith(salt: salt)),
                    ),
                    _Known(
                      typed: p.salt,
                      all: products.map((p) => p.salt),
                      onPick: (salt) {
                        texts.salt.text = salt;
                        edit((p) => p.copyWith(salt: salt));
                      },
                    ),
                  ],
                ),
        ),
        const SizedBox(height: Gap.m),
        AppField(
          label: 'Barcode',
          hint: 'Scan or type',
          icon: Icons.qr_code_scanner_rounded,
          controller: texts.barcode,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          maxLength: 60,
          validator: (_) => ProductChecks.barcode(draft.now, products),
          onChanged: (code) => edit((p) => p.copyWith(barcode: () => code)),
        ),
      ],
    );
  }
}

/// Words the shop has used before, offered while they are typed. Spelling one maker in two
/// ways, or one ingredient, would keep things apart that belong together.
class _Known extends StatelessWidget {
  const _Known({required this.typed, required this.all, required this.onPick});

  final String typed;
  final Iterable<String> all;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final start = typed.trim().toLowerCase();
    final known = start.length < 2
        ? const <String>[]
        : ({
            for (final words in all)
              if (words.length <= 60 &&
                  words.toLowerCase() != start &&
                  words.toLowerCase().contains(start))
                words,
          }.toList()..sort((a, b) {
            int rank(String w) => w.toLowerCase().startsWith(start) ? 0 : 1;
            final by = rank(a) - rank(b);
            return by != 0 ? by : a.compareTo(b);
          }));
    // Whoever has typed something known in full needs no other suggestions.
    final settled = all.any((words) => words == typed);
    return Unfold(
      child: known.isEmpty || settled
          ? null
          : Padding(
              key: const ValueKey('known'),
              padding: const EdgeInsets.only(top: Gap.xs),
              child: ChoiceChips<String>(
                wraps: true,
                options: [for (final words in known.take(4)) Choice(words, words)],
                value: null,
                onChanged: onPick,
              ),
            ),
    );
  }
}
