import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/living_list.dart';
import 'widgets/button_card.dart';
import 'widgets/medical_card.dart';
import 'widgets/person_sheet.dart';
import 'widgets/person_words.dart';

/// The people the customer orders and sets reminders for, and what a pharmacist or a doctor
/// should know about each of them.
class FamilyScreen extends ConsumerWidget {
  const FamilyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final people = me?.patients ?? const [];
    void add() => editPerson(context).ignore();
    return AppPage(
      title: 'Family',
      // Said before anybody wonders.
      subtitle: 'Only the pharmacy sees this',
      bottom: people.isEmpty
          ? null
          : CapsuleButton(label: 'Add member', icon: Icons.add_rounded, onPressed: add),
      children: [
        if (people.isEmpty)
          EmptyState(
            art: const Spot(SpotKind.team),
            title: 'No family members',
            body: 'Every order is checked against their allergies',
            action: 'Add member',
            onAction: add,
          ),
        LivingList(
          items: people,
          idOf: (p) => p.id,
          corner: Corner.large,
          builder: (context, person) => _PersonCard(person),
        ),
        if (me != null && !people.any((p) => p.isSelf)) _AddYourself(me),
      ],
    );
  }
}

/// Somebody and what matters most about them. The rest is on their medical card.
class _PersonCard extends ConsumerWidget {
  const _PersonCard(this.person);

  final Patient person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final line = person.line(now);
    final group = person.bloodGroup;
    final facts = [
      if (group != null) Tag(group, icon: Icons.water_drop_rounded, tone: Tone.plain),
      for (final a in person.allergies)
        Tag('Allergy: $a', icon: Icons.warning_rounded, tone: Tone.bad),
      for (final c in person.conditions) Tag(c, tone: Tone.plain),
    ];
    return ButtonCard(
      label: [
        person.name,
        if (line.isNotEmpty) line,
        if (group != null) 'blood group $group',
        for (final a in person.allergies) 'allergic to $a',
        ...person.conditions,
      ].join(', '),
      hint: 'Medical card',
      onTap: () => openMedicalCard(context, person.id).ignore(),
      button: RoundButton(
        icon: Icons.edit_rounded,
        label: 'Edit ${person.firstName}',
        color: Colors.transparent,
        onTap: () => editPerson(context, start: person).ignore(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Hero(
                tag: personHero(person.id),
                child: Avatar(name: person.name, tint: tintOf(person.id), size: 56),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: ButtonCard.corner),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWords(child: Text(person.name, style: context.text.titleLarge)),
                      if (line.isNotEmpty)
                        Text(
                          line,
                          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: Gap.l),
            Wrap(spacing: Gap.s, runSpacing: Gap.s, children: facts),
          ],
          const SizedBox(height: Gap.l),
          const _OpensCard(),
        ],
      ),
    );
  }
}

/// Says where a tap on the card leads. The whole card is the button.
class _OpensCard extends StatelessWidget {
  const _OpensCard();

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.soft),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(Icons.badge_rounded, size: 18, color: pal.onSoft),
            Text('Medical card', style: context.text.labelMedium!.copyWith(color: pal.onSoft)),
          ],
        ),
      ),
    );
  }
}

class _AddYourself extends StatelessWidget {
  const _AddYourself(this.me);

  final AppUser me;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      PanelRow(
        leading: Avatar(name: me.name, tint: me.tint),
        title: 'Add yourself',
        trailing: const IconWell(Icons.add_rounded, size: 40),
        onTap: () => editPerson(
          context,
          start: Patient(id: '', name: me.name, relation: selfRelation),
        ).ignore(),
      ),
    ],
  );
}
