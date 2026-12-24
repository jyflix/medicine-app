import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/leave_guard.dart';
import 'label_picker.dart';
import 'person_words.dart';

/// Adds someone the customer looks after, or changes what is written down about them.
/// [start] fills in what is already known.
Future<void> editPerson(BuildContext context, {Patient? start}) {
  final isNew = start == null || start.id.isEmpty;
  return showAppSheet<void>(
    context,
    tall: true,
    title: !isNew
        ? start.firstName
        : start?.isSelf ?? false
        ? 'About you'
        : 'Add someone',
    padding: EdgeInsets.zero,
    builder: (_) => _PersonForm(start: start, isNew: isNew),
  );
}

class _PersonForm extends ConsumerStatefulWidget {
  const _PersonForm({required this.start, required this.isNew});

  final Patient? start;
  final bool isNew;

  @override
  ConsumerState<_PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends ConsumerState<_PersonForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.start?.name);
  late final _born = TextEditingController(text: '${widget.start?.birthYear ?? ''}');
  final _allergy = TextEditingController(), _condition = TextEditingController();
  late final _fields = [_name, _born, _allergy, _condition];
  late final _started = [for (final f in _fields) f.text];

  late String? _relation = widget.start?.relation;
  late String? _blood = widget.start?.bloodGroup;
  late List<String> _allergies = [...?widget.start?.allergies];
  late List<String> _conditions = [...?widget.start?.conditions];
  bool _touched = false;

  static const _relations = [
    'Mother',
    'Father',
    'Wife',
    'Husband',
    'Daughter',
    'Son',
    'Grandmother',
    'Grandfather',
    'Sister',
    'Brother',
    'Friend',
  ];
  static const _groups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

  /// Worded the way the safety check at the counter understands them.
  static const _commonAllergies = [
    'Penicillin',
    'Sulfa',
    'Aspirin',
    'Ibuprofen',
    'Peanuts',
    'Eggs',
    'Milk',
    'Latex',
  ];
  static const _commonConditions = [
    'High blood pressure',
    'Type 2 diabetes',
    'Asthma',
    'Thyroid',
    'Heart condition',
    'Kidney condition',
    'Pregnant',
  ];

  bool get _dirty => _touched || _fields.indexed.any((f) => f.$2.text != _started[f.$1]);

  void _change(VoidCallback edit) => setState(() {
    edit();
    _touched = true;
  });

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void>? _save() => checkForm(_form) ? _send() : null;

  Future<void> _send() async {
    await ref
        .read(apiProvider)
        .savePatient(
          Patient(
            id: widget.start?.id ?? '',
            name: _name.text.trim(),
            relation: _relation ?? '',
            birthYear: int.tryParse(_born.text),
            bloodGroup: _blood,
            allergies: LabelPicker.withTyped(_allergies, _allergy.text),
            conditions: LabelPicker.withTyped(_conditions, _condition.text),
          ),
        );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final relation = widget.start?.relation ?? '';
    return LeaveGuard(
      fields: _fields,
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                primary: true,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(Gap.page, Gap.xs, Gap.page, Gap.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppField(
                      label: 'Full name',
                      icon: Icons.person_rounded,
                      controller: _name,
                      maxLength: 60,
                      capitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      validator: (name) => name!.trim().isEmpty ? 'Please enter a name.' : null,
                    ),
                    if (relation != selfRelation) ...[
                      const SizedBox(height: Gap.m),
                      ChoiceChips(
                        value: _relation,
                        onChanged: (r) => _change(() => _relation = r),
                        options: [
                          for (final r in {if (relation.isNotEmpty) relation, ..._relations})
                            Choice(r, r),
                        ],
                      ),
                    ],
                    const SizedBox(height: Gap.m),
                    ListenableBuilder(
                      listenable: _born,
                      builder: (context, _) => AppField(
                        label: 'Year of birth',
                        hint: '1958',
                        helper: _ageHint(now),
                        icon: Icons.cake_rounded,
                        controller: _born,
                        style: numberStyle(17, weight: FontWeight.w500),
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        validator: (year) => _checkYear(year!, now),
                      ),
                    ),
                    const _Heading('Blood group', 'Leave it out if you are not sure.'),
                    ChoiceChips.multi(
                      values: {?_blood},
                      wraps: true,
                      // One at most. A second tap takes it off again.
                      onChanged: (picked) =>
                          _change(() => _blood = picked.where((g) => g != _blood).firstOrNull),
                      options: [for (final g in _groups) Choice(g, g)],
                    ),
                    const _Heading('Allergies', 'The pharmacist checks every order against these.'),
                    LabelPicker(
                      values: _allergies,
                      common: _commonAllergies,
                      field: 'Another allergy',
                      typed: _allergy,
                      onChanged: (all) => _change(() => _allergies = all),
                    ),
                    const _Heading('Conditions', 'Anything a doctor should know at once.'),
                    LabelPicker(
                      values: _conditions,
                      common: _commonConditions,
                      field: 'Another condition',
                      typed: _condition,
                      onChanged: (all) => _change(() => _conditions = all),
                    ),
                    if (!widget.isNew) ...[
                      const SizedBox(height: Gap.xl),
                      CapsuleButton(
                        label: 'Remove ${widget.start!.firstName}',
                        icon: Icons.person_remove_rounded,
                        tone: ButtonTone.danger,
                        celebrate: false,
                        onPressed: _remove,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, 0),
              child: CapsuleButton(
                label: widget.isNew ? 'Add to family' : 'Save',
                celebrate: false,
                onPressed: _save,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _ageHint(DateTime now) {
    final born = int.tryParse(_born.text);
    if (born == null || _checkYear(_born.text, now) != null) return null;
    final age = now.year - born;
    return age == 0 ? 'Born this year' : 'Turns $age this year';
  }

  static String? _checkYear(String year, DateTime now) {
    if (year.isEmpty) return null;
    final born = int.tryParse(year) ?? 0;
    return born < now.year - 130 || born > now.year ? 'Check the year of birth.' : null;
  }

  Future<void> _remove() async {
    final who = widget.start!;
    final theirs = [
      for (final r in ref.read(backendProvider).db.all(Col.reminders))
        if (r.patientId == who.id) r,
    ];
    if (theirs.isNotEmpty) {
      final sure = await askFirst(
        context,
        title: 'Remove ${who.name}?',
        body:
            '${count(theirs.length, 'medicine reminder')} for ${who.firstName} '
            '${theirs.length == 1 ? 'goes' : 'go'} too, with everything ticked off so far.',
        confirm: 'Remove',
        cancel: 'Keep ${who.firstName}',
        danger: true,
      );
      if (!sure || !mounted) return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final api = ref.read(apiProvider);
    await api.deletePatient(who.id);
    if (!mounted) return;
    Navigator.pop(context);
    Future<void> undo() async {
      try {
        await api.savePatient(who.copyWith(id: ''));
      } on Object catch (error) {
        if (overlay.mounted) showFault(overlay.context, error);
      }
    }

    Toast.show(
      overlay.context,
      '${who.firstName} is removed.',
      on: overlay,
      icon: Icons.person_remove_rounded,
      // Reminders cannot be brought back, so then the question came first.
      action: theirs.isEmpty ? 'Undo' : null,
      onAction: () => unawaited(undo()),
      stay: Duration(seconds: theirs.isEmpty ? 6 : 3),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.body);

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.xl, bottom: Gap.s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
        const SizedBox(height: 1),
        Text(body, style: context.text.bodySmall),
      ],
    ),
  );
}
