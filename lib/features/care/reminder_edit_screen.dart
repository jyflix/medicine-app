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
import '../common/pickers.dart';
import '../common/removals.dart';
import 'widgets/care_row.dart';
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
        back: 'See your reminders',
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
      next: _isNew && next != null
          ? 'Saved. The first one is ${whenWords(next, now)}.'
          : 'Reminder saved',
    );
    if (!mounted || !isOnTop(context)) return;
    setState(() => _touched = false);
    _leave(ReminderMade.saved);
  }

  void _leave([ReminderMade? how]) =>
      context.canPop() ? context.pop(how) : context.go(Paths.reminders);

  void _delete() {
    final api = ref.read(apiProvider), id = widget.start.id;
    deleteWithUndo(
      context,
      ref,
      id: id,
      said: 'Reminder for ${widget.start.medicine} deleted',
      delete: () => api.deleteReminder(id),
    );
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), me = ref.watch(meProvider);
    final who = me == null ? null : patientOf(me, _draft.patientId);
    final product = ref.row(Col.products, _draft.productId);
    return LeaveGuard(
      fields: [_note],
      dirty: () => _touched || _note.text != widget.start.note,
      child: Form(
        key: _form,
        child: AppPage(
          title: _isNew ? 'New reminder' : 'Edit reminder',
          subtitle: widget.step.isEmpty ? null : widget.step,
          bottom: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CapsuleButton(
                label: 'Save reminder',
                celebrate: false,
                onPressed: () => checkForm(_form) ? _save() : null,
              ),
              if (widget.step.isNotEmpty)
                Pressable(
                  onTap: () {
                    setState(() => _touched = false);
                    _leave(ReminderMade.skipped);
                  },
                  shape: const StadiumBorder(),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    child: Text('Skip this one', style: context.text.labelLarge),
                  ),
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
                  'Who is it for?',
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
                Ask('How much each time?', child: _dose()),
                Ask(
                  'When?',
                  child: TimeChips(
                    times: _draft.times,
                    onChanged: (times) => _change(_draft.copyWith(times: times)),
                  ),
                ),
                const SizedBox(height: Gap.m),
                _days(now),
                Ask(
                  'Before or after food?',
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
                              title: 'More',
                              subtitle: 'How long, what is left at home, a note and the colours.',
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
              helper: product == null ? null : '${product.pack}, from ${product.maker}',
              icon: Icons.medication_rounded,
              controller: _name,
              focusNode: _nameFocus,
              maxLength: 80,
              capitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onChanged: _typed,
              validator: (name) => name!.trim().isEmpty ? 'Which medicine is it?' : null,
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
              'What is it?',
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
                    if (f != DosageForm.device)
                      Choice(f, f == DosageForm.care ? 'Something else' : f.label),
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
          title: 'How much each time?',
          body: 'Write it the way it is on the prescription.',
          hint: 'For example ${usual.first}',
          confirm: 'Use this',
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
          options: const [Choice(false, 'Every day'), Choice(true, 'On chosen days')],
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
    final today = dayOf(now), counts = _draft.stockLeft != null;
    final large = context.largeLetters;
    Widget date(String title, IconData icon, String day, VoidCallback onTap) => PanelRow(
      icon: icon,
      title: title,
      subtitle: large ? day : null,
      value: large ? null : day,
      onTap: onTap,
    );
    return Column(
      key: const ValueKey('more'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Ask(
          'How long?',
          top: 0,
          child: PanelGroup(
            children: [
              date(
                'Starts',
                Icons.play_arrow_rounded,
                dayTitle(_draft.startsOn, now),
                () => _pickStart(today).ignore(),
              ),
              date(
                'Ends',
                Icons.flag_rounded,
                _draft.endsOn == null ? 'No end' : dayTitle(_draft.endsOn!, now),
                () => _pickEnd(today).ignore(),
              ),
            ],
          ),
        ),
        Ask(
          'What is left at home',
          child: PanelGroup(
            children: [
              SwitchRow(
                icon: Icons.inventory_2_outlined,
                title: 'Count what is left',
                subtitle: 'Every dose you tick off counts down, and we say when to buy more.',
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
          'Capsule colours',
          hint: 'To know it at a glance.',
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
        if (!_isNew) ...[
          const SizedBox(height: Gap.xl),
          RemoveRow('Delete reminder', onTap: _delete),
        ],
      ],
    );
  }

  int _likelyUnits() {
    final product = ref.read(backendProvider).db.find(Col.products, _draft.productId);
    return (product == null ? null : unitsInPack(product)) ?? 10;
  }

  Widget _stock(BuildContext context) {
    final unit = unitOf(_draft.form);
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
        null => 'How many?',
        final n when n > most => 'At most ${most == 10000 ? '10,000' : '1,000'}',
        _ => null,
      },
    );
    final left = number('Left now', _left, 10000, (n) {
      _change(_draft.copyWith(stockLeft: () => n));
    });
    final warnAt = number('Warn me at', _warnAt, 1000, (n) {
      _change(_draft.copyWith(refillAt: n));
    });
    final side = MediaQuery.textScalerOf(context).scale(16) < 21;
    return Padding(
      key: const ValueKey('stock'),
      padding: const EdgeInsets.only(top: Gap.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (side)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Expanded(child: left),
                Expanded(child: warnAt),
              ],
            )
          else ...[
            left,
            const SizedBox(height: Gap.m),
            warnAt,
          ],
          const SizedBox(height: Gap.s),
          Semantics(
            container: true,
            child: Text(
              '${stockWords(_draft)}. The warning comes at ${count(_draft.refillAt, unit)}.',
              style: context.text.bodySmall,
            ),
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
      title: 'How long?',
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

/// The reminder as it will be: its capsule and the whole of it in one sentence.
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
        Text(
          wholeTimes(
            [
              '${draft.dose} at ${timesWords(draft.times)}',
              if (draft.weekdays.isNotEmpty) 'on ${daysWords(draft.weekdays)}',
              // In one piece, or "food" could end up in a line of its own.
              if (draft.meal != MealTiming.any)
                draft.meal.label.toLowerCase().replaceAll(' ', '\u00a0'),
            ].join(', '),
          ),
          textAlign: TextAlign.center,
          style: context.text.titleMedium,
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
    final shown = offers.take(_most), longest = CareRow.longestWord(shown.map((p) => p.name));
    return Padding(
      padding: const EdgeInsets.only(top: Gap.s),
      child: PanelGroup(
        children: [
          for (final p in shown)
            CareRow(
              key: ValueKey(p.id),
              picture: MedicineArt.product(p, size: 42),
              alike: longest,
              title: p.name,
              // Two makers may sell the same medicine under the same name.
              subtitle: typed.isEmpty ? 'Bought before' : '${p.pack}, ${p.maker}',
              control: Icon(Icons.north_west_rounded, size: 18, color: context.pal.muted),
              room: 18,
              onTap: () => onChosen(p),
            ),
        ],
      ),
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
          title: 'No end',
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
          title: 'Choose the last day',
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
