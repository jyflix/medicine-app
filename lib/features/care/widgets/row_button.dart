import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// What a [RowButton] is for, which decides its colours.
enum RowTone {
  /// The thing to do now.
  strong,

  /// The usual one.
  soft,

  /// Wants attention.
  warn,

  /// Possible, but not the time for it.
  quiet,

  /// Only the picture, for what few people came for.
  plain,
}

/// The round button at the end of a row, for something that is known by its picture. It looks 40
/// across and is as easy to hit as anything else.
class RowButton extends StatelessWidget {
  const RowButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = RowTone.soft,
    this.haptic = true,
  });

  final IconData icon;

  /// Read by screen readers and shown on a long press.
  final String label;
  final VoidCallback onTap;
  final RowTone tone;

  /// See [Pressable.haptic].
  final bool haptic;

  /// The room it takes, and how much of that is empty on each side.
  static const room = 48.0, rim = 4.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink, edge) = switch (tone) {
      RowTone.strong => (pal.primary, pal.onPrimary, pal.primary),
      RowTone.soft => (pal.soft, pal.onSoft, pal.soft),
      RowTone.warn => (pal.warnSoft, pal.warn, pal.warnSoft),
      RowTone.quiet => (pal.surface, pal.muted, pal.track),
      RowTone.plain => (pal.surface, pal.muted, pal.surface),
    };
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        depth: 0.88,
        haptic: haptic,
        label: label,
        shape: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(rim),
          child: AnimatedContainer(
            duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
            width: room - 2 * rim,
            height: room - 2 * rim,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: back,
              border: Border.all(color: edge, width: 2),
            ),
            child: Swap(
              child: Icon(icon, key: ValueKey(icon), size: 22, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}
