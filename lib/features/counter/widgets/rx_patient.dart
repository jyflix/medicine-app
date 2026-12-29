import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/cautions.dart';
import '../../staff/order_facts.dart';
import '../../staff/order_steps.dart';
import '../../staff/prescriptions.dart';

/// Who a prescription is for, as far as it matters for a yes: how old they are, what they have and
/// what they must not take. Allergies stand out. Below that is what the customer wrote with it.
class RxPatient extends StatelessWidget {
  const RxPatient(this.rx, this.customer, {super.key});

  final Prescription rx;

  /// Whoever sent it. Null when they are not known any more.
  final AppUser? customer;

  /// Whether there is anything to tell about them.
  static bool tells(Prescription rx, AppUser? customer) =>
      rx.note.isNotEmpty ||
      patientOf(rx, customer) != null ||
      (customer?.patients.any((p) => p.allergies.isNotEmpty) ?? false);

  @override
  Widget build(BuildContext context) {
    final patient = patientOf(rx, customer);
    final others = [
      for (final p in customer?.patients ?? const <Patient>[])
        if (p.id != patient?.id && p.allergies.isNotEmpty) p,
    ];
    final marks = [
      for (final a in patient?.allergies ?? const <String>[])
        Tag('Allergic to ${a.trim().toLowerCase()}', tone: Tone.bad, icon: Icons.warning_rounded),
      for (final c in patient?.conditions ?? const <String>[]) Tag(c),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        if (patient != null || others.isNotEmpty)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                if (patient != null) _who(context, patient),
                if (marks.isNotEmpty) Wrap(spacing: 6, runSpacing: 6, children: marks),
                if (others.isNotEmpty) _FamilyAllergies(others),
              ],
            ),
          ),
        if (rx.note.isNotEmpty) CustomerNote.of(firstNameOf(rx.customerName), rx.note),
      ],
    );
  }

  Widget _who(BuildContext context, Patient patient) => Row(
    children: [
      ExcludeSemantics(
        child: Avatar(name: rx.patientName, tint: tintOf(patient.id), size: 48),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(
              patient.isSelf ? 'Patient' : '${patient.relation} of ${customer!.firstName}',
              style: context.text.titleMedium,
            ),
            if (patient.birthYear case final year?)
              Text('Born $year', style: context.text.bodySmall),
          ],
        ),
      ),
    ],
  );
}

/// The allergies of the others at home. People send a paper under the wrong name.
class _FamilyAllergies extends StatelessWidget {
  const _FamilyAllergies(this.people);

  final List<Patient> people;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.s,
      children: [
        Text('Family allergies', style: context.text.bodySmall),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final words in familyAllergies(people).split('\n'))
              Tag(words, tone: Tone.warn, icon: Icons.warning_rounded),
          ],
        ),
      ],
    ),
  );
}
