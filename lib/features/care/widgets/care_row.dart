import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/one_line.dart';
import 'letters.dart';

/// A row about a medicine, a plan or a prescription: its picture, its name on one line, the one
/// thing to know about it right below, and something to do on the right.
///
/// It has the same shape at every text size of the app: a name that is too long for its line gets
/// a little smaller before anything moves.
class CareRow extends StatelessWidget {
  const CareRow({
    super.key,
    required this.picture,
    required this.title,
    this.under = const [],
    this.onTap,
    this.control,
    this.quiet = false,
  });

  final Widget picture;
  final String title;

  /// Below the name, from top to bottom.
  final List<Widget> under;
  final VoidCallback? onTap;

  /// Replaces the arrow on the right. It comes with its own distance from the edge of the panel,
  /// so that a round one can be larger to touch than to look at.
  final Widget? control;

  /// Not in use at the moment, such as a reminder that is paused.
  final bool quiet;

  /// From the edge of the panel to the words and pictures, and from the words to the control.
  static const side = 18.0, apart = Gap.s;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final end =
        control ??
        (onTap == null
            ? const SizedBox(width: side)
            : Padding(
                padding: const EdgeInsets.only(right: side),
                child: Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22),
              ));
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OneLine(
          title,
          style: context.text.titleMedium!.copyWith(color: quiet ? pal.muted : pal.ink),
        ),
        ...under,
      ],
    );
    final row = context.largeLetters
        ? Padding(
            padding: const EdgeInsets.fromLTRB(side, 14, 0, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.s,
              children: [
                Row(children: [picture, const Spacer(), end]),
                Padding(
                  padding: const EdgeInsets.only(right: side),
                  child: words,
                ),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(side, 12, 0, 12),
            child: Row(
              children: [
                picture,
                const SizedBox(width: 14),
                Expanded(child: words),
                const SizedBox(width: apart),
                end,
              ],
            ),
          );
    return onTap == null ? row : Pressable(onTap: onTap, depth: 0.985, child: row);
  }
}
