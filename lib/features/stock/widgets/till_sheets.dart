import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../bill.dart';

/// How many sheets of the till lie over its page. While one does, a pack that is scanned goes
/// on the bill behind it.
final tillSheetsProvider = NotifierProvider<TillSheets, int>(TillSheets.new);

final class TillSheets extends Notifier<int> {
  @override
  int build() => 0;

  Future<T?> _show<T>(BuildContext context, {required String title, required Widget body}) async {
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
        ._show<bool>(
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
  late final _doctor = TextEditingController(text: ref.read(counterBillProvider).doctor);
  late final _patient = TextEditingController(text: ref.read(counterBillProvider).customer);

  @override
  void dispose() {
    _doctor.dispose();
    _patient.dispose();
    super.dispose();
  }

  /// What was typed stays, whatever the answer is.
  void _answer(bool seen) {
    ref
        .read(counterBillProvider.notifier)
        .noteRx(seen: seen, doctor: _doctor.text, customer: _patient.text);
    Navigator.pop(context, seen);
  }

  @override
  Widget build(BuildContext context) {
    final names = [
      for (final l in ref.watch(billViewProvider).lines)
        if (l.product.needsRx) l.product.name,
    ];
    final doctors = ref.watch(knownDoctorsProvider).take(8).toList();
    return Column(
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
          onChanged: (_) => setState(() {}),
        ),
        if (doctors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: ChoiceChips<String>(
              value: _doctor.text.trim(),
              onChanged: (name) => setState(() => _doctor.text = name),
              options: [for (final name in doctors) Choice(name, name)],
            ),
          ),
        const SizedBox(height: Gap.m),
        AppField(
          controller: _patient,
          label: 'Patient',
          icon: Icons.person_outline_rounded,
          helper: 'Both go into the prescription register. You can leave them empty.',
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          maxLength: 60,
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
    );
  }
}

/// Whose name goes on the invoice. Nobody has to give one.
Future<void> askForCustomer(BuildContext context, WidgetRef ref) => ref
    .read(tillSheetsProvider.notifier)
    ._show<void>(context, title: 'Customer', body: const _Customer());

class _Customer extends ConsumerStatefulWidget {
  const _Customer();

  @override
  ConsumerState<_Customer> createState() => _CustomerState();
}

class _CustomerState extends ConsumerState<_Customer> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: ref.read(counterBillProvider).customer);
  late final _phone = TextEditingController(text: ref.read(counterBillProvider).phone);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _save() {
    if (!checkForm(_form)) return;
    ref.read(counterBillProvider.notifier).noteCustomer(name: _name.text, phone: _phone.text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          controller: _name,
          label: 'Name',
          icon: Icons.person_outline_rounded,
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: 60,
        ),
        const SizedBox(height: Gap.m),
        PhoneField(
          controller: _phone,
          helper: 'Both are printed on the invoice. You can leave them empty.',
          validator: (typed) => typed!.trim().isEmpty ? null : PhoneField.check(typed),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(label: 'Save', onPressed: _save, celebrate: false),
      ],
    ),
  );
}

/// Says why no more of [product] goes on the bill.
void sayNoMore(BuildContext context, WidgetRef ref, Product product) {
  Haptics.error();
  final why = ref.read(counterBillProvider.notifier).whyNoMore(product);
  Toast.show(context, why, tone: Tone.bad);
}
