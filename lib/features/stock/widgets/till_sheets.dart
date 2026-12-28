import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/order_steps.dart' show firstNameOf;
import '../bill.dart';
import '../regulars.dart';

/// How many sheets of the till lie over its page. While one does, a pack that is scanned goes
/// on the bill behind it.
final tillSheetsProvider = NotifierProvider<TillSheets, int>(TillSheets.new);

/// Opens the sheets of the till and counts those that are open.
final class TillSheets extends Notifier<int> {
  @override
  int build() => 0;

  /// Shows [body] in a sheet. Completes with the answer, or with null when the sheet was put away.
  Future<T?> show<T>(BuildContext context, {required String title, required Widget body}) async {
    state++;
    try {
      return await showAppSheet<T>(context, title: title, builder: (_) => body);
    } finally {
      if (ref.mounted) state--;
    }
  }
}

/// Asks once per bill whether somebody has looked at the paper, and who wrote it and for whom.
/// True when it has been seen.
Future<bool> askForPrescription(BuildContext context, WidgetRef ref) async =>
    await ref
        .read(tillSheetsProvider.notifier)
        .show<bool>(
          context,
          title: 'Have you seen the prescription?',
          body: const _Prescription(),
        ) ??
    false;

class _Prescription extends ConsumerStatefulWidget {
  const _Prescription();

  @override
  ConsumerState<_Prescription> createState() => _PrescriptionState();
}

class _PrescriptionState extends ConsumerState<_Prescription> {
  final _form = GlobalKey<FormState>();
  final _doctor = TextEditingController();
  final _place = TextEditingController();
  final _patient = TextEditingController();

  /// Whom in the family of a regular it is for. Empty for themselves.
  late String _patientId;

  @override
  void initState() {
    super.initState();
    final bill = ref.read(counterBillProvider);
    _doctor.text = bill.doctor;
    _place.text = bill.doctorAddress;
    _patient.text = bill.customer;
    _patientId = bill.patientId;
  }

  @override
  void dispose() {
    _doctor.dispose();
    _place.dispose();
    _patient.dispose();
    super.dispose();
  }

  /// What was typed stays, whatever the answer is.
  void _answer(bool seen) {
    if (seen && !checkForm(_form)) return;
    final regular = ref.read(counterBillProvider).customerId.isNotEmpty;
    ref
        .read(counterBillProvider.notifier)
        .noteRx(
          seen: seen,
          doctor: _doctor.text,
          doctorAddress: _place.text,
          customer: regular ? null : _patient.text,
          patientId: regular ? _patientId : null,
        );
    Navigator.pop(context, seen);
  }

  /// Where a doctor is has to be written down only once.
  void _pick(String doctor, String place) => setState(() {
    _doctor.text = doctor;
    _place.text = place;
  });

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(billViewProvider), strict = view.strict;
    final names = [
      for (final l in view.lines)
        if (l.product.needsRx) l.product.name,
    ];
    final known = ref.watch(knownDoctorsProvider), doctors = known.keys.take(8);
    final regular = ref.watch(billCustomerProvider);
    final register = strict == null
        ? 'Both go into the prescription register. You can leave them empty.'
        : '${strict.name} is on ${strict.schedule.label}, so the register needs all three.';
    FormFieldValidator<String>? need(String words) =>
        strict == null ? null : (typed) => typed!.trim().isEmpty ? words : null;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (names.isNotEmpty)
            Text(
              '${joinWords(names)} may only be sold with one.',
              style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
            ),
          const SizedBox(height: Gap.l),
          AppField(
            controller: _doctor,
            label: 'Doctor',
            icon: Icons.medical_information_outlined,
            capitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: 60,
            validator: need("Write down the doctor's name."),
            onChanged: (_) => setState(() {}),
          ),
          if (doctors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Gap.s),
              child: ChoiceChips<String>(
                value: _doctor.text.trim(),
                onChanged: (name) => _pick(name, known[name]!),
                options: [for (final name in doctors) Choice(name, name)],
              ),
            ),
          Unfold(
            child: strict == null
                ? null
                : Padding(
                    key: const ValueKey('place'),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: AppField(
                      controller: _place,
                      label: 'Where the doctor is',
                      icon: Icons.place_outlined,
                      capitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      maxLength: 200,
                      validator: need('Copy it from the prescription.'),
                    ),
                  ),
          ),
          const SizedBox(height: Gap.m),
          if (regular != null)
            _ForWhom(
              regular,
              patientId: _patientId,
              register: register,
              onChanged: (id) => setState(() => _patientId = id),
            )
          else
            AppField(
              controller: _patient,
              label: 'Patient',
              icon: Icons.person_outline_rounded,
              helper: register,
              capitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              maxLength: 60,
              validator: need('Write down who it is for.'),
            ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: 'Yes, I have seen it',
            icon: Icons.verified_rounded,
            onPressed: () => _answer(true),
          ),
          const SizedBox(height: 10),
          CapsuleButton(label: 'Not yet', tone: ButtonTone.soft, onPressed: () => _answer(false)),
        ],
      ),
    );
  }
}

/// Somebody of the family that a regular buys for.
class _ForWhom extends StatelessWidget {
  const _ForWhom(
    this.regular, {
    required this.patientId,
    required this.register,
    required this.onChanged,
  });

  final AppUser regular;
  final String patientId;

  /// What the prescription register does with the answers, as a line below them.
  final String register;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // They may have a card of their own among those of the family.
    final others = regular.patients.where((p) => p.relation.toLowerCase() != 'self');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.s,
      children: [
        Text(
          others.isEmpty ? 'For ${regular.name}' : 'Who is it for?',
          style: context.text.titleSmall,
        ),
        if (others.isNotEmpty)
          ChoiceChips<String>(
            value: patientId,
            wraps: true,
            onChanged: onChanged,
            options: [
              Choice('', firstNameOf(regular.name)),
              for (final p in others)
                Choice(
                  p.id,
                  [
                    firstNameOf(p.name),
                    if (p.relation.isNotEmpty) p.relation.toLowerCase(),
                  ].join(', '),
                ),
            ],
          ),
        Text(register, style: context.text.bodySmall!.copyWith(color: context.pal.muted)),
      ],
    );
  }
}

/// Says why no more of [product] goes on the bill.
void sayNoMore(BuildContext context, WidgetRef ref, Product product) {
  Haptics.error();
  final why = ref.read(counterBillProvider.notifier).whyNoMore(product);
  Toast.show(context, why, tone: Tone.bad);
}
