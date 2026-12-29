import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/dose_languages.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/form_parts.dart';
import '../common/in_language.dart';
import '../common/leave_guard.dart';
import '../common/one_line.dart';
import '../common/pickers.dart';
import 'widgets/care_row.dart';
import 'widgets/delete_button.dart';
import 'widgets/how_to.dart';
import 'widgets/letters.dart';
import 'widgets/live_capsule.dart';
import 'widgets/people_chips.dart';
import 'widgets/time_chips.dart';

/// What a new reminder starts with, and where somebody stands who makes several in a row.
///
/// The product page and others pass only the id of a product as the route's `extra`.
final class ReminderStart {
  const ReminderStart({this.productId, this.patientId = '', this.step = ''});

  factory ReminderStart.read(Object? extra) => switch (extra) {
    final String id => ReminderStart(productId: id),
    {'product': final String id, 'patient': final String who, 'step': final String step} =>
      ReminderStart(productId: id, patientId: who, step: step),
    _ => const ReminderStart(),
  };

  final String? productId;

  /// Empty for the account holder.
  final String patientId;

  /// "2 of 3". Empty for a single one.
  final String step;

  Map<String, String?> get extra => {'product': productId, 'patient': patientId, 'step': step};
}

/// How the page for a new reminder was left: [saved], or [skipped] by somebody who makes several in
/// a row. Closing it gives null.
enum ReminderMade { saved, skipped }

/// Sets up a reminder, or changes one: which medicine, for whom, how much and when.
class ReminderEditScreen extends ConsumerWidget {
  const ReminderEditScreen({super.key, this.id});

  /// Null for a new reminder.
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider), id = this.id;
    if (me == null) return const AppPage(title: 'Reminder');
    if (id != null) {
      final reminder = ref.watch(remindersProvider).where((r) => r.id == id).firstOrNull;
      if (reminder != null) return _Editor(reminder, key: ValueKey(id));
      return GonePage(
        title: 'Reminder',
        what: 'This reminder',
        back: 'See reminders',
        onBack: () => context.canPop() ? context.pop() : context.go(Paths.reminders),
      );
    }
    final start = ReminderStart.read(GoRouterState.of(context).extra);
    final now = ref.watch(clockProvider)();
    return _Editor(
      Reminder(
        id: '',
        userId: me.id,
        patientId: start.patientId,
        medicine: '',
        form: DosageForm.tablet,
        dose: doseChoices(DosageForm.tablet).first,
        times: const [8 * 60],
        startsOn: dayOf(now),
        colorA: capsuleColours.last.$2,
        colorB: capsuleColours[1].$2,
        createdAt: now,
      ),
      product: ref.row(Col.products, start.productId),
      step: start.step,
    );
  }
}

/// The usual amounts of one dose, the most likely first.
List<String> doseChoices(DosageForm form) => switch (form) {
  DosageForm.tablet => const ['1 tablet', '½ tablet', '1½ tablets', '2 tablets'],
  DosageForm.capsule => const ['1 capsule', '2 capsules'],
  DosageForm.sachet => const ['1 sachet', '½ sachet', '2 sachets'],
  DosageForm.syrup => const ['5 ml', '2.5 ml', '7.5 ml', '10 ml', '15 ml'],
  DosageForm.drops => const ['1 drop', '2 drops', '3 drops', '5 drops'],
  DosageForm.inhaler || DosageForm.spray => const ['1 puff', '2 puffs'],
  DosageForm.injection => const ['1 injection'],
  DosageForm.cream => const ['A thin layer'],
  DosageForm.device || DosageForm.care => const ['Once'],
};

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.start, {super.key, this.product, this.step = ''});

  final Reminder start;

  /// Fills in a new reminder.
  final Product? product;
  final String step;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  final _nameFocus = FocusNode();
  late Reminder _draft = _filled(widget.start, widget.product);
  late final _name = TextEditingController(text: _draft.medicine);
  late final _note = TextEditingController(text: _draft.note);
  late final _left = TextEditingController(text: '${_draft.stockLeft ?? ''}');
  late final _warnAt = TextEditingController(text: '${_draft.refillAt}');

  /// The colours the medicine came with, to go back to after trying others.
  late (int, int) _own = (_draft.colorA, _draft.colorB);

  /// The things most reminders do without are out of sight until somebody wants them.
  late bool _more = !_isNew;
  bool _touched = false;

  bool get _isNew => widget.start.id.isEmpty;

  @override
  void dispose() {
    for (final c in [_name, _note, _left, _warnAt, _nameFocus]) {
      c.dispose();
    }
    super.dispose();
  }

  void _change(Reminder next) => setState(() {
    _draft = next;
    _touched = true;
  });

  /// [r] for [p], with everything the shop knows about it.
  static Reminder _filled(Reminder r, Product? p) => p == null
      ? r
      : r.copyWith(
          medicine: p.name,
          form: p.form,
          dose: p.form == r.form ? r.dose : doseChoices(p.form).first,
          productId: () => p.id,
          colorA: p.colorA,
          colorB: p.colorB,
          stockLeft: () => unitsInPack(p),
        );

  void _choose(Product p) {
    Haptics.tick();
    _nameFocus.unfocus();
    _change(_filled(_draft, p));
    _own = (p.colorA, p.colorB);
    _name.text = p.name;
    _left.text = '${_draft.stockLeft ?? ''}';
  }

  void _typed(String name) {
    // Another name is another medicine, and a refill must never bring the wrong one.
    final product = ref.read(backendProvider).db.find(Col.products, _draft.productId);
    final same = product != null && name.toLowerCase().contains(product.name.toLowerCase());
    _change(_draft.copyWith(medicine: name.trim(), productId: same ? null : () => null));
  }

  Future<void> _save() async {
    final saved = await ref
        .read(apiProvider)
        .saveReminder(_draft.copyWith(medicine: _name.text.trim(), note: _note.text.trim()));
    if (!mounted) return;
    final now = ref.read(clockProvider)(), next = nextDue(saved, now);
    await sayWhatIsNext(
      context,
      ref,
      first: _isNew,
      next: _isNew && next != null ? 'Saved. Next dose ${whenWords(next, now)}' : 'Reminder saved',
    );
    if (!mounted || !isOnTop(context)) return;
    setState(() => _touched = false);
    _leave(ReminderMade.saved);
  }

  void _leave([ReminderMade? how]) =>
      context.canPop() ? context.pop(how) : context.go(Paths.reminders);

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), me = ref.watch(meProvider);
    final who = me == null ? null : patientOf(me, _draft.patientId);
    final product = ref.row(Col.products, _draft.productId);
    final api = ref.watch(apiProvider), id = widget.start.id;
    return LeaveGuard(
      fields: [_note],
      dirty: () => _touched || _note.text != widget.start.note,
      child: Form(
        key: _form,
        child: AppPage(
          title: _isNew ? 'New reminder' : 'Edit reminder',
          subtitle: widget.step.isEmpty ? null : widget.step,
          actions: [
            if (!_isNew)
              DeleteButton(
                what: 'Reminder',
                id: id,
                delete: () => api.deleteReminder(id),
                onLeave: _leave,
              ),
          ],
          bottom: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              CapsuleButton(
                label: 'Save reminder',
                celebrate: false,
                onPressed: () => checkForm(_form) ? _save() : null,
              ),
              if (widget.step.isNotEmpty)
                CapsuleButton(
                  label: 'Skip',
                  tone: ButtonTone.soft,
                  onPressed: () {
                    setState(() => _touched = false);
                    _leave(ReminderMade.skipped);
                  },
                ),
            ],
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Preview(_draft, reads: who?.reads),
                const SizedBox(height: Gap.xl),
                ..._medicine(context),
                Ask(
                  'Patient',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PeopleChips(
                        value: _draft.patientId,
                        onChanged: (id) => _change(_draft.copyWith(patientId: id)),
                      ),
                      _TooYoung(
                        product == null || who == null ? null : ageWarning(product, who, now),
                      ),
                    ],
                  ),
                ),
                Ask('Dose', child: _dose()),
                Ask(
                  'Time',
                  child: TimeChips(
                    times: _draft.times,
                    onChanged: (times) => _change(_draft.copyWith(times: times)),
                  ),
                ),
                const SizedBox(height: Gap.m),
                _days(now),
                Ask(
                  'Food',
                  child: ChoiceChips(
                    wraps: true,
                    value: _draft.meal,
                    onChanged: (meal) => _change(_draft.copyWith(meal: meal)),
                    options: [for (final m in MealTiming.values) Choice(m, m.label)],
                  ),
                ),
                if (!_isNew && product != null) ...[const SizedBox(height: Gap.xl), HowTo(product)],
                const SizedBox(height: Gap.xl),
                Unfold(
                  child: _more
                      ? _rest(context, now)
                      : PanelGroup(
                          key: const ValueKey('closed'),
                          children: [
                            PanelRow(
                              icon: Icons.tune_rounded,
                              title: 'More options',
                              trailing: Icon(Icons.expand_more_rounded, color: context.pal.muted),
                              onTap: () => setState(() => _more = true),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _medicine(BuildContext context) => [
    ListenableBuilder(
      listenable: Listenable.merge([_nameFocus, _name]),
      builder: (context, _) {
        final product = ref.row(Col.products, _draft.productId);
        final open = product == null && (_nameFocus.hasFocus || (_isNew && _name.text.isEmpty));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppField(
              label: 'Medicine',
              hint: 'As it says on the pack',
              helper: product?.pack,
              icon: Icons.medication_rounded,
              controller: _name,
              focusNode: _nameFocus,
              maxLength: 80,
              capitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onChanged: _typed,
              validator: (name) => name!.trim().isEmpty ? 'Enter a medicine' : null,
            ),
            Unfold(child: open ? _Offers(_name.text, onChosen: _choose) : null),
          ],
        );
      },
    ),
    // The shop knows what its own products are.
    Unfold(
      child: _draft.productId != null || _draft.medicine.isEmpty
          ? null
          : Ask(
              'Type',
              key: const ValueKey('form'),
              child: ChoiceChips(
                wraps: true,
                value: _draft.form,
                onChanged: (form) => _change(
                  _draft.copyWith(
                    form: form,
                    dose: doseChoices(_draft.form).contains(_draft.dose)
                        ? doseChoices(form).first
                        : _draft.dose,
                  ),
                ),
                options: [
                  for (final f in DosageForm.values)
                    if (f != DosageForm.device) Choice(f, f == DosageForm.care ? 'Other' : f.label),
                ],
              ),
            ),
    ),
  ];

  Widget _dose() {
    final usual = doseChoices(_draft.form);
    return ChoiceChips<String?>(
      wraps: true,
      value: _draft.dose,
      options: [
        for (final dose in {...usual, _draft.dose}) Choice(dose, dose),
        const Choice(null, 'Other', icon: Icons.edit_rounded),
      ],
      onChanged: (dose) async {
        if (dose != null) return _change(_draft.copyWith(dose: dose));
        final other = await askText(
          context,
          title: 'Dose',
          body: 'As on the prescription',
          hint: 'For example ${usual.first}',
          confirm: 'Save',
          maxLength: 40,
          initial: usual.contains(_draft.dose) ? '' : _draft.dose,
        );
        if (other != null && mounted) _change(_draft.copyWith(dose: other));
      },
    );
  }

  Widget _days(DateTime now) {
    final days = _draft.weekdays;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips(
          wraps: true,
          value: days.isNotEmpty,
          onChanged: (some) =>
              _change(_draft.copyWith(weekdays: some ? [_draft.startsOn.weekday] : const [])),
          options: const [Choice(false, 'Every day'), Choice(true, 'Specific days')],
        ),
        Unfold(
          child: days.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('days'),
                  padding: const EdgeInsets.only(top: Gap.s),
                  child: ChoiceChips.multi(
                    wraps: true,
                    values: days.toSet(),
                    options: [for (var d = 1; d <= 7; d++) Choice(d, weekdayShort(d))],
                    // Without any day there would be no reminder.
                    onChanged: (chosen) => chosen.isEmpty
                        ? Haptics.error()
                        : _change(_draft.copyWith(weekdays: chosen.toList()..sort())),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _rest(BuildContext context, DateTime now) {
    final today = dayOf(now), counts = _draft.stockLeft != null, end = _draft.endsOn;
    return Column(
      key: const ValueKey('more'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Ask(
          'Duration',
          top: 0,
          child: PanelGroup(
            children: [
              PanelRow(
                icon: Icons.event_available_rounded,
                title: 'Start',
                value: dayTitle(_draft.startsOn, now),
                onTap: () => _pickStart(today).ignore(),
              ),
              PanelRow(
                icon: Icons.event_busy_rounded,
                title: 'End',
                value: end == null ? 'No end date' : dayTitle(end, now),
                onTap: () => _pickEnd(today).ignore(),
              ),
            ],
          ),
        ),
        Ask(
          'Stock',
          child: PanelGroup(
            children: [
              SwitchRow(
                icon: Icons.inventory_2_outlined,
                title: 'Track stock',
                subtitle: 'Alert when low',
                value: counts,
                onChanged: (on) {
                  final units = on ? _likelyUnits() : null;
                  _left.text = '${units ?? ''}';
                  _change(_draft.copyWith(stockLeft: () => units));
                },
              ),
            ],
          ),
        ),
        Unfold(child: counts ? _stock(context) : null),
        const SizedBox(height: Gap.xl),
        AppField(
          label: 'Note',
          hint: 'With water, before tea',
          icon: Icons.sticky_note_2_outlined,
          controller: _note,
          maxLines: 4,
          maxLength: 300,
          capitalization: TextCapitalization.sentences,
        ),
        Ask(
          'Capsule colour',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ColourRow(
                half: 'Left half',
                value: _draft.colorA,
                own: _own.$1,
                onChanged: (c) => _change(_draft.copyWith(colorA: c)),
              ),
              ColourRow(
                half: 'Right half',
                value: _draft.colorB,
                own: _own.$2,
                onChanged: (c) => _change(_draft.copyWith(colorB: c)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int _likelyUnits() {
    final product = ref.read(backendProvider).db.find(Col.products, _draft.productId);
    return (product == null ? null : unitsInPack(product)) ?? 10;
  }

  Widget _stock(BuildContext context) {
    Widget number(
      String label,
      TextEditingController text,
      int most,
      ValueChanged<int> onChanged,
    ) => AppField(
      label: label,
      controller: text,
      style: numberStyle(18),
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter('$most'.length),
      ],
      onChanged: (typed) => onChanged(int.tryParse(typed) ?? 0),
      validator: (typed) => switch (int.tryParse(typed!)) {
        null => 'Enter a number',
        final n when n > most => 'At most ${most == 10000 ? '10,000' : '1,000'}',
        _ => null,
      },
    );
    final left = number('Left now', _left, 10000, (n) {
      _change(_draft.copyWith(stockLeft: () => n));
    });
    final warnAt = number('Alert at', _warnAt, 1000, (n) {
      _change(_draft.copyWith(refillAt: n));
    });
    return Padding(
      key: const ValueKey('stock'),
      padding: const EdgeInsets.only(top: Gap.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (context.largeLetters) ...[
            left,
            const SizedBox(height: Gap.m),
            warnAt,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Expanded(child: left),
                Expanded(child: warnAt),
              ],
            ),
          const SizedBox(height: Gap.s),
          Semantics(
            container: true,
            child: Text(stockWords(_draft), style: context.text.bodySmall),
          ),
        ],
      ),
    );
  }

  Future<void> _pickStart(DateTime today) async {
    final day = await pickDay(
      context,
      start: _draft.startsOn,
      first: DateTime(today.year - 1, today.month, today.day + 1),
      last: DateTime(today.year + 1, today.month, today.day - 1),
    );
    if (day == null || !mounted) return;
    final end = _draft.endsOn;
    _change(
      _draft.copyWith(
        startsOn: day,
        // A course keeps its length.
        endsOn: end == null
            ? null
            : () => DateTime(day.year, day.month, day.day + daysBetween(_draft.startsOn, end)),
      ),
    );
  }

  Future<void> _pickEnd(DateTime today) async {
    final end = await showAppSheet<_End>(
      context,
      title: 'End date',
      builder: (_) => _EndSheet(starts: _draft.startsOn, today: today, ends: _draft.endsOn),
    );
    if (end != null && mounted) _change(_draft.copyWith(endsOn: () => end.day));
  }
}

/// Says it when the medicine is not for somebody of this age. The choice stays theirs.
class _TooYoung extends StatelessWidget {
  const _TooYoung(this.warning);

  /// Null most of the time.
  final String? warning;

  @override
  Widget build(BuildContext context) => Unfold(
    child: switch (warning) {
      null => null,
      final words => Padding(
        key: ValueKey(words),
        padding: const EdgeInsets.only(top: Gap.s),
        child: Panel(
          color: context.pal.warnSoft,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                if (context.roomy) Icon(Icons.health_and_safety_rounded, color: context.pal.warn),
                Expanded(child: Text(words, style: context.text.bodyMedium)),
              ],
            ),
          ),
        ),
      ),
    },
  );
}

/// The reminder as it will be: its capsule, how much to take and when.
class _Preview extends StatelessWidget {
  const _Preview(this.draft, {this.reads});

  final Reminder draft;

  /// Whoever takes it sees the dose in this language too.
  final DoseLanguage? reads;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Column(
      children: [
        LiveCapsule(a: Color(draft.colorA), b: Color(draft.colorB)),
        const SizedBox(height: Gap.m),
        OneLine(doseWords(draft), align: TextAlign.center, style: context.text.titleMedium!),
        const SizedBox(height: 2),
        Text(
          wholeTimes(scheduleWords(draft)),
          textAlign: TextAlign.center,
          style: context.text.bodySmall,
        ),
        Unfold(
          child: switch (reads == null ? null : doseIn(reads!, draft)) {
            null => null,
            final words => InLanguage(reads!, words, align: TextAlign.center, key: ValueKey(words)),
          },
        ),
      ],
    ),
  );
}

/// Products that may be meant: what was bought before, then whatever fits the letters typed.
class _Offers extends ConsumerWidget {
  const _Offers(this.typed, {required this.onChosen});

  final String typed;
  final ValueChanged<Product> onChosen;

  static const _most = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(_offersProvider(typed.trim()));
    if (offers.isEmpty) return const SizedBox(width: double.infinity);
    final small = context.text.bodySmall!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, Gap.m, 4, Gap.s),
          child: Semantics(
            header: true,
            child: Text(typed.isEmpty ? 'Bought before' : 'In our shop', style: small),
          ),
        ),
        PanelGroup(
          children: [
            for (final p in offers.take(_most))
              CareRow(
                key: ValueKey(p.id),
                picture: MedicineArt.product(p, size: 44),
                title: p.name,
                // Two makers may sell the same medicine under the same name.
                under: [if (typed.isNotEmpty) Text(p.maker, style: small)],
                onTap: () => onChosen(p),
                control: Padding(
                  padding: const EdgeInsets.only(right: CareRow.side),
                  child: Icon(Icons.north_west_rounded, size: 18, color: context.pal.muted),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// What the field for the medicine suggests. Before anything is typed: what was bought before and
/// has no reminder yet. After that: what the search finds, with what was bought before on top.
final _offersProvider = Provider.autoDispose.family<List<Product>, String>((ref, typed) {
  final medicines = [
    for (final p in ref.watch(productsProvider))
      if (p.active &&
          p.form != DosageForm.device &&
          (typed.isNotEmpty || p.form != DosageForm.care))
        p,
  ];
  final bought = <String>{
    for (final o in ref.watch(ordersProvider))
      for (final line in o.lines) line.productId,
  };
  if (typed.isNotEmpty) {
    final found = searchProducts(medicines, typed);
    return [
      ...found.where((p) => bought.contains(p.id)),
      ...found.where((p) => !bought.contains(p.id)),
    ];
  }
  final known = {for (final r in ref.watch(remindersProvider)) r.productId};
  final byId = {for (final p in medicines) p.id: p};
  return [
    for (final id in bought)
      if (!known.contains(id)) ?byId[id],
  ];
});

/// The answer of the sheet: a day, or no end at all.
typedef _End = ({DateTime? day});

class _EndSheet extends StatelessWidget {
  const _EndSheet({required this.starts, required this.today, required this.ends});

  final DateTime starts, today;
  final DateTime? ends;

  @override
  Widget build(BuildContext context) {
    void choose(DateTime? day) => Navigator.pop(context, (day: day));
    final check = Icon(Icons.check_rounded, color: context.pal.primaryText);
    return Column(
      children: [
        PanelRow(
          title: 'No end date',
          trailing: ends == null ? check : const SizedBox.shrink(),
          onTap: () => choose(null),
        ),
        for (final days in const [3, 5, 7, 10, 14, 30])
          if (DateTime(starts.year, starts.month, starts.day + days - 1) case final last)
            PanelRow(
              title: count(days, 'day'),
              subtitle: 'Until ${dayTitle(last, today)}',
              trailing: last == ends ? check : const SizedBox.shrink(),
              onTap: () => choose(last),
            ),
        PanelRow(
          title: 'Pick a date',
          icon: Icons.calendar_month_rounded,
          onTap: () async {
            final first = starts.isAfter(today) ? starts : today;
            final day = await pickDay(
              context,
              start: ends ?? first,
              first: first,
              last: DateTime(first.year + 5, first.month, first.day),
            );
            if (day != null) choose(day);
          },
        ),
      ],
    );
  }
}
