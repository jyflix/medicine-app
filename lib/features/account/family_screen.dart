import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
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
      bottom: people.isEmpty
          ? null
          : CapsuleButton(label: 'Add someone', icon: Icons.add_rounded, onPressed: add),
      children: [
        if (people.isEmpty)
          EmptyState(
            art: const Spot(SpotKind.team),
            title: 'Who do you look after?',
            body:
                'Add the people you order for. The pharmacist checks every order against their '
                'allergies.',
            action: 'Add someone',
            onAction: add,
          )
        else
          const _Why(),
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

/// Who reads this, said before anybody wonders.
class _Why extends StatelessWidget {
  const _Why();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.verified_user_rounded, size: 22, color: context.pal.primaryText),
      const SizedBox(width: Gap.m),
      Expanded(
        child: Text(
          'The pharmacy sees allergies and conditions when it checks an order. Riders and the help '
          'team do not.',
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
      ),
    ],
  );
}

class _PersonCard extends ConsumerWidget {
  const _PersonCard(this.person);

  final Patient person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final line = person.line(now);
    final group = person.bloodGroup;
    final medicines = person.medicines(ref.rows(Col.reminders), now).length;
    final facts = [
      if (group != null) Tag(group, icon: Icons.water_drop_rounded, tone: Tone.plain),
      for (final a in person.allergies)
        Tag('Allergy: $a', icon: Icons.warning_rounded, tone: Tone.bad),
      for (final c in person.conditions) Tag(c, tone: Tone.plain),
      if (medicines > 0) Tag(count(medicines, 'medicine'), icon: Icons.medication_rounded),
    ];
    return ButtonCard(
      label: [
        person.name,
        if (line.isNotEmpty) line,
        if (group != null) 'blood group $group',
        for (final a in person.allergies) 'allergic to $a',
        ...person.conditions,
        if (medicines > 0) count(medicines, 'medicine'),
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
                child: Avatar(name: person.name, tint: tintOf(person.id), size: 72),
              ),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: ButtonCard.corner),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWords(child: Text(person.name, style: context.text.headlineSmall)),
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
          const SizedBox(height: Gap.l),
          if (facts.isEmpty)
            Text(
              'Nothing is written down yet. Start with allergies.',
              style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
            )
          else
            Wrap(spacing: Gap.s, runSpacing: Gap.s, children: facts),
        ],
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
        subtitle: 'Then we check orders against your allergies too.',
        trailing: Icon(Icons.add_rounded, color: context.pal.primaryText),
        onTap: () => editPerson(
          context,
          start: Patient(id: '', name: me.name, relation: selfRelation),
        ).ignore(),
      ),
    ],
  );
}
