import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/ask.dart' show askPharmacist;
import '../common/shelf.dart';
import 'kept.dart';
import 'widgets/search_ideas.dart';
import 'widgets/search_news.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// Finds products by name, brand, ingredient or what they are for, from the first letter on.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.query = ''});

  /// Already typed when it opens. Empty brings up the keyboard.
  final String query;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> with SingleTickerProviderStateMixin {
  late final _text = TextEditingController(text: widget.query)..addListener(_look);
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// Fades in the ideas or the results whenever one makes way for the other.
  late final _enter = AnimationController(vsync: this, duration: Motion.base, value: 1);

  late String _query = widget.query.trim();
  late bool _asks = _asksFor(_query);
  Set<ShelfFilter> _only = const {};

  /// Whether there is something to look for yet. "Medicine for" is only the beginning.
  static bool _asksFor(String query) =>
      query.isNotEmpty && (wordsLookedFor(query).isNotEmpty || helpFor(query) != null);

  /// Another link into the search may be followed while the page is open.
  @override
  void didUpdateWidget(SearchScreen old) {
    super.didUpdateWidget(old);
    if (widget.query != old.query) _type(widget.query);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    _enter.dispose();
    super.dispose();
  }

  void _look() {
    final next = _text.text.trim();
    if (next == _query) return;
    final asks = _asksFor(next);
    if (asks != _asks && !Motion.reduced(context)) _enter.forward(from: 0);
    setState(() {
      _query = next;
      _asks = asks;
      if (next.isEmpty) _only = const {};
    });
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  /// Types [words] for the person and puts the keyboard away, so the results have room.
  void _type(String words) {
    _text.value = TextEditingValue(
      text: words,
      selection: TextSelection.collapsed(offset: words.length),
    );
    _focus.unfocus();
  }

  /// Only searches that led somewhere are worth keeping.
  void _keep() => ref.read(recentSearchesProvider.notifier).add(_query);

  void _ask() =>
      askPharmacist(context, ref, subject: _query, text: 'Do you have $_query?').ignore();

  @override
  Widget build(BuildContext context) => ShopPage(
    controller: _scroll,
    header: _header,
    slivers: [
      SliverFadeTransition(
        opacity: _enter,
        sliver: _asks
            ? SliverMainAxisGroup(slivers: _results(context))
            : SliverToBoxAdapter(child: SearchIdeas(onPick: _type)),
      ),
    ],
  );

  Widget _header(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final height = top + math.max(ShopBar.height, ShopBar.pill(context) + 12);
    final words = searchWords(context);
    return SliverPersistentHeader(
      pinned: true,
      delegate: ShrinkingHeader(
        open: height,
        shut: height,
        builder: (context, t, _) => DecoratedBox(
          decoration: ShopBar.fill(context.pal, t),
          child: Padding(
            padding: EdgeInsets.fromLTRB(ShopBar.side(width), top, pageInset(width), 4),
            child: Row(
              spacing: Gap.s,
              children: [
                WayBack(() => Navigator.maybePop(context)),
                Expanded(
                  child: SearchPill(
                    controller: _text,
                    focusNode: _focus,
                    autofocus: widget.query.isEmpty,
                    hint: words.hint,
                    examples: words.examples,
                    onSubmitted: (_) {
                      if (ref.read(foundProvider(_query)).isNotEmpty) _keep();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _results(BuildContext context) {
    final found = ref.watch(foundProvider(_query));
    final shelves = ref.watch(shelvesFoundProvider(_query));
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final help = helpFor(_query);
    final first = SliverToBoxAdapter(
      child: Unfold(
        child: help == null
            ? null
            : Padding(
                key: ValueKey(help.number),
                padding: EdgeInsets.fromLTRB(side, Gap.s, side, Gap.l),
                child: HelpNow(help),
              ),
      ),
    );
    if (found.isEmpty && shelves.isEmpty) {
      return [
        first,
        // With somebody to call, that is the one thing to do here.
        if (help == null)
          PageSliver(
            top: Gap.l,
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: const Spot(SpotKind.search),
                title: 'No results for “$_query”',
                body: 'The pharmacist can find it or order it for you.',
                action: 'Ask the pharmacist',
                onAction: _ask,
              ),
            ),
          ),
      ];
    }
    final kids = ShelfFilter.forChild.parts(found);
    final shown = arrange(found, only: kids ? _only : _only.difference({ShelfFilter.forChild}));
    ChoiceChips<ShelfFilter> chips(Iterable<ShelfFilter> filters) => ChoiceChips.multi(
      wraps: true,
      options: [for (final f in filters) Choice(f, f.label)],
      values: _only,
      onChanged: (only) => setState(() => _only = only),
    );
    return [
      first,
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Row(
                children: [
                  // "For children" shows only where it tells some from others, and then it comes
                  // first.
                  Stretch(
                    alignment: Alignment.centerLeft,
                    child: kids
                        ? Padding(
                            padding: const EdgeInsets.only(right: Gap.s),
                            child: chips(const [ShelfFilter.forChild]),
                          )
                        : const SizedBox.shrink(),
                  ),
                  chips(const [ShelfFilter.inStock, ShelfFilter.noRx, ShelfFilter.onOffer]),
                ],
              ),
            ),
            for (final shelf in shelves.take(2))
              Padding(
                padding: EdgeInsets.fromLTRB(side, Gap.m, side, 0),
                child: _Shelf(shelf, onOpen: _keep),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, Gap.m, side, Gap.l),
              child: ResultLine(shown, query: _query, onAsk: _ask),
            ),
          ],
        ),
      ),
      PageSliver(
        top: 0,
        child: ShelfList(products: shown, query: _query, onUse: _keep),
      ),
      PageSliver(
        top: 0,
        child: SliverToBoxAdapter(
          child: shown.isEmpty && found.isNotEmpty
              ? EmptyState(
                  title: 'No matches',
                  body: 'The filters hide ${count(found.length, 'product')}.',
                  action: 'Clear filters',
                  onAction: () => setState(() => _only = const {}),
                )
              : Center(child: AskCapsule(onTap: _ask)),
        ),
      ),
    ];
  }
}

/// A whole category that goes by the name that was typed.
class _Shelf extends ConsumerWidget {
  const _Shelf(this.category, {required this.onOpen});

  final Category category;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(inCategoryProvider(category.id).select((all) => all.length));
    return Panel(
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      label: 'Everything in ${category.name}, ${count(size, 'product')}',
      onTap: () {
        onOpen();
        context.push<void>(Paths.category(category.id)).ignore();
      },
      child: Row(
        children: [
          CategoryArt(category.art, tint: Color(category.tint), size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category.name, style: context.text.titleMedium),
                Text(count(size, 'product'), style: context.text.bodySmall),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.pal.muted),
        ],
      ),
    );
  }
}
