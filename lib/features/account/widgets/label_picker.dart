import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Short notes as chips: tap a common one to add it, tap it again to take it off, or type
/// one of your own.
class LabelPicker extends StatefulWidget {
  const LabelPicker({
    super.key,
    required this.values,
    required this.common,
    required this.field,
    required this.typed,
    required this.onChanged,
  });

  final List<String> values;

  /// Offered to everybody.
  final List<String> common;

  /// What the text field asks for, such as "Another allergy".
  final String field;

  /// Holds what is being typed, so that saving can pick up a word that was never added.
  final TextEditingController typed;
  final ValueChanged<List<String>> onChanged;

  /// [values] with what is in [typed] added. Several can be typed with commas between.
  static List<String> withTyped(List<String> values, String typed) {
    final all = [...values];
    for (final word in typed.split(RegExp('[,;\n]')).map((w) => w.trim())) {
      final known = all.any((a) => a.toLowerCase() == word.toLowerCase());
      if (word.isNotEmpty && !known) all.add(word[0].toUpperCase() + word.substring(1));
    }
    return all;
  }

  @override
  State<LabelPicker> createState() => _LabelPickerState();
}

class _LabelPickerState extends State<LabelPicker> {
  /// Keeps its order, so nothing jumps away under a finger. One that is taken off stays
  /// here for as long as the sheet is open, in case that was a slip.
  late final _options = [
    ...widget.values.where((v) => !_has(widget.common, v)),
    ...widget.common.map((c) => widget.values.firstWhere((v) => _same(v, c), orElse: () => c)),
  ];

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();
  static bool _has(Iterable<String> all, String one) => all.any((a) => _same(a, one));

  void _add() {
    final all = LabelPicker.withTyped(widget.values, widget.typed.text);
    widget.typed.clear();
    if (all.length == widget.values.length) return;
    Haptics.tick();
    setState(() => _options.insertAll(0, all.where((v) => !_has(_options, v))));
    // A common one that was typed goes by the name it already has.
    widget.onChanged([for (final v in all) _options.firstWhere((o) => _same(o, v))]);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ChoiceChips.multi(
        wraps: true,
        values: widget.values.toSet(),
        options: [
          for (final o in _options)
            Choice(o, o, icon: _has(widget.values, o) ? Icons.close_rounded : Icons.add_rounded),
        ],
        onChanged: (chosen) => widget.onChanged([
          for (final v in widget.values)
            if (chosen.contains(v)) v,
          for (final o in _options)
            if (chosen.contains(o) && !widget.values.contains(o)) o,
        ]),
      ),
      const SizedBox(height: Gap.s),
      AppField(
        label: widget.field,
        controller: widget.typed,
        maxLength: 60,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _add(),
        suffix: ListenableBuilder(
          listenable: widget.typed,
          builder: (context, _) => Springy(
            target: widget.typed.text.trim().isEmpty ? 0 : 1,
            spring: Motion.bouncy,
            builder: (context, t, button) => Transform.scale(
              scale: 0.6 + 0.4 * t,
              child: Opacity(opacity: t.clamp(0, 1), child: t > 0.02 ? button : null),
            ),
            child: RoundButton(
              icon: Icons.add_rounded,
              label: 'Add',
              color: context.pal.primary,
              ink: context.pal.onPrimary,
              onTap: _add,
            ),
          ),
        ),
      ),
    ],
  );
}
