import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Something to do with a conversation. The [main] one goes on to somebody else, and a [good] one
/// brings this conversation to an end.
@immutable
final class ChatAction {
  const ChatAction(
    this.label, {
    required this.icon,
    required this.onTap,
    this.main = false,
    this.good = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool main, good;
}

/// A row above the field: first what there is to do, then words that people often need. A tap on
/// those puts them into the field, where they can still be changed.
class QuickReplies extends StatelessWidget {
  const QuickReplies({
    super.key,
    this.actions = const [],
    required this.replies,
    required this.onPick,
    required this.side,
  });

  final List<ChatAction> actions;
  final List<String> replies;
  final ValueChanged<String> onPick;

  /// The page margin. The row runs out to the edge of the screen when it is long.
  final double side;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: side),
    child: Row(
      spacing: Gap.s,
      children: [
        for (final action in actions) ChatChip(action),
        for (final words in replies)
          _Chip(
            words,
            hint: 'Puts it into the message',
            back: context.pal.surface,
            edge: context.pal.line,
            ink: context.pal.ink,
            onTap: () => onPick(words),
          ),
      ],
    ),
  );
}

/// A [ChatAction] as a capsule.
class ChatChip extends StatelessWidget {
  const ChatChip(this.action, {super.key});

  final ChatAction action;

  @override
  Widget build(BuildContext context) {
    final ChatAction(:label, :icon, :onTap, :main, :good) = action;
    final pal = context.pal;
    final (back, ink) = main
        ? (pal.primary, pal.onPrimary)
        : good
        ? (pal.goodSoft, pal.good)
        : (pal.soft, pal.onSoft);
    return _Chip(label, icon: icon, back: back, ink: ink, onTap: onTap);
  }
}

class _Chip extends StatelessWidget {
  const _Chip(
    this.label, {
    this.icon,
    this.hint,
    required this.back,
    this.edge,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final String? hint;
  final Color back, ink;

  /// The thin line around it. Null when there is none.
  final Color? edge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: label,
    hint: hint,
    depth: 0.94,
    shape: const StadiumBorder(),
    child: Padding(
      // Looks 38 high and is as easy to hit as anything else.
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: back,
          shape: StadiumBorder(side: BorderSide(color: edge ?? back)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
    ),
  );
}
