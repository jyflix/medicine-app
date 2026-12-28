import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/capsule_face.dart';
import '../staff/moving_list.dart';
import '../staff/notice_bell.dart';
import '../staff/sales_figures.dart' show expirySoonDays;
import '../staff/shelves.dart';
import 'order_list.dart';
import 'receive_screen.dart';
import 'widgets/clear_expired.dart';
import 'widgets/stock_row.dart';

/// Everything on the shelves: find a product, see what runs out or runs late, and get what is
/// expired out of the way.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key});

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  final _scroll = ScrollController();
  final _text = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  void _search(String query) {
    setState(() => _query = query);
    _toTop();
  }

  /// Another list starts at its beginning.
  void _toTop() {
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  void _clearSearch() {
    _text.clear();
    _search('');
  }

  void _open(Product p) => context.push<void>(Paths.shopProduct(p.id)).ignore();

  /// A scanner types the number and presses enter: that is a request for this one product.
  void _enter(String typed) {
    final hit = byBarcode(ref.read(shelvesProvider), typed);
    if (hit == null) return;
    _clearSearch();
    _open(hit);
  }

  Future<void> _sort(StockSort now) async {
    final sort = await showAppSheet<StockSort>(
      context,
      title: 'Sort by',
      padding: EdgeInsets.zero,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final sort in StockSort.values)
            PanelRow(
              title: sort.label,
              trailing: Icon(
                sort == now ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: sort == now ? context.pal.primaryText : context.pal.muted,
                semanticLabel: sort == now ? 'Chosen' : null,
              ),
              onTap: () => Navigator.pop(context, sort),
            ),
        ],
      ),
    );
    if (sort == null || !mounted) return;
    ref.read(stockViewProvider.notifier).sortBy(sort);
    _toTop();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final all = ref.watch(shelvesProvider);
    final view = ref.watch(stockViewProvider);
    final sold = ref.watch(unitsSoldProvider);
    final shown = arrangeStock(all, view, now: now, query: _query, sold: sold);
    final searching = _query.trim().isNotEmpty;
    // Another screen can open this one on what it talks about.
    ref.listen(stockViewProvider.select((v) => v.filter), (_, _) => _toTop());

    return AppPage(
      title: 'Stock',
      controller: _scroll,
      actions: [
        RoundButton(
          icon: Icons.add_rounded,
          label: 'Add a product',
          onTap: () => context.push<void>(Paths.newProduct).ignore(),
        ),
        const NoticeBell(),
      ],
      slivers: [
        PinnedHeaderSliver(
          child: _Finder(
            text: _text,
            onSearch: _search,
            onEnter: _enter,
            filter: view.filter,
            counts: {
              for (final f in StockFilter.values) f: all.where((p) => f.fits(p, now)).length,
            },
            onFilter: ref.read(stockViewProvider.notifier).show,
          ),
        ),
        if (!searching && all.isNotEmpty)
          PageSliver(
            child: SliverToBoxAdapter(
              child: _ToDo(
                filter: view.filter,
                toBuy: toBuy(all, sold, now, coming: ref.watch(onTheWayProvider)).length,
                awaited: ref.watch(awaitedProvider),
                now: now,
              ),
            ),
          ),
        if (shown.isNotEmpty)
          PageSliver(
            top: Gap.s,
            bottom: Gap.xs,
            child: SliverToBoxAdapter(child: _heading(shown, view, now, searching: searching)),
          ),
        if (shown.isEmpty)
          PageSliver(
            top: Gap.xl,
            child: SliverToBoxAdapter(child: _empty(view.filter, all.isEmpty)),
          )
        else
          PageSliver(
            top: 0,
            child: _Shelf(
              // A new filter is a new list, not one in which everything moves.
              key: ValueKey((view, searching)),
              products: shown,
              builder: (context, p) => StockRow(
                product: p,
                now: now,
                onTap: () => _open(p),
                onClear: () => clearExpired(context, ref, {p: p.expiredOn(now)}),
              ),
            ),
          ),
      ],
    );
  }

  Widget _heading(List<Product> shown, StockView view, DateTime now, {required bool searching}) {
    final expired = {
      for (final p in shown)
        if (p.expiredOn(now) case final batches when batches.isNotEmpty) p: batches,
    };
    final many = view.filter == StockFilter.expired && expired.length > 1;
    return Row(
      children: [
        Expanded(
          child: Text(
            count(shown.length, 'product'),
            style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
          ),
        ),
        if (many)
          Pressable(
            onTap: () => clearExpired(context, ref, expired),
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
              child: Text(
                'Remove all',
                style: context.text.labelLarge!.copyWith(color: context.pal.bad),
              ),
            ),
          )
        else if (!searching)
          _SortCapsule(view.sort, onTap: () => _sort(view.sort)),
      ],
    );
  }

  Widget _empty(StockFilter filter, bool firstRun) {
    if (firstRun) {
      return EmptyState(
        art: const Spot(SpotKind.stock),
        title: 'Nothing on the shelves yet',
        body: 'Add what you sell. Customers see it as soon as it is saved.',
        action: 'Add a product',
        onAction: () => context.push<void>(Paths.newProduct).ignore(),
      );
    }
    if (_query.trim().isNotEmpty) {
      final everywhere = filter == StockFilter.all;
      return EmptyState(
        art: const Spot(SpotKind.search),
        title: 'Nothing found',
        body: everywhere
            ? 'Check the spelling, or search by ingredient or barcode.'
            : 'Only looked under "${filter.label}".',
        action: everywhere ? 'Clear the search' : 'Look everywhere',
        onAction: everywhere
            ? _clearSearch
            : () => ref.read(stockViewProvider.notifier).show(StockFilter.all),
      );
    }
    final (title, body) = switch (filter) {
      StockFilter.all => ('Nothing here', ''),
      StockFilter.low => (
        'Enough of everything',
        'A product shows here when it is down to its low-stock level.',
      ),
      StockFilter.out => ('Nothing is sold out', 'Every product on sale has at least one left.'),
      StockFilter.expiring => (
        'Nothing expires soon',
        'Every batch is good for more than $expirySoonDays days.',
      ),
      StockFilter.expired => ('Nothing is expired', 'Every batch on the shelves can be sold.'),
      StockFilter.recalled => ('Nothing is recalled', 'No batch on the shelves was called back.'),
      StockFilter.hidden => (
        'Nothing is hidden',
        'Products you take off sale wait here. Customers do not see them.',
      ),
    };
    return EmptyState(art: const Spot(SpotKind.allDone), title: title, body: body);
  }
}

/// The search box and the filters. They stay in reach however long the list is.
class _Finder extends StatelessWidget {
  const _Finder({
    required this.text,
    required this.onSearch,
    required this.onEnter,
    required this.filter,
    required this.counts,
    required this.onFilter,
  });

  final TextEditingController text;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onEnter;
  final StockFilter filter;
  final Map<StockFilter, int> counts;
  final ValueChanged<StockFilter> onFilter;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.pal.bg,
    child: LayoutBuilder(
      builder: (context, box) => Padding(
        padding: EdgeInsets.symmetric(horizontal: pageInset(box.maxWidth), vertical: Gap.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Gap.s,
          children: [
            SearchPill(
              controller: text,
              hint: 'Name, ingredient or barcode',
              heroTag: null,
              onChanged: onSearch,
              onSubmitted: onEnter,
            ),
            ChoiceChips(
              value: filter,
              onChanged: onFilter,
              options: [
                for (final f in StockFilter.values)
                  // A recall is rare, so there is nothing to choose until there is one.
                  if (f != StockFilter.recalled || f == filter || counts[f] != 0)
                    Choice(f, f.label, badge: counts[f]),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// The ways from the shelves to what they need.
class _ToDo extends StatelessWidget {
  const _ToDo({
    required this.filter,
    required this.toBuy,
    required this.awaited,
    required this.now,
  });

  final StockFilter filter;
  final int toBuy;

  /// Boxes that have yet to come.
  final List<Purchase> awaited;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final buying = switch (filter) {
      StockFilter.all || StockFilter.low || StockFilter.out => true,
      _ => false,
    };
    return Unfold(
      child: !buying
          ? null
          : PanelGroup(
              key: const ValueKey('to do'),
              children: [
                PanelRow(
                  icon: Icons.playlist_add_check_rounded,
                  title: 'Make an order list',
                  subtitle: toBuy == 0
                      ? 'Nothing needs buying today'
                      : '${count(toBuy, 'product')} to buy',
                  onTap: () => openOrderList(context),
                ),
                for (final p in awaited)
                  PanelRow(
                    key: ValueKey(p.id),
                    icon: Icons.inventory_2_outlined,
                    title: 'Unpack the box',
                    subtitle:
                        '${p.number} is on its way, ${count(p.lines.length, 'product')}, '
                        'ordered ${midSentence(dayLabel(p.createdAt, now))}',
                    onTap: () => openBox(context, p.id),
                  ),
                if (filter == StockFilter.all)
                  PanelRow(
                    icon: Icons.grid_view_rounded,
                    title: 'Categories',
                    onTap: () => context.push<void>(Paths.shopCategories).ignore(),
                  ),
              ],
            ),
    );
  }
}

/// The rows. A short list folds up around what leaves it. A long one only builds what shows.
class _Shelf extends StatefulWidget {
  const _Shelf({super.key, required this.products, required this.builder});

  final List<Product> products;
  final Widget Function(BuildContext context, Product product) builder;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  static const _short = 40;

  /// The rows on the first screen, each with its turn. They arrive one after another, and those
  /// further down are in their place already when somebody scrolls to them.
  final _first = <String, int>{};
  bool _opening = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final products = widget.products;
    if (products.length <= _short) {
      return MovingList(items: products, idOf: (p) => p.id, builder: widget.builder, gap: Gap.s);
    }
    final places = {for (final (i, p) in products.indexed) p.id: i};
    return SliverList.builder(
      itemCount: products.length,
      findChildIndexCallback: (key) => key is ValueKey<String> ? places[key.value] : null,
      itemBuilder: (context, i) {
        final p = products[i], row = widget.builder(context, p);
        if (_opening) _first[p.id] = i;
        return Padding(
          key: ValueKey(p.id),
          padding: const EdgeInsets.only(bottom: Gap.s),
          child: _first.containsKey(p.id) ? Arrive(index: _first[p.id]!, child: row) : row,
        );
      },
    );
  }
}

/// Says how the shelves are sorted, and changes it.
class _SortCapsule extends StatelessWidget {
  const _SortCapsule(this.by, {required this.onTap});

  final StockSort by;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: 'Sorted by ${by.label}. Change',
    depth: 0.94,
    shape: const StadiumBorder(),
    child: CapsuleFace(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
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
