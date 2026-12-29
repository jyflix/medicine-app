import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/layout.dart';
import '../../common/on_paper.dart';
import '../../staff/large_text.dart';

/// Copies from the paper how a medicine with this [name] is taken, beginning with [start]. Null
/// when nothing was changed, and empty when it does not stand there after all.
Future<Directions?> askDirections(BuildContext context, String name, Directions? start) =>
    showAppSheet<Directions>(
      context,
      title: name,
      builder: (_) => _Form(start ?? const Directions()),
    );

class _Form extends StatefulWidget {
  const _Form(this.start);

  final Directions start;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late Directions _now = widget.start;
  late final TextEditingController _note;

  /// How many days, or [_always]. Null until somebody says so: a course of five days that nobody
  /// gave an end would be remembered for ever.
  late int? _length = widget.start.isEmpty ? null : widget.start.days ?? _always;

  static const _always = 0;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: widget.start.note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _write(Directions next) => setState(() => _now = next);

  @override
  Widget build(BuildContext context) {
    final d = _now, had = !widget.start.isEmpty, needsLength = d.hasTimes && _length == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Gap.s),
        _Amount(
          'Morning',
          Icons.wb_twilight_rounded,
          d.morning,
          (a) => _write(d.copyWith(morning: a)),
        ),
        const SizedBox(height: Gap.m),
        _Amount('Noon', Icons.wb_sunny_rounded, d.noon, (a) => _write(d.copyWith(noon: a))),
        const SizedBox(height: Gap.m),
        _Amount('Night', Icons.bedtime_rounded, d.night, (a) => _write(d.copyWith(night: a))),
        const _Name('Food'),
        ChoiceChips<MealTiming>(
          wraps: true,
          options: [
            for (final m in const [
              MealTiming.any,
              MealTiming.before,
              MealTiming.after,
              MealTiming.withFood,
            ])
              Choice(m, m.label),
          ],
          value: d.meal,
          onChanged: (meal) => _write(d.copyWith(meal: meal)),
        ),
        const _Name('Days'),
        ChoiceChips<int>(
          wraps: true,
          options: [
            for (final n in {3, 5, 7, 10, 30, ?widget.start.days}.toList()..sort())
              Choice(n, n == 1 ? '1 day' : '$n days'),
            const Choice(_always, 'Every day'),
          ],
          value: _length,
          onChanged: (length) {
            _length = length;
            _write(d.copyWith(days: () => length == _always ? null : length));
          },
        ),
        const SizedBox(height: Gap.l),
        AppField(
          controller: _note,
          label: 'Note',
          hint: '2 puffs when needed',
          icon: Icons.edit_note_rounded,
          capitalization: TextCapitalization.none,
          textInputAction: TextInputAction.done,
          maxLength: 200,
          onChanged: (note) => _write(d.copyWith(note: note.trim())),
        ),
        Unfold(
          child: d.isEmpty || needsLength
              ? null
              : Padding(
                  key: const ValueKey('words'),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: _Preview(capital(d.words)),
                ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: switch (d.isEmpty) {
            _ when needsLength => 'Select days',
            true when had => 'Remove directions',
            _ => 'Save',
          },
          celebrate: false,
          onPressed: needsLength || (d.isEmpty && !had)
              ? null
              : () => Navigator.pop(context, d.isEmpty ? const Directions() : d),
        ),
      ],
    );
  }
}

/// The name of a group of chips in the sheet.
class _Name extends StatelessWidget {
  const _Name(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.xl, bottom: Gap.xs),
    child: Semantics(header: true, child: Text(words, style: context.text.titleSmall)),
  );
}

/// The line that the customer will read.
class _Preview extends StatelessWidget {
  const _Preview(this.words);

  final String words;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.soft, borderRadius: Corner.medium),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          spacing: Gap.m,
          children: [
            Icon(Icons.schedule_rounded, size: 22, color: pal.onSoft),
            Expanded(
              child: Stretch(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: double.infinity,
                  child: _Tied(words, style: context.text.titleSmall!.copyWith(color: pal.onSoft)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Directions that go on in the next line after a comma, so that "5 days" stays together.
class _Tied extends StatelessWidget {
  const _Tied(this.words, {required this.style});

  final String words;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Text(tied(context, words, style, box.maxWidth), style: style),
  );
}

/// How much of it at one time of the day, as it stands on a paper: 0, a half, 1 or 2.
class _Amount extends StatelessWidget {
  const _Amount(this.time, this.icon, this.amount, this.onChanged);

  final String time;
  final IconData icon;
  final double amount;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, taken = amount > 0;
    final words = ExcludeSemantics(
      child: Row(
        spacing: 10,
        children: [
          Icon(icon, size: 22, color: taken ? pal.primaryText : pal.muted),
          Text(time, style: context.text.titleSmall),
        ],
      ),
    );
    final tabs = Semantics(
      container: true,
      explicitChildNodes: true,
      label: time,
      child: CapsuleTabs<double>(
        options: [for (final a in doseAmounts) Choice(a, a == 0.5 ? '½' : '${a.round()}')],
        value: amount,
        onChanged: onChanged,
      ),
    );
    return isLargeText(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.xs,
            children: [words, tabs],
          )
        : Row(
            children: [
              SizedBox(width: 40 + 72 * context.letters, child: words),
              Expanded(child: tabs),
            ],
          );
  }
}

/// How a medicine is taken, below its name, or a quiet button to write that down. A tap leads to
/// both.
class DirectionsLine extends StatelessWidget {
  const DirectionsLine(this.name, this.directions, {super.key, required this.onChanged});

  /// Of the medicine.
  final String name;
  final Directions? directions;
  final ValueChanged<Directions> onChanged;

  Future<void> _ask(BuildContext context) async {
    final next = await askDirections(context, name, directions);
    if (next != null) onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final d = directions;
    final words = d == null || d.isEmpty ? null : capital(d.words);
    const card = RoundedRectangleBorder(borderRadius: Corner.medium);
    // The button hugs its words, and what was written takes the whole line.
    return Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        shape: words == null ? const StadiumBorder() : card,
        depth: 0.97,
        label: words == null ? 'Add directions for $name' : '$words. Edit',
        onTap: () => _ask(context).ignore(),
        child: words == null ? _offer(context) : _written(context, words),
      ),
    );
  }

  Widget _offer(BuildContext context) {
    final pal = context.pal;
    return Padding(
      // Looks 40 high and is as easy to hit as anything else.
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: DecoratedBox(
        decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.soft),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(Icons.add_rounded, size: 20, color: pal.onSoft),
                Flexible(
                  child: Text(
                    'Add directions',
                    style: context.text.titleSmall!.copyWith(color: pal.onSoft),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _written(BuildContext context, String words) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.sunken, borderRadius: Corner.medium),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            spacing: 10,
            children: [
              Icon(Icons.schedule_rounded, size: 20, color: pal.primaryText),
              Expanded(
                child: _Tied(words, style: context.text.bodySmall!.copyWith(color: pal.ink)),
              ),
              Icon(Icons.edit_outlined, size: 18, color: pal.muted),
            ],
          ),
        ),
      ),
    );
  }
}
