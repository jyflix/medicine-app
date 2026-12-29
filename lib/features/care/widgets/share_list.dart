import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';

/// Gives somebody the current medicines as plain text. With reminders for several people it
/// first asks whose, because a doctor needs one list and a relative perhaps all of them.
Future<void> shareReminders(BuildContext context, WidgetRef ref) async {
  final me = ref.read(meProvider), today = dayOf(ref.read(clockProvider)());
  if (me == null) return;
  final lists = byPerson(
    me,
    ref.read(remindersProvider).where((r) => r.active && !(r.endsOn?.isBefore(today) ?? false)),
  );
  if (lists.isEmpty) {
    Toast.show(context, 'All reminders are paused', tone: Tone.warn);
    return;
  }
  var chosen = lists.keys.toList();
  if (lists.length > 1) {
    final picked = await showAppSheet<List<Person>>(
      context,
      title: 'Share medicines',
      builder: (context) => _Whose(chosen),
    );
    if (picked == null || !context.mounted) return;
    chosen = picked;
  }
  await Share.text(
    context,
    medicineList({for (final p in chosen) p.name: lists[p]!}, today),
    subject: 'Medicines for ${joinWords([for (final p in chosen) p.name])}',
  );
}

/// The current medicines of each person in words a doctor can work with.
String medicineList(Map<String, List<Reminder>> people, DateTime today) => [
  for (final MapEntry(key: name, value: reminders) in people.entries)
    [
      'Medicines for $name',
      for (final r in reminders)
        [
          '\n${r.medicine} (${r.form.label.toLowerCase()})',
          doseWords(r),
          '${daysWords(r.weekdays)} at ${timesWords(r.times)}',
          if (r.startsOn.isAfter(today)) 'From ${fullDateLabel(r.startsOn)}',
          if (r.endsOn case final end?) 'Until ${fullDateLabel(end)}',
          if (r.note.trim().isNotEmpty) 'Note: ${r.note.trim()}',
        ].join('\n'),
    ].join('\n'),
  'As of ${fullDateLabel(today)}',
].join('\n\n');

class _Whose extends StatelessWidget {
  const _Whose(this.people);

  final List<Person> people;

  @override
  Widget build(BuildContext context) {
    void choose(List<Person> people) => Navigator.pop(context, people);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final person in people)
          PanelRow(
            leading: ExcludeSemantics(
              child: Avatar(name: person.name, tint: person.tint, size: 42),
            ),
            title: person.isMe ? 'You' : person.name,
            onTap: () => choose([person]),
          ),
        const SizedBox(height: Gap.m),
        CapsuleButton(label: 'Share all', tone: ButtonTone.soft, onPressed: () => choose(people)),
      ],
    );
  }
}
