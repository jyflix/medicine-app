import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import 'match.dart';
import 'shelf.dart';
import 'widgets/ask.dart';
import 'widgets/capsule_face.dart';
import 'widgets/glide.dart';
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
            ? SliverToBoxAdapter(child: _Ideas(onPick: _type))
            : SliverMainAxisGroup(slivers: _results(context)),
      ),
    ],
  );

  Widget _header(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final height = top + math.max(ShopBar.height, ShopBar.pill(context) + 8);
    return SliverPersistentHeader(
      pinned: true,
      delegate: ShrinkingHeader(
        open: height,
        shut: height,
        builder: (context, t, _) => DecoratedBox(
          decoration: ShopBar.fill(context.pal, t),
          child: Padding(
            padding: EdgeInsets.fromLTRB(ShopBar.side(width), top, pageInset(width), 0),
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
                    hint: 'Search for',
                    examples: searchExamples,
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

/// Take turns in the empty search box, here and on the home page.
const searchExamples = ['paracetamol', 'cough syrup', 'vitamin C', 'bandages', 'ORS'];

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

// ── Before anything is typed ────────────────────────────────────────────────

/// Words people come in with. Those that would find nothing are left out.
const _needs = [
  ('Fever', Icons.thermostat_rounded),
  ('Cough', Icons.air_rounded),
  ('Cold', Icons.ac_unit_rounded),
  ('Headache', Icons.bolt_rounded),
  ('Acidity', Icons.local_fire_department_rounded),
  ('First aid', Icons.medical_services_rounded),
  ('Loose motion', Icons.water_drop_rounded),
  ('Sore throat', Icons.mic_rounded),
  ('Dehydration', Icons.local_drink_rounded),
  ('Diabetes', Icons.bloodtype_rounded),
];

/// What this person searched for before, and what most people come in for.
class _Ideas extends ConsumerWidget {
  const _Ideas({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentSearchesProvider);
    final keeper = ref.read(recentSearchesProvider.notifier);
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final needs = [
      for (final need in _needs)
        if (ref.watch(foundProvider(need.$1)).isNotEmpty) need,
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Unfold(
            child: recent.isEmpty
                ? null
                : Column(
                    key: const ValueKey('recent'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionTitle('Searched before', action: 'Clear', onAction: keeper.clear),
                      AnimatedSize(
                        duration: Motion.reduced(context) ? Duration.zero : Motion.base,
                        curve: Motion.out,
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: Gap.s,
                            children: [
                              for (final words in recent)
                                Glide(
                                  key: ValueKey(words),
                                  child: _Recent(
                                    words,
                                    onTap: () => onPick(words),
                                    onRemove: () => keeper.remove(words),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: Gap.l),
                    ],
                  ),
          ),
          const SectionTitle('What is it for?'),
          const SizedBox(height: Gap.s),
          Wrap(
            spacing: Gap.s,
            children: [
              for (final (i, (words, icon)) in needs.indexed)
                Arrive(
                  index: i,
                  child: _Need(words, icon: icon, onTap: () => onPick(words)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Need extends StatelessWidget {
  const _Need(this.words, {required this.icon, required this.onTap});

  final String words;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: words,
    depth: 0.94,
    shape: const StadiumBorder(),
    child: CapsuleFace(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Icon(icon, size: 19, color: context.pal.primaryText),
            Flexible(child: Text(words, style: context.text.titleSmall)),
          ],
        ),
      ),
    ),
  );
}

/// An earlier search: tap the words to do it again, or the cross to forget it.
class _Recent extends StatelessWidget {
  const _Recent(this.words, {required this.onTap, required this.onRemove});

  final String words;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => CapsuleFace(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Pressable(
            onTap: onTap,
            label: 'Search for $words again',
            depth: 0.96,
            shape: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    words,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall,
                  ),
                ),
              ),
            ),
          ),
        ),
        Pressable(
          onTap: onRemove,
          label: 'Forget $words',
          depth: 0.86,
          shape: const CircleBorder(),
          child: SizedBox.square(
            dimension: 48,
            child: Icon(Icons.close_rounded, size: 18, color: context.pal.muted),
          ),
        ),
      ],
    ),
  );
}
