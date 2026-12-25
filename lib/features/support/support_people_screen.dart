import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../admin/widgets/people_facts.dart';
import '../admin/widgets/people_views.dart' show matchesPerson;
import '../admin/widgets/pulse.dart';
import '../admin/widgets/words.dart';
import 'people.dart';

/// Finds a customer while they are on the phone. Whoever waits for something comes first.
class SupportPeopleScreen extends ConsumerStatefulWidget {
  const SupportPeopleScreen({super.key});

  @override
  ConsumerState<SupportPeopleScreen> createState() => _SupportPeopleScreenState();
}

class _SupportPeopleScreenState extends ConsumerState<SupportPeopleScreen> with EveryMinute {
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
    final now = this.now, typed = _search.text.trim();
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
      subtitle: count(customers.length, 'customer'),
      slivers: [
        PageSliver(
          bottom: Gap.xs,
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: context.roomy ? 'Name or phone number' : 'Search',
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
                  title: 'Nobody matches "$typed"',
                  body: 'Try a part of the name, or the last digits of the phone number.',
                  action: 'Clear search',
                  onAction: _clear,
                ),
              ),
            )
          else
            _People(found, now: now)
        else ...[
          if (first.isNotEmpty) ...[
            _head('Waiting for something'),
            _People(first, now: now, numbered: false),
            _head('Everybody'),
          ],
          if (customers.isEmpty)
            const PageSliver(
              child: SliverToBoxAdapter(
                child: EmptyState(
                  art: Spot(SpotKind.team),
                  title: 'No customers yet',
                  body: 'They show here as soon as they sign up.',
                ),
              ),
            )
          else
            _People(customers, now: now),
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
  const _People(this.people, {required this.now, this.numbered = true});

  final List<AppUser> people;
  final DateTime now;

  /// Shows phone numbers.
  final bool numbered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastOrdersProvider);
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
              final u = people[i], ticket = asking[u.id]?.first, order = open[u.id];
              final roomy = context.roomy;
              final tag = ticket != null
                  ? const Tag('Ticket')
                  : u.status == UserStatus.blocked
                  ? const Tag('Blocked', tone: Tone.bad)
                  : null;
              final what = ticket != null
                  ? ticket.subject
                  : order != null
                  ? asLine(whereabouts(order))
                  : u.role == Role.customer
                  ? glanceOf(u, now: now, last: last[u.id], jobs: const [])
                  : '';
              return PanelRow(
                key: ValueKey(u.id),
                leading: roomy ? Avatar(name: u.name, tint: u.tint, online: u.rider?.online) : null,
                title: u.name,
                subtitle: [
                  if (u.role != Role.customer) u.role.label,
                  if (numbered) phoneLabel(u.phone),
                  if (tag != null && !roomy) tag.label,
                  if (what.isNotEmpty) what,
                ].join('\n'),
                trailing: roomy ? tag : null,
                onTap: () => context.push<void>(Paths.supportPerson(u.id)).ignore(),
              );
            },
          ),
        ),
      ),
    );
  }
}
