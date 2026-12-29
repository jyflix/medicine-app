// Sheets in which somebody chooses something: an address, a product, several products, a time or a
// day.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/art/medicine_art.dart';
import '../../core/art/spot_art.dart';
import '../../core/format.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/capsule_button.dart';
import '../../core/widgets/empty.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/sheet.dart';
import '../../core/widgets/stepper.dart';
import 'address_words.dart';

/// Lets the customer choose where to deliver. The choice is kept with the basket.
Future<void> pickAddress(BuildContext context) => showAppSheet<void>(
  context,
  title: 'Deliver to',
  padding: EdgeInsets.zero,
  builder: (_) => const _Addresses(),
);

class _Addresses extends ConsumerWidget {
  const _Addresses();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final shop = ref.watch(shopProvider);
    final chosen = ref.watch(cartViewProvider.select((v) => v.address?.id));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final a in ref.watch(addressesProvider))
          PanelRow(
            icon: a.icon,
            title: a.title,
            subtitle: shop.delivers(a.at) ? a.oneLine : 'Outside our delivery area',
            trailing: Icon(
              a.id == chosen ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: a.id == chosen ? pal.primaryText : pal.muted,
              semanticLabel: a.id == chosen ? 'Chosen' : null,
            ),
            onTap: () {
              ref.read(cartProvider.notifier).change((c) => c.copyWith(addressId: () => a.id));
              Navigator.pop(context);
            },
          ),
        PanelRow(
          icon: Icons.add_rounded,
          title: 'Add address',
          onTap: () {
            Navigator.pop(context);
            context.push<void>(Paths.newAddress).ignore();
          },
        ),
      ],
    );
  }
}

/// Finds one product. Null when the person changed their mind.
Future<Product?> pickProduct(BuildContext context, {String title = 'Choose product'}) =>
    showAppSheet<Product>(
      context,
      title: title,
      tall: true,
      padding: EdgeInsets.zero,
      builder: (context) => _ProductSearch(
        row: (product, mark) => PanelRow(
          leading: MedicineArt.product(product, size: 48),
          title: product.name,
          subtitle: mark,
          value: '${product.price}',
          onTap: () => Navigator.pop(context, product),
        ),
      ),
    );

/// Puts a list of products together, starting from [start]. Returns the products and units,
/// or null when the person changed their mind.
Future<List<CartItem>?> pickProducts(
  BuildContext context, {
  List<CartItem> start = const [],
  String title = 'Choose products',
  String confirm = 'Done',
}) => showAppSheet<List<CartItem>>(
  context,
  title: title,
  tall: true,
  padding: EdgeInsets.zero,
  builder: (_) => _ManyProducts(start: start, confirm: confirm),
);

class _ManyProducts extends StatefulWidget {
  const _ManyProducts({required this.start, required this.confirm});

  final List<CartItem> start;
  final String confirm;

  @override
  State<_ManyProducts> createState() => _ManyProductsState();
}

class _ManyProductsState extends State<_ManyProducts> {
  late final Map<String, int> _items = {for (final i in widget.start) i.productId: i.qty};

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: _ProductSearch(
          first: _items.keys.toSet(),
          row: (product, mark) => PanelRow(
            leading: MedicineArt.product(product, size: 48),
            title: product.name,
            subtitle: '${product.price}, $mark',
            trailing: QuantityStepper(
              small: true,
              name: product.name,
              value: _items[product.id] ?? 0,
              max: product.maxPerOrder,
              onChanged: (qty) =>
                  setState(() => qty == 0 ? _items.remove(product.id) : _items[product.id] = qty),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.m),
        child: CapsuleButton(
          label: widget.confirm,
          trailing: _items.isEmpty ? null : count(_items.length, 'product'),
          celebrate: false,
          onPressed: () => Navigator.pop(context, [
            for (final MapEntry(key: id, value: qty) in _items.entries)
              CartItem(productId: id, qty: qty),
          ]),
        ),
      ),
    ],
  );
}

/// A search field over the shop's products. Best sellers show until something is typed.
class _ProductSearch extends ConsumerStatefulWidget {
  const _ProductSearch({required this.row, this.first = const {}});

  /// Shows a product. The mark tells it apart from others with the same name.
  final Widget Function(Product product, String mark) row;

  /// Listed above everything else while nothing is typed.
  final Set<String> first;

  @override
  ConsumerState<_ProductSearch> createState() => _ProductSearchState();
}

class _ProductSearchState extends ConsumerState<_ProductSearch> {
  late final Set<String> _first = {...widget.first};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(productsProvider);
    final List<Product> found;
    if (_query.trim().isEmpty) {
      int rank(Product p) => _first.contains(p.id) ? 1 << 30 : p.sold;
      found = [...all]..sort((a, b) => rank(b).compareTo(rank(a)));
    } else {
      found = searchProducts(all, _query);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.s),
          child: SearchPill(
            hint: 'Search products',
            autofocus: _first.isEmpty,
            onChanged: (text) => setState(() => _query = text),
          ),
        ),
        Expanded(
          child: found.isEmpty
              ? const EmptyState(
                  art: Spot(SpotKind.search),
                  title: 'No products found',
                  body: 'Check the spelling',
                )
              : ListView.builder(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: found.length,
                  itemBuilder: (_, i) => KeyedSubtree(
                    key: ValueKey(found[i].id),
                    child: widget.row(found[i], _mark(all, found[i])),
                  ),
                ),
        ),
      ],
    );
  }
}

/// The one thing to read besides a name: the pack, or the maker when several make the same.
String _mark(List<Product> all, Product p) =>
    all.any((o) => o.name == p.name && o.maker != p.maker) ? p.maker : p.pack;

/// Asks for a time of day, in minutes after midnight.
Future<int?> pickMinute(BuildContext context, int start) async {
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: start ~/ 60, minute: start % 60),
  );
  return time == null ? null : time.hour * 60 + time.minute;
}

/// Asks for a day between [first] and [last].
Future<DateTime?> pickDay(
  BuildContext context, {
  required DateTime start,
  required DateTime first,
  required DateTime last,
}) => showDatePicker(
  context: context,
  initialDate: start.isBefore(first)
      ? first
      : start.isAfter(last)
      ? last
      : start,
  firstDate: first,
  lastDate: last,
);
