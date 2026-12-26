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
import '../staff/words.dart';
import 'widgets/approval.dart';

/// Everybody who has an account: customers, riders and the team. Whoever waits for approval
/// comes first.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> with EveryMinute {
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
    final all = ref.watch(peopleProvider), asking = ref.watch(askingProvider);
    final searching = _typed.isNotEmpty;
    // Somebody on the phone gives a number, not the kind of account they have.
    final found = searching
        ? [...asking, ...all].where((u) => matchesPerson(u, _typed)).toList()
        : all.where((u) => PeopleView.of(u) == view).toList();
    return AppPage(
      title: 'People',
      subtitle: count(all.length, 'person', 'people'),
      actions: [
        RoundButton(icon: Icons.person_add_alt_1_rounded, label: 'Add a team member', onTap: _add),
      ],
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: 'Name or phone number',
              heroTag: null,
              onChanged: (typed) => setState(() => _typed = typed.trim()),
            ),
          ),
        ),
        if (!searching)
          PageSliver(
            top: Gap.l,
            bottom: Gap.m,
            child: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AskingPanel(now: now),
                  CapsuleTabs<PeopleView>(
                    options: [
                      for (final v in PeopleView.values)
                        Choice(v, v.label, badge: all.where((u) => PeopleView.of(u) == v).length),
                    ],
                    value: view,
                    onChanged: ref.read(peopleViewProvider.notifier).show,
                  ),
                ],
              ),
            ),
          ),
        if (found.isEmpty)
          PageSliver(
            child: SliverToBoxAdapter(
              child: _Nobody(view, typed: _typed, onClear: _clear, onAdd: _add),
            ),
          )
        else
          PageSliver(
            top: searching ? Gap.l : Gap.s,
            child: _People(found, now: now, mixed: searching),
          ),
        if (!searching && view != PeopleView.customers && found.isNotEmpty)
          PageSliver(
            top: Gap.l,
            child: SliverToBoxAdapter(
              child: CapsuleButton(
                label: view == PeopleView.riders ? 'Add a rider' : 'Add a team member',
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

/// The list as one panel. It may be hundreds long, so it is built as it scrolls by.
class _People extends ConsumerWidget {
  const _People(this.people, {required this.now, required this.mixed});

  final List<AppUser> people;
  final DateTime now;

  /// Customers, riders and the team in one list.
  final bool mixed;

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
            final glance = glanceOf(
              u,
              now: now,
              last: last[u.id],
              jobs: jobs[u.id] ?? const <Order>[],
            );
            return PanelRow(
              key: ValueKey(u.id),
              leading: rowFace(context, name: u.name, tint: u.tint, online: u.rider?.online),
              title: u.name,
              subtitle: [
                phoneLabel(u.phone),
                if (mixed && u.role.label != glance)
                  '${u.role.label}, ${asPart(glance)}'
                else
                  glance,
                if (u.status == UserStatus.blocked && !context.roomy) 'Blocked',
              ].join('\n'),
              trailing: switch (u.status) {
                UserStatus.blocked when context.roomy => const Tag('Blocked', tone: Tone.bad),
                UserStatus.pending when context.roomy => const Tag('Waiting', tone: Tone.warn),
                _ => null,
              },
              onTap: () => context.push<void>(Paths.adminPerson(u.id)).ignore(),
            );
          },
        ),
      ),
    );
  }
}

class _Nobody extends StatelessWidget {
  const _Nobody(this.view, {required this.typed, required this.onClear, required this.onAdd});

  final PeopleView view;
  final String typed;
  final VoidCallback onClear, onAdd;

  @override
  Widget build(BuildContext context) => typed.isNotEmpty
      ? EmptyState(
          art: const Spot(SpotKind.search),
          title: 'Nobody matches "$typed"',
          body: 'Try a part of the name, or the last digits of the phone number.',
          action: 'Clear search',
          onAction: onClear,
        )
      : switch (view) {
          PeopleView.customers => const EmptyState(
            art: Spot(SpotKind.team),
            title: 'No customers yet',
            body: 'They show here as soon as they sign up.',
          ),
          PeopleView.riders => EmptyState(
            art: const Spot(SpotKind.team),
            title: 'No riders yet',
            body: 'Riders can sign up in the app, or you add them here.',
            action: 'Add a rider',
            onAction: onAdd,
          ),
          PeopleView.staff => EmptyState(
            art: const Spot(SpotKind.team),
            title: 'Nobody in the team yet',
            body: 'Add whoever works at the counter or answers customers.',
            action: 'Add a team member',
            onAction: onAdd,
          ),
        };
}
