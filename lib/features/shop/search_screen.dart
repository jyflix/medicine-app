import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/shelf.dart';
import 'kept.dart';
import 'match.dart';
import 'widgets/ask.dart';
import 'widgets/search_ideas.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_page.dart';

/// Finds products by name, ingredient or what they are for, from the first letter on.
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
  Set<ShelfFilter> _only = const {};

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
    if (next.isEmpty != _query.isEmpty && !Motion.reduced(context)) _enter.forward(from: 0);
    setState(() {
      _query = next;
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
        sliver: _query.isEmpty
            ? SliverToBoxAdapter(child: SearchIdeas(onPick: _type))
            : SliverMainAxisGroup(slivers: _results(context)),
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
                RoundButton(
                  icon: Icons.arrow_back_rounded,
                  label: 'Back',
                  onTap: () => Navigator.maybePop(context),
                ),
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
    if (found.isEmpty && shelves.isEmpty) {
      return [
        PageSliver(
          top: Gap.l,
          child: SliverToBoxAdapter(
            child: EmptyState(
              art: const Spot(SpotKind.search),
              title: 'Nothing found for “$_query”',
              body: 'Check the spelling, or ask the pharmacist whether they can get it for you.',
              action: 'Ask the pharmacist',
              onAction: _ask,
            ),
          ),
        ),
      ];
    }
    final shown = arrange(found, only: _only);
    final close = found.isNotEmpty && !isExact(found.first, _query);
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: side),
              child: ChoiceChips.multi(
                wraps: true,
                options: [for (final f in ShelfFilter.values) Choice(f, f.label)],
                values: _only,
                onChanged: (only) => setState(() => _only = only),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, Gap.s, side, Gap.m),
              child: _Count(shown.length, close: close),
            ),
            for (final shelf in shelves.take(2))
              Padding(
                padding: EdgeInsets.fromLTRB(side, 0, side, Gap.l),
                child: _Shelf(shelf, onOpen: _keep),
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
                  title: 'None of them fit',
                  body: 'The filters hide ${count(found.length, 'product')}.',
                  action: 'Show ${found.length == 1 ? 'it' : 'all ${found.length}'}',
                  onAction: () => setState(() => _only = const {}),
                )
              : AskLine('Not here? Ask the pharmacist', onTap: _ask),
        ),
      ),
    ];
  }
}

/// How many products there are. Says so when a slip had to be forgiven to find them.
class _Count extends StatelessWidget {
  const _Count(this.found, {required this.close});

  final int found;
  final bool close;

  @override
  Widget build(BuildContext context) {
    final words = switch ((close, found)) {
      (false, 1) => ' product',
      (false, _) => ' products',
      (true, 1) => ' close match',
      (true, _) => ' close matches',
    };
    return Semantics(
      liveRegion: true,
      label: '$found$words',
      excludeSemantics: true,
      child: RollingNumber(
        value: found,
        suffix: words,
        style: context.text.titleSmall!.copyWith(color: context.pal.muted),
      ),
    );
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
                Text('See all ${count(size, 'product')}', style: context.text.bodySmall),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.pal.muted),
        ],
      ),
    );
  }
}
