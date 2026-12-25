import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import 'widgets/care_row.dart';
import 'widgets/history.dart';
import 'widgets/living_panel.dart';
import 'widgets/share_list.dart';

/// Every reminder by the person it is for, how well they were kept, and the list to share.
class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminders = ref.watch(remindersProvider);
    final me = ref.watch(meProvider);
    final groups = me == null ? const <Person, List<Reminder>>{} : byPerson(me, reminders);
    final named = groups.length > 1 || groups.keys.any((p) => !p.isMe);
    final longest = CareRow.longestWord(reminders.map((r) => r.medicine));
    void add() => context.push<void>(Paths.newReminder).ignore();
    void share(BuildContext context) => shareReminders(context, ref).ignore();

    return EveryMinute<DateTime>(
      read: dayOf,
      builder: (context, today) => AppPage(
        title: 'Reminders',
        actions: [
          if (reminders.isNotEmpty)
            Builder(
              builder: (context) => RoundButton(
                icon: Icons.ios_share_rounded,
                label: 'Share this list',
                onTap: () => share(context),
              ),
            ),
        ],
        bottom: reminders.isEmpty
            ? null
            : CapsuleButton(label: 'Add a reminder', icon: Icons.add_rounded, onPressed: add),
        slivers: reminders.isEmpty
            ? [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    art: const Spot(SpotKind.reminders, size: 190),
                    title: 'No reminders yet',
                    body: 'Add a medicine with its times, and this phone reminds you.',
                    action: 'Add a medicine',
                    onAction: add,
                  ),
                ),
              ]
            : [
                for (final (i, MapEntry(key: person, value: own)) in groups.entries.indexed) ...[
                  if (named)
                    PageSliver(
                      key: ValueKey('${person.id} is'),
                      top: i == 0 ? Gap.s : Gap.xl,
                      child: SliverToBoxAdapter(
                        child: Arrive(index: i, child: _PersonTitle(person, me!)),
                      ),
                    ),
                  PageSliver(
                    key: ValueKey('${person.id} takes'),
                    top: named ? Gap.m : Gap.s,
                    child: SliverToBoxAdapter(
                      child: Arrive(
                        index: i,
                        child: LivingPanel(
                          rows: [
                            for (final r in own)
                              _ReminderRow(r, today: today, alike: longest, key: ValueKey(r.id)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                PageSliver(
                  top: Gap.xl,
                  child: SliverToBoxAdapter(
                    child: Arrive(
                      index: groups.length,
                      child: History(today: today),
                    ),
                  ),
                ),
                PageSliver(
                  top: Gap.xl,
                  bottom: Gap.s,
                  child: SliverToBoxAdapter(
                    child: PanelGroup(
                      children: [
                        Builder(
                          builder: (context) => PanelRow(
                            icon: Icons.ios_share_rounded,
                            title: 'Share this list',
                            subtitle:
                                'Medicines, doses and times as text, for a doctor or a relative.',
                            onTap: () => share(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
      ),
    );
  }
}

class _PersonTitle extends StatelessWidget {
  const _PersonTitle(this.person, this.me);

  final Person person;
  final AppUser me;

  @override
  Widget build(BuildContext context) {
    final relation = me.patients.where((p) => p.id == person.id).firstOrNull?.relation ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        spacing: 12,
        children: [
          ExcludeSemantics(
            child: Avatar(name: person.name, tint: person.tint, size: 36),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  text: person.isMe ? 'You' : person.name,
                  children: [
                    if (relation.isNotEmpty)
                      TextSpan(text: '  $relation', style: context.text.bodySmall),
                  ],
                ),
                style: context.text.titleLarge,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReminderRow extends ConsumerWidget {
  const _ReminderRow(this.reminder, {super.key, required this.today, required this.alike});

  final Reminder reminder;
  final DateTime today;
  final String alike;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = reminder, over = r.endsOn?.isBefore(today) ?? false;
    return CareRow(
      picture: AnimatedOpacity(
        opacity: r.active && !over ? 1 : 0.45,
        duration: Motion.base,
        child: MedicineArt.reminder(r, size: 46),
      ),
      alike: alike,
      title: r.medicine,
      subtitle: [
        scheduleWords(r),
        doseWords(r),
        if (standing(r, today) case final words when words.isNotEmpty) words,
      ].join('\n'),
      onTap: () => context.push<void>(Paths.reminder(r.id)).ignore(),
      room: 60,
      // A reminder that is over has nothing to pause. Its page can start it again.
      control: over
          ? null
          : CapsuleSwitch(
              label: '${r.medicine} reminders',
              value: r.active,
              onChanged: (on) => ref.read(apiProvider).saveReminder(r.copyWith(active: on)),
            ),
    );
  }
}
