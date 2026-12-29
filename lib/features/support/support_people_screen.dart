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
import 'tickets.dart';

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
                  body: 'Try a name or phone',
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
              final u = people[i], ticket = asking[u.id]?.first;
              final order = ticket == null ? open[u.id] : null;
              final what = !busy
                  ? null
                  : ticket?.subject ?? (order == null ? null : asLine(whereabouts(order)));
              return PanelRow(
                key: ValueKey(u.id),
                leading: rowFace(context, name: u.name, tint: u.tint, online: u.rider?.online),
                title: u.name,
                subtitle:
                    what ??
                    [if (u.role != Role.customer) u.role.label, phoneLabel(u.phone)].join(', '),
                trailing: u.status == UserStatus.blocked
                    ? const Tag('Blocked', tone: Tone.bad)
                    : busy
                    ? _sign(context, ticket, order)
                    : null,
                onTap: () => context.push<void>(Paths.supportPerson(u.id)).ignore(),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Tells tickets and orders apart at a glance, and those who wait for an answer from the rest.
  Widget? _sign(BuildContext context, ChatThread? ticket, Order? order) {
    final pal = context.pal, waits = ticket?.waitingSince != null;
    final icon = ticket == null ? order?.status.icon : Icons.forum_rounded;
    if (icon == null) return null;
    return IconWell(
      icon,
      size: 36,
      color: waits ? pal.warnSoft : null,
      ink: waits ? pal.warn : null,
    );
  }
}
