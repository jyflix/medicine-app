import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';

/// Makes anything tappable: it gives under the finger and springs back.
///
/// Wrap cards, tiles and custom buttons in this instead of an InkWell.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.depth = 0.965,
    this.label,
    this.hint,
    this.selected,
    this.nested = false,
    this.haptic = true,
    this.shape = const RoundedRectangleBorder(borderRadius: Corner.large),
    this.ring,
  });

  /// Null disables it.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  /// How far it shrinks when held. Large cards want a value closer to 1.
  final double depth;

  /// Read aloud instead of the child's own text.
  final String? label;

  /// Read aloud last. Says what a tap does, such as "Opens Care".
  final String? hint;

  /// For one of several choices, or for something to turn on and off: whether it is on. Null for
  /// everything else.
  final bool? selected;

  /// Whether there are more buttons inside something with a [label]. They are then read after
  /// it. Wrap what [label] already says in an [ExcludeSemantics].
  final bool nested;

  /// Whether the phone answers a tap with [Haptics.tap]. Turn it off when [onTap] has an answer of
  /// its own.
  final bool haptic;

  /// Outline drawn when reached with a keyboard.
  final ShapeBorder shape;

  /// Its colour, for something in colours of its own. Left out, it is that of the role.
  final Color? ring;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _focused = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  void _tap() {
    if (widget.haptic) Haptics.tap();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    Widget child = Springy(
      target: _down ? widget.depth : 1,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: widget.child,
    );
    if (_focused) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: switch (widget.shape) {
            final OutlinedBorder s => s.copyWith(
              side: BorderSide(color: widget.ring ?? context.pal.primaryText, width: 2.5),
            ),
            final s => s,
          },
        ),
        child: child,
      );
    }
    // On its own for screen readers. Otherwise the words around a lone button would be read as
    // a part of it, and a button on a row that can be tapped too would swallow the row.
    return Semantics(
      container: true,
      explicitChildNodes: widget.nested,
      button: true,
      enabled: on,
      selected: widget.selected,
      label: widget.label,
      hint: widget.hint,
      excludeSemantics: widget.label != null && !widget.nested,
      onTap: on ? _tap : null,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (f) => setState(() => _focused = f),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _tap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: on ? (_) => _set(true) : null,
          onTapUp: on ? (_) => _set(false) : null,
          onTapCancel: on ? () => _set(false) : null,
          onTap: on ? _tap : null,
          onLongPress: widget.onLongPress,
          child: child,
        ),
      ),
    );
  }
}
