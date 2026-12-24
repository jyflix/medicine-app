import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// Chooses the month and year printed on a pack: one tap for the year, one for the month.
class MonthPicker extends StatefulWidget {
  const MonthPicker({super.key, required this.value, required this.now, required this.onChanged});

  /// Any day of the chosen month. Null until there is one.
  final DateTime? value;
  final DateTime now;

  /// Hands over the last day of the month, because that is how long the pack is good for.
  final ValueChanged<DateTime> onChanged;

  @override
  State<MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends State<MonthPicker> {
  /// Most packs come in with a year or two to go.
  late int _year = widget.value?.year ?? widget.now.year + 1;

  @override
  void didUpdateWidget(MonthPicker old) {
    super.didUpdateWidget(old);
    if (widget.value case final value? when value != old.value) _year = value.year;
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now, value = widget.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips(
          value: _year,
          onChanged: (year) => setState(() => _year = year),
          options: [for (var year = now.year; year <= now.year + 10; year++) Choice(year, '$year')],
        ),
        const SizedBox(height: Gap.s),
        LayoutBuilder(
          builder: (context, box) {
            final perRow = MediaQuery.textScalerOf(context).scale(16) < 23 ? 4 : 3;
            final width = (box.maxWidth - (perRow - 1) * Gap.s) / perRow;
            return Wrap(
              spacing: Gap.s,
              runSpacing: Gap.s,
              children: [
                for (var month = 1; month <= 12; month++)
                  SizedBox(
                    width: width,
                    child: _Month(
                      // The last day of it.
                      DateTime(_year, month + 1, 0),
                      chosen: value != null && value.year == _year && value.month == month,
                      past: _year == now.year && month < now.month,
                      onTap: widget.onChanged,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Month extends StatelessWidget {
  const _Month(this.last, {required this.chosen, required this.past, required this.onTap});

  final DateTime last;
  final bool chosen;
  final bool past;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: past ? null : () => onTap(last),
      label: monthLabel(last),
      selected: chosen,
      depth: 0.93,
      shape: const StadiumBorder(),
      child: Springy(
        target: chosen ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, t, _) {
          final on = t.clamp(0.0, 1.0);
          return DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: past ? null : pal.sunken,
            ),
            child: CustomPaint(
              painter: _Fill(t, pal.primary),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  child: Text(
                    monthLabel(last).substring(0, 3),
                    style: context.text.titleSmall!.copyWith(
                      color: past
                          ? pal.muted.withValues(alpha: 0.6)
                          : Color.lerp(pal.ink, pal.onPrimary, on),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The marker of the chosen month. It grows out of the middle like a drop.
class _Fill extends CustomPainter {
  const _Fill(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.height + (size.width - size.height) * t,
      height: size.height * t.clamp(0, 1),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(box.height / 2)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Fill old) => t != old.t || color != old.color;
}
