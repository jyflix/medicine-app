import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import '../common/one_line.dart';
import 'widgets/care_row.dart';
import 'widgets/history.dart';
import 'widgets/letters.dart';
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
    void add() => context.push<void>(Paths.newReminder).ignore();

    return EveryMinute<DateTime>(
      read: dayOf,
      builder: (context, today) => AppPage(
        title: 'Reminders',
        actions: [
          if (reminders.isNotEmpty)
            Builder(
              builder: (context) => RoundButton(
                icon: Icons.ios_share_rounded,
                label: 'Share list',
                onTap: () => shareReminders(context, ref).ignore(),
              ),
            ),
        ],
        bottom: reminders.isEmpty
            ? null
            : CapsuleButton(label: 'Add reminder', icon: Icons.add_rounded, onPressed: add),
        slivers: reminders.isEmpty
            ? [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    art: const Spot(SpotKind.reminders, size: 190),
                    title: 'No reminders yet',
                    body: 'Get reminded of every dose',
                    action: 'Add reminder',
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
                        child: Arrive(index: i, child: _PersonTitle(person)),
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
                            for (final r in own) _ReminderRow(r, today: today, key: ValueKey(r.id)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                PageSliver(
                  top: Gap.xl,
                  bottom: Gap.s,
                  child: SliverToBoxAdapter(
                    child: Arrive(
                      index: groups.length,
                      child: History(today: today),
                    ),
                  ),
                ),
              ],
      ),
    );
  }
}

class _PersonTitle extends StatelessWidget {
  const _PersonTitle(this.person);

  final Person person;

  @override
  Widget build(BuildContext context) => Padding(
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
            child: Text(person.isMe ? 'You' : person.name, style: context.text.titleLarge),
          ),
        ),
      ],
    ),
  );
}

/// A medicine with its times, and a switch that pauses it. One that runs low says for how many
/// days it still lasts.
class _ReminderRow extends ConsumerWidget {
  const _ReminderRow(this.reminder, {super.key, required this.today});

  final Reminder reminder;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = reminder, over = r.endsOn?.isBefore(today) ?? false, runs = r.active && !over;
    final small = context.text.bodySmall!, note = standing(r, today);
    return CareRow(
      picture: AnimatedOpacity(
        opacity: runs ? 1 : 0.45,
        duration: Motion.base,
        child: MedicineArt.reminder(r, size: 48),
      ),
      title: r.medicine,
      quiet: !runs,
      under: [
        OneLine(wholeTimes(note.isEmpty ? rhythmWords(r) : note), style: small, least: 1),
        if (runs && r.needsRefill)
          Text(
            lastsWords(r),
            style: small.copyWith(color: context.pal.warn, fontWeight: FontWeight.w600),
          ),
      ],
      onTap: () => context.push<void>(Paths.reminder(r.id)).ignore(),
      // A reminder that is over has nothing to pause. Its page can start it again.
      control: over
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: Gap.xs, right: CareRow.side),
              child: CapsuleSwitch(
                label: '${r.medicine} reminders',
                value: r.active,
                onChanged: (on) => ref.read(apiProvider).saveReminder(r.copyWith(active: on)),
              ),
            ),
    );
  }
}
