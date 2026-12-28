import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'person_sheet.dart';
import 'person_words.dart';

/// Opens the medical card of one of the customer's people, to hold up to a doctor. Their
/// picture travels there from the card it was on, see [personHero].
Future<void> openMedicalCard(BuildContext context, String patientId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _MedicalCard(patientId)));

/// The tag of the [Hero] around somebody's picture, on the family page and on their card.
Object personHero(String patientId) => ('person', patientId);

class _MedicalCard extends ConsumerWidget {
  const _MedicalCard(this.patientId);

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = ref.watch(meProvider)?.patients.where((p) => p.id == patientId).firstOrNull;
    if (who == null) {
      return AppPage(
        title: 'Medical card',
        children: [
          EmptyState(
            title: 'This card is gone',
            body: 'They are no longer on your family page.',
            action: 'Go back',
            onAction: () => Navigator.pop(context),
          ),
        ],
      );
    }
    final now = ref.watch(clockProvider)();
    final medicines = who.medicines(ref.rows(Col.reminders), now);
    return AppPage(
      title: 'Medical card',
      actions: [
        RoundButton(
          icon: Icons.edit_rounded,
          label: 'Edit',
          onTap: () => editPerson(context, start: who).ignore(),
        ),
      ],
      bottom: Builder(
        builder: (context) => CapsuleButton(
          label: 'Share as text',
          icon: Icons.ios_share_rounded,
          celebrate: false,
          onPressed: () => Share.text(
            context,
            medicalCardText(who, medicines, now),
            subject: 'Medical card of ${who.name}',
          ),
        ),
      ),
      gap: Gap.m,
      children: [
        _Who(who: who, now: now),
        Arrive(index: 1, child: _Allergies(who.allergies)),
        Arrive(index: 2, child: _Conditions(who.conditions)),
        Arrive(index: 3, child: _Medicines(medicines)),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xs, Gap.xs, Gap.xs, 0),
          child: Text(
            'Written down by the family. The medicines come from the reminders set in this app.',
            style: context.text.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _Who extends StatelessWidget {
  const _Who({required this.who, required this.now});

  final Patient who;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final muted = context.text.bodyLarge!.copyWith(color: pal.muted);
    final blood = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Blood group', style: muted),
        const SizedBox(height: 2),
        Text(
          who.bloodGroup ?? 'Not noted',
          style: numberStyle(
            who.bloodGroup == null ? 24 : 46,
            color: who.bloodGroup == null ? pal.muted : pal.bad,
          ),
        ),
      ],
    );
    final born = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(who.birthYear == null ? 'Age' : 'Born ${who.birthYear}', style: muted),
        const SizedBox(height: 2),
        Text(
          who.age(now) ?? 'Not noted',
          style: numberStyle(
            who.birthYear == null ? 24 : 46,
            color: who.birthYear == null ? pal.muted : pal.ink,
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Hero(
              tag: personHero(who.id),
              child: Avatar(name: who.name, tint: tintOf(who.id), size: 72),
            ),
            const SizedBox(width: Gap.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who.name, style: context.text.displaySmall),
                  if (who.relation.isNotEmpty && !who.isSelf) Text(who.relation, style: muted),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.xl),
        Arrive(
          child: Wrap(spacing: 44, runSpacing: Gap.l, children: [blood, born]),
        ),
        const SizedBox(height: Gap.s),
      ],
    );
  }
}

/// One subject of the card, in letters a doctor can read across a desk.
class _Block extends StatelessWidget {
  const _Block({required this.title, required this.child, this.color, this.ink});

  final String title;
  final Widget child;
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) => Panel(
    color: color,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: context.text.bodyLarge!.copyWith(color: ink ?? context.pal.muted),
          ),
        ),
        const SizedBox(height: Gap.xs),
        child,
      ],
    ),
  );
}

class _Allergies extends StatelessWidget {
  const _Allergies(this.all);

  final List<String> all;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    if (all.isEmpty) return const _Block(title: 'Allergies', child: _NotNoted());
    return _Block(
      title: 'Allergic to',
      color: pal.badSoft,
      ink: pal.bad,
      child: Text(
        all.join('\n'),
        style: context.text.displaySmall!.copyWith(color: pal.bad, height: 1.3),
      ),
    );
  }
}

class _Conditions extends StatelessWidget {
  const _Conditions(this.all);

  final List<String> all;

  @override
  Widget build(BuildContext context) => _Block(
    title: 'Conditions',
    child: all.isEmpty
        ? const _NotNoted()
        : Text(all.join('\n'), style: context.text.headlineMedium!.copyWith(height: 1.36)),
  );
}

class _Medicines extends StatelessWidget {
  const _Medicines(this.all);

  final List<Reminder> all;

  @override
  Widget build(BuildContext context) => _Block(
    title: 'Medicines now',
    child: all.isEmpty
        ? const _NotNoted()
        : Column(
            children: [
              for (final (i, r) in all.indexed)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? Gap.s : Gap.l),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MedicineArt.reminder(r, size: 52),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.medicine, style: context.text.headlineSmall),
                            const SizedBox(height: 1),
                            Text(r.howTaken, style: context.text.bodyLarge),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
  );
}

/// Nothing written down is not the same as nothing to know.
class _NotNoted extends StatelessWidget {
  const _NotNoted();

  @override
  Widget build(BuildContext context) =>
      Text('None noted', style: context.text.headlineMedium!.copyWith(color: context.pal.muted));
}
