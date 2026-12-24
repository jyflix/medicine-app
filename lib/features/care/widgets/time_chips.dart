import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/pickers.dart';
import '../doses.dart';

/// The times of day a medicine is taken. Tap one to move it, or add another.
class TimeChips extends StatelessWidget {
  const TimeChips({super.key, required this.times, required this.onChanged});

  /// Minutes after midnight, at least one.
  final List<int> times;
  final ValueChanged<List<int>> onChanged;

  /// The engine takes no more in a day.
  static const _most = 8;

  /// Where the clock opens for another dose: the usual hours, far from the ones there are.
  int get _likely => const [8, 20, 14, 22, 11, 17, 6, 2]
      .map((hour) => hour * 60)
      .firstWhere((m) => times.every((t) => (t - m).abs() >= 120), orElse: () => 12 * 60);

  Future<void> _set(BuildContext context, {int? old}) async {
    final picked = await pickMinute(context, old ?? _likely);
    if (picked == null || picked == old || !context.mounted) return;
    if (times.contains(picked)) {
      Toast.show(context, '${minuteLabel(picked)} is there already.', tone: Tone.warn);
      return;
    }
    Haptics.tick();
    onChanged(
      [
        for (final t in times)
          if (t != old) t,
        picked,
      ]..sort(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, words = context.text.titleSmall!;
    Widget chip({
      required String label,
      required Widget child,
      required VoidCallback onTap,
      String? hint,
      Color? fill,
      Widget? after,
    }) => Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: Corner.large,
        border: fill == null ? Border.all(color: pal.line, width: 1.5) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Pressable(
              onTap: onTap,
              label: label,
              hint: hint,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: EdgeInsets.only(left: 16, right: after == null ? 16 : 2),
                  child: Align(widthFactor: 1, heightFactor: 1, child: child),
                ),
              ),
            ),
          ),
          ?after,
        ],
      ),
    );

    return AnimatedSize(
      duration: Motion.reduced(context) ? Duration.zero : Motion.base,
      curve: Motion.out,
      alignment: Alignment.topLeft,
      clipBehavior: Clip.none,
      child: Wrap(
        spacing: Gap.s,
        runSpacing: Gap.s,
        children: [
          for (final t in times)
            chip(
              label: '${DayPart.of(t).label}, ${minuteLabel(t)}',
              hint: 'Changes the time',
              fill: pal.soft,
              onTap: () => _set(context, old: t),
              after: times.length == 1
                  ? null
                  : Pressable(
                      onTap: () => onChanged([...times]..remove(t)),
                      label: 'Remove ${minuteLabel(t)}',
                      shape: const CircleBorder(),
                      child: SizedBox.square(
                        dimension: 48,
                        child: Icon(Icons.close_rounded, size: 18, color: pal.onSoft),
                      ),
                    ),
              child: Text.rich(
                TextSpan(
                  text: '${DayPart.of(t).label}  ',
                  children: [
                    TextSpan(
                      text: minuteLabel(t),
                      style: numberStyle(16, weight: FontWeight.w700, color: pal.onSoft),
                    ),
                  ],
                ),
                style: words.copyWith(color: pal.onSoft, fontWeight: FontWeight.w500),
              ),
            ),
          if (times.length < _most)
            chip(
              label: 'Add a time',
              onTap: () => _set(context),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(Icons.add_rounded, size: 19, color: pal.primaryText),
                  Flexible(
                    child: Text('Add a time', style: words.copyWith(color: pal.primaryText)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
