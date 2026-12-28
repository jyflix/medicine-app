import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'motion.dart';
import 'pressable.dart';
import 'row_parts.dart';
import 'toast.dart' show Tone;
import 'whole_words.dart';

/// One line in a `PanelGroup`: an icon, words and something on the right.
///
/// No word of the title is torn to make everything fit. With large letters, or on a small phone,
/// the [value] goes below the title first, then the picture goes, then a wide [trailing] gets a
/// line of its own, and at last the title gets smaller. The rows of one group do that together,
/// so that they look alike, except for the size of their titles.
class PanelRow extends StatelessWidget {
  const PanelRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.open,
    this.tone = Tone.plain,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;

  /// Left out when text is very large, so that long words have room.
  final IconData? icon;

  /// Replaces [icon] with any small widget, such as an avatar. It has to know how wide it is.
  final Widget? leading;

  /// Replaces the arrow shown when the row is tappable. It has to know how wide it is.
  final Widget? trailing;

  /// Short text on the right, such as an amount.
  final String? value;
  final VoidCallback? onTap;

  /// For a row that opens something right below itself: whether that is open now. The arrow turns
  /// over, and screen readers say it too.
  final bool? open;

  /// [Tone.bad] for rows such as "Sign out".
  final Tone tone;

  /// Whether it can be used now. A row that cannot is quieter, but still easy to read.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, roomy = context.roomy;
    final (ink, well, iconInk) = tone == Tone.bad
        ? (pal.bad, pal.badSoft, pal.bad)
        : enabled
        ? (pal.ink, pal.soft, pal.onSoft)
        : (pal.muted, pal.line, pal.muted);
    final end = trailing ?? (open == null ? null : FoldArrow(open: open!));
    final arrow = end == null && onTap != null && tone != Tone.bad;
    final row = RowParts(
      careful: !roomy,
      endGap: arrow ? 6 : 12,
      lead: leading ?? (icon == null || !roomy ? null : IconWell(icon!, color: well, ink: iconInk)),
      title: WholeWords(
        child: Text(title, style: context.text.titleMedium!.copyWith(color: ink)),
      ),
      subtitle: subtitle == null ? null : Text(subtitle!, style: context.text.bodySmall),
      value: value == null
          ? null
          : Text(
              value!,
              style: numberStyle(15, weight: FontWeight.w600, color: pal.ink),
            ),
      end: arrow ? Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22) : end,
    );
    if (onTap == null || !enabled) return row;
    final button = Pressable(onTap: onTap, depth: 0.985, child: row);
    if (open == null) return button;
    return MergeSemantics(
      child: Semantics(expanded: open, child: button),
    );
  }
}

/// Points down at what a tap opens, and up again once it is open.
class FoldArrow extends StatelessWidget {
  const FoldArrow({super.key, required this.open, this.size = 24});

  final bool open;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Springy(
      target: open ? 0.5 : 0,
      builder: (context, turn, arrow) =>
          RotationTransition(turns: AlwaysStoppedAnimation(turn), child: arrow),
      child: Icon(Icons.expand_more_rounded, size: size, color: context.pal.muted),
    ),
  );
}

/// An icon sitting in a soft circle.
class IconWell extends StatelessWidget {
  const IconWell(this.icon, {super.key, this.color, this.ink, this.size = 42});

  final IconData icon;

  /// Of the circle. Null uses the quiet tint of the role.
  final Color? color;

  /// Of the icon. Null uses the colour that goes with that tint.
  final Color? ink;

  /// Across the circle.
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(shape: BoxShape.circle, color: color ?? context.pal.soft),
    child: SizedBox.square(
      dimension: size,
      child: Icon(icon, size: size * 0.52, color: ink ?? context.pal.onSoft),
    ),
  );
}
