import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';
import '../common/layout.dart';

/// One step of a [StepBar]: what is there, and what takes people to it.
typedef StepTo = ({String name, VoidCallback go});

/// Goes back and forth through days or months, one at a time. The name in the middle opens a
/// calendar, for a jump straight to one of them.
class StepBar extends StatelessWidget {
  const StepBar({
    super.key,
    required this.at,
    required this.name,
    this.note,
    required this.hint,
    required this.onChoose,
    required this.back,
    required this.on,
  });

  /// The day or the month on show. When it changes, so does the name, with a small lift.
  final DateTime at;
  final String name;

  /// A quiet line below the name, such as "12 entries".
  final String? note;

  /// What a tap on the name does, for screen readers.
  final String hint;
  final VoidCallback onChoose;

  /// What is before and after it. Null where there is nothing to see.
  final StepTo? back, on;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: context.pal.sunken, shape: const StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          _arrow(Icons.chevron_left_rounded, back),
          Expanded(
            child: Pressable(
              onTap: onChoose,
              label: [name, ?note?.trim()].where((words) => words.isNotEmpty).join(', '),
              hint: hint,
              shape: const StadiumBorder(),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(heightFactor: 1, child: _name(context)),
              ),
            ),
          ),
          _arrow(Icons.chevron_right_rounded, on),
        ],
      ),
    ),
  );

  Widget _name(BuildContext context) {
    final style = context.text.titleMedium!;
    final words = lineWidth(name, style, MediaQuery.textScalerOf(context));
    return LayoutBuilder(
      builder: (context, box) => Swap(
        // Letters get larger, the arrows on both sides do not get narrower.
        child: FittedBox(
          key: ValueKey(at),
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: Gap.s,
                children: [
                  // The name goes without its picture rather than get smaller.
                  if (words + Gap.s + 20 <= box.maxWidth)
                    Icon(Icons.calendar_month_rounded, size: 20, color: context.pal.primaryText),
                  Text(name, style: style),
                ],
              ),
              if (note case final note?) Text(note, style: context.text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _arrow(IconData icon, StepTo? to) => to == null
      ? const SizedBox.square(dimension: 48)
      : RoundButton(icon: icon, label: to.name, onTap: to.go);
}
