import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../staff/people_facts.dart';
import '../staff/people_views.dart';
import '../staff/pulse.dart';
import '../staff/row_face.dart';
import 'widgets/approval.dart';

/// Everybody who has an account: customers, riders and the team. Whoever waits for approval
/// comes first.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> with MinutePage {
  final _search = TextEditingController();
  String _typed = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    _search.clear();
    setState(() => _typed = '');
  }

  void _add() => context.push<void>(Paths.newStaff).ignore();

  @override
  Widget build(BuildContext context) {
    final now = this.now, view = ref.watch(peopleViewProvider);
    final all = ref.watch(peopleProvider), searching = _typed.isNotEmpty;
    // Somebody on the phone gives a number, not the kind of account they have.
    final found = searching
        ? [...ref.watch(askingProvider), ...all].where((u) => matchesPerson(u, _typed)).toList()
        : all.where((u) => PeopleView.of(u) == view).toList();
    return AppPage(
      title: 'People',
      actions: [RoundButton(icon: Icons.person_add_alt_1_rounded, label: 'Add staff', onTap: _add)],
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: 'Search people',
              heroTag: null,
              onChanged: (typed) => setState(() => _typed = typed.trim()),
            ),
          ),
        ),
        if (!searching)
          PageSliver(
            top: Gap.l,
            bottom: 0,
            child: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ApprovalsPanel(),
                  CapsuleTabs<PeopleView>(
                    options: [for (final v in PeopleView.values) Choice(v, v.label)],
                    value: view,
                    onChanged: ref.read(peopleViewProvider.notifier).show,
                  ),
                ],
              ),
            ),
          ),
        if (found.isEmpty)
          PageSliver(
            top: Gap.l,
            child: SliverToBoxAdapter(
              child: _Nobody(view, searching: searching, onClear: _clear, onAdd: _add),
            ),
          )
        else ...[
          PageSliver(
            top: Gap.l,
            bottom: Gap.s,
            child: SliverToBoxAdapter(child: _Head(found, view: searching ? null : view)),
          ),
          PageSliver(
            top: 0,
            child: _People(found, now: now, typed: _typed),
          ),
        ],
        if (!searching && view != PeopleView.customers && found.isNotEmpty)
          PageSliver(
            top: Gap.l,
            child: SliverToBoxAdapter(
              child: CapsuleButton(
                label: view == PeopleView.riders ? 'Add rider' : 'Add staff',
                icon: Icons.person_add_alt_1_rounded,
                tone: ButtonTone.soft,
                onPressed: _add,
              ),
            ),
          ),
      ],
    );
  }
}

/// How many people the list has, and how many of the riders are at work.
class _Head extends StatelessWidget {
  const _Head(this.people, {required this.view});

  final List<AppUser> people;

  /// Null for what a search has found.
  final PeopleView? view;

  @override
  Widget build(BuildContext context) {
    final onDuty = people.where((u) => u.isActive && (u.rider?.online ?? false)).length;
    final words = switch (view) {
      PeopleView.customers => count(people.length, 'customer'),
      PeopleView.riders => count(people.length, 'rider'),
      PeopleView.staff => '${people.length} staff',
      null => count(people.length, 'result'),
    };
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            Expanded(child: Text(words, style: context.text.titleMedium)),
            if (view == PeopleView.riders) Text('$onDuty on duty', style: context.text.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// The list as one panel. It may be hundreds long, so it is built as it scrolls by.
class _People extends ConsumerWidget {
  const _People(this.people, {required this.now, required this.typed});

  final List<AppUser> people;
  final DateTime now;

  /// What somebody searched for. It finds customers, riders and the team in one list.
  final String typed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastOrdersProvider);
    final jobs = {for (final duty in ref.watch(ridersOnDutyProvider)) duty.rider.id: duty.jobs};
    return DecoratedSliver(
      decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.large),
      sliver: SliverPadding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        sliver: SliverList.separated(
          itemCount: people.length,
          separatorBuilder: (_, _) => const Divider(indent: 18, endIndent: 18),
          itemBuilder: (context, i) {
            final u = people[i];
            return PanelRow(
              key: ValueKey(u.id),
              leading: rowFace(context, name: u.name, tint: u.tint, online: u.rider?.online),
              title: u.name,
              subtitle: typed.isNotEmpty
                  ? _foundBy(u)
                  : glanceOf(u, now: now, last: last[u.id], jobs: jobs[u.id] ?? const <Order>[]),
              trailing: standingOf(u),
              onTap: () => context.push<void>(Paths.adminPerson(u.id)).ignore(),
            );
          },
        ),
      ),
    );
  }

  /// Who somebody is. When it was not their name that matched, then what did.
  String _foundBy(AppUser u) {
    final words = typed.toLowerCase(), email = u.email ?? '';
    if (u.name.toLowerCase().contains(words)) return u.role.label;
    return email.toLowerCase().contains(words) ? email : phoneLabel(u.phone);
  }
}

class _Nobody extends StatelessWidget {
  const _Nobody(this.view, {required this.searching, required this.onClear, required this.onAdd});

  final PeopleView view;
  final bool searching;
  final VoidCallback onClear, onAdd;

  @override
  Widget build(BuildContext context) => searching
      ? EmptyState(
          art: const Spot(SpotKind.search),
          title: 'No results',
          body: 'Try a name or phone number',
          action: 'Clear search',
          onAction: onClear,
        )
      : switch (view) {
          PeopleView.customers => const EmptyState(
            art: Spot(SpotKind.team),
            title: 'No customers yet',
          ),
          PeopleView.riders => EmptyState(
            art: const Spot(SpotKind.team),
            title: 'No riders yet',
            action: 'Add rider',
            onAction: onAdd,
          ),
          PeopleView.staff => EmptyState(
            art: const Spot(SpotKind.team),
            title: 'No staff yet',
            action: 'Add staff',
            onAction: onAdd,
          ),
        };
}
