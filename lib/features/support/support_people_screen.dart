import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart' show phoneLabel;
import '../../core/kit.dart';
import '../staff/people_views.dart' show matchesPerson;
import '../staff/row_face.dart';
import '../staff/words.dart';
import 'people.dart';

/// Finds a customer while they are on the phone. Whoever waits for something comes first.
class SupportPeopleScreen extends ConsumerStatefulWidget {
  const SupportPeopleScreen({super.key});

  @override
  ConsumerState<SupportPeopleScreen> createState() => _SupportPeopleScreenState();
}

class _SupportPeopleScreenState extends ConsumerState<SupportPeopleScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    _search.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final typed = _search.text.trim();
    final all = ref.watch(askersProvider);
    final asking = ref.watch(unsolvedOfProvider), waiting = ref.watch(openOrderOfProvider);
    final customers = [...all.where((u) => u.role == Role.customer)];
    bool busy(AppUser u) => asking.containsKey(u.id) || waiting.containsKey(u.id);
    // A rider or somebody at the counter only shows while they wait for an answer, or when
    // somebody looks for them.
    final first = [
      ...all.where((u) => asking.containsKey(u.id)),
      ...customers.where((u) => !asking.containsKey(u.id) && busy(u)),
    ];
    final found = [...all.where((u) => matchesPerson(u, typed))];
    return AppPage(
      title: 'Customers',
      slivers: [
        PageSliver(
          bottom: Gap.xs,
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: context.roomy ? 'Search customers' : 'Search',
              heroTag: null,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (typed.isNotEmpty)
          if (found.isEmpty)
            PageSliver(
              child: SliverToBoxAdapter(
                child: EmptyState(
                  art: const Spot(SpotKind.search),
                  title: 'No results',
                  body: 'Try a name or a phone number',
                  action: 'Clear search',
                  onAction: _clear,
                ),
              ),
            )
          else
            _People(found)
        else ...[
          if (first.isNotEmpty) ...[
            _head('Active'),
            _People(first, busy: true),
            _head('All customers'),
          ],
          if (customers.isEmpty)
            const PageSliver(
              child: SliverToBoxAdapter(
                child: EmptyState(art: Spot(SpotKind.team), title: 'No customers yet'),
              ),
            )
          else
            _People(customers),
        ],
      ],
    );
  }

  Widget _head(String title) => PageSliver(
    top: Gap.l,
    child: SliverToBoxAdapter(child: SectionTitle(title)),
  );
}

/// People as one panel. It may be hundreds long, so it is built as it scrolls by.
class _People extends ConsumerWidget {
  const _People(this.people, {this.busy = false});

  final List<AppUser> people;

  /// Says what they wait for instead of their phone number.
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asking = ref.watch(unsolvedOfProvider), open = ref.watch(openOrderOfProvider);
    return PageSliver(
      top: Gap.m,
      child: DecoratedSliver(
        decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.large),
        sliver: SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          sliver: SliverList.separated(
            itemCount: people.length,
            separatorBuilder: (_, _) => const Divider(indent: 18, endIndent: 18),
            itemBuilder: (context, i) {
              final u = people[i], order = open[u.id];
              final what = !busy
                  ? null
                  : asking[u.id]?.first.subject ??
                        (order == null ? null : asLine(whereabouts(order)));
              return PanelRow(
                key: ValueKey(u.id),
                leading: rowFace(context, name: u.name, tint: u.tint, online: u.rider?.online),
                title: u.name,
                subtitle: [
                  if (u.role != Role.customer) u.role.label,
                  what ?? phoneLabel(u.phone),
                ].join(', '),
                trailing: u.status == UserStatus.blocked
                    ? const Tag('Blocked', tone: Tone.bad)
                    : null,
                onTap: () => context.push<void>(Paths.supportPerson(u.id)).ignore(),
              );
            },
          ),
        ),
      ),
    );
  }
}
