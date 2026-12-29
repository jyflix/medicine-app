import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/moving_list.dart';
import '../staff/notice_bell.dart';
import '../staff/sales_figures.dart' show expirySoonDays;
import '../staff/shelves.dart';
import 'widgets/chip_button.dart';
import 'widgets/clear_expired.dart';
import 'widgets/stock_row.dart';
import 'widgets/stock_tools.dart';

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
          label: 'Add product',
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
              child: StockTools(
                filter: view.filter,
                toBuy: toBuy(all, sold, now, coming: ref.watch(onTheWayProvider)).length,
                awaited: ref.watch(awaitedProvider),
              ),
            ),
          ),
        if (shown.isNotEmpty)
          PageSliver(
            top: Gap.s,
            bottom: Gap.s,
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
          CapsuleButton(
            label: 'Remove all',
            tone: ButtonTone.danger,
            small: true,
            expand: false,
            celebrate: false,
            onPressed: () => clearExpired(context, ref, expired),
          )
        else if (!searching)
          ChipButton(
            icon: Icons.swap_vert_rounded,
            label: view.sort.label,
            spoken: 'Sorted by ${view.sort.label}. Change',
            onTap: () => _sort(view.sort),
          ),
      ],
    );
  }

  Widget _empty(StockFilter filter, bool firstRun) {
    if (firstRun) {
      return EmptyState(
        art: const Spot(SpotKind.stock),
        title: 'No products yet',
        body: 'Add what you sell',
        action: 'Add product',
        onAction: () => context.push<void>(Paths.newProduct).ignore(),
      );
    }
    if (_query.trim().isNotEmpty) {
      final everywhere = filter == StockFilter.all;
      return EmptyState(
        art: const Spot(SpotKind.search),
        title: 'No products found',
        body: everywhere ? 'Check the spelling' : 'Only searched in ${filter.label}',
        action: everywhere ? 'Clear search' : 'Search all',
        onAction: everywhere
            ? _clearSearch
            : () => ref.read(stockViewProvider.notifier).show(StockFilter.all),
      );
    }
    return EmptyState(
      art: const Spot(SpotKind.allDone),
      title: switch (filter) {
        StockFilter.all => 'No products yet',
        StockFilter.low => 'Nothing is low',
        StockFilter.out => 'Nothing is out of stock',
        StockFilter.expiring => 'Nothing expires in $expirySoonDays days',
        StockFilter.expired => 'Nothing is expired',
        StockFilter.recalled => 'No recalls',
        StockFilter.hidden => 'No hidden products',
      },
    );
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
              hint: context.roomy ? 'Search or scan' : 'Search',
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
      return MovingList(items: products, idOf: (p) => p.id, builder: widget.builder);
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
          padding: const EdgeInsets.only(bottom: Gap.m),
          child: _first.containsKey(p.id) ? Arrive(index: _first[p.id]!, child: row) : row,
        );
      },
    );
  }
}
