import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Words that people often need, in a row above the field. A tap puts them into the field,
/// where they can still be changed.
class QuickReplies extends StatelessWidget {
  const QuickReplies({
    super.key,
    required this.replies,
    required this.onPick,
    required this.side,
    this.onMore,
    this.show,
    this.next,
  });

  final List<String> replies;
  final ValueChanged<String> onPick;

  /// The page margin. The row runs out to the edge of the screen when it is long.
  final double side;

  /// Opens the whole collection, for those who have one.
  final VoidCallback? onMore;

  /// Answers with something from the shelf.
  final ({String label, VoidCallback onTap})? show;

  /// Goes on to somebody else. Comes first and stands out.
  final ({String label, VoidCallback onTap})? next;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: side),
    child: Row(
      spacing: Gap.s,
      children: [
        if (next case final next?)
          ReplyChip(
            label: next.label,
            icon: Icons.arrow_forward_rounded,
            onTap: next.onTap,
            color: context.pal.primary,
            ink: context.pal.onPrimary,
          ),
        if (onMore != null)
          ReplyChip(
            label: 'Saved replies',
            icon: Icons.bookmarks_outlined,
            onTap: onMore!,
            color: context.pal.soft,
            ink: context.pal.onSoft,
          ),
        if (show case final show?)
          ReplyChip(
            label: show.label,
            hint: 'Opens the shelf',
            icon: Icons.medication_rounded,
            onTap: show.onTap,
            color: context.pal.soft,
            ink: context.pal.onSoft,
          ),
        for (final words in replies)
          ReplyChip(label: words, hint: 'Puts it into the message', onTap: () => onPick(words)),
      ],
    ),
  );
}

/// One of the capsules above the field.
class ReplyChip extends StatelessWidget {
  const ReplyChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.hint,
    this.color,
    this.ink,
  });

  final String label;
  final String? hint;
  final IconData? icon;
  final VoidCallback? onTap;

  /// Plain chips are white with a thin line around them.
  final Color? color, ink;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = this.ink ?? pal.ink;
    return Pressable(
      onTap: onTap,
      label: label,
      hint: hint,
      depth: 0.94,
      shape: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: color ?? pal.surface,
            shape: StadiumBorder(side: BorderSide(color: color ?? pal.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (icon != null) Icon(icon, size: 18, color: ink),
                Text(label, style: context.text.labelMedium!.copyWith(color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
