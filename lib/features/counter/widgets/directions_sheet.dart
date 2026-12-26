import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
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
    final d = _now, quiet = context.text.labelMedium!.copyWith(color: context.pal.muted);
    final had = !widget.start.isEmpty, needsLength = d.hasTimes && _length == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Copy how the doctor wants it taken.', style: context.text.bodySmall),
        const SizedBox(height: Gap.l),
        _Amount('Morning', d.morning, (a) => _write(d.copyWith(morning: a))),
        const SizedBox(height: Gap.s),
        _Amount('Noon', d.noon, (a) => _write(d.copyWith(noon: a))),
        const SizedBox(height: Gap.s),
        _Amount('Night', d.night, (a) => _write(d.copyWith(night: a))),
        const SizedBox(height: Gap.l),
        ChoiceChips<MealTiming>(
          wraps: true,
          options: [
            for (final m in const [
              MealTiming.any,
              MealTiming.before,
              MealTiming.withFood,
              MealTiming.after,
            ])
              Choice(m, m.label),
          ],
          value: d.meal,
          onChanged: (meal) => _write(d.copyWith(meal: meal)),
        ),
        const SizedBox(height: Gap.l),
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
          label: 'Anything else',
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
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 2,
                      children: [
                        Text('The customer reads', style: quiet),
                        Stretch(
                          alignment: Alignment.topLeft,
                          child: Text(capital(d.words), style: context.text.titleMedium),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: switch (d.isEmpty) {
            _ when needsLength => 'For how many days?',
            true when had => 'Take the directions off',
            _ => 'Save the directions',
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

/// How much of it at one time of the day, as it stands on a paper: 0, a half, 1 or 2.
class _Amount extends StatelessWidget {
  const _Amount(this.time, this.amount, this.onChanged);

  final String time;
  final double amount;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final large = isLargeText(context);
    final words = ExcludeSemantics(child: Text(time, style: context.text.titleMedium));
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
    return large
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.xs,
            children: [words, tabs],
          )
        : Row(
            children: [
              SizedBox(width: 92, child: words),
              Expanded(child: tabs),
            ],
          );
  }
}

/// How a medicine is taken, below its name, or a quiet offer to write that down. A tap leads to
/// both.
class DirectionsLine extends StatelessWidget {
  const DirectionsLine(this.name, this.directions, {super.key, required this.onChanged});

  /// Of the medicine.
  final String name;
  final Directions? directions;
  final ValueChanged<Directions> onChanged;

  @override
  Widget build(BuildContext context) {
    final d = directions, pal = context.pal;
    final words = d == null || d.isEmpty ? null : capital(d.words);
    return Pressable(
      shape: RoundedRectangleBorder(borderRadius: Corner.small),
      label: words == null ? 'Add directions for $name' : '$words. Change',
      onTap: () async {
        final next = await askDirections(context, name, d);
        if (next != null) onChanged(next);
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          spacing: 6,
          children: [
            Icon(
              words == null ? Icons.add_rounded : Icons.schedule_rounded,
              size: 18,
              color: pal.primaryText,
            ),
            Expanded(
              child: Stretch(
                alignment: Alignment.centerLeft,
                child: Text(
                  words ?? 'Add directions',
                  style: words == null
                      ? context.text.labelLarge!.copyWith(color: pal.primaryText)
                      : context.text.bodySmall!.copyWith(color: pal.ink),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
