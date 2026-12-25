import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'bubble.dart';

/// Where messages are written: a photo on the left, the words in the middle and the way out
/// always on the right.
class Composer extends StatelessWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.focus,
    required this.fieldKey,
    required this.photo,
    required this.onAddPhoto,
    required this.onDropPhoto,
    required this.onSend,
    required this.hint,
  });

  final TextEditingController controller;
  final FocusNode focus;

  /// On the coloured shape around the words, which a message leaves from.
  final Key fieldKey;

  /// A photo that goes along with the words.
  final String? photo;
  final VoidCallback onAddPhoto, onDropPhoto, onSend;
  final String hint;

  /// The longest message the pharmacy takes, and when to say how much is left of it.
  static const _most = 1000, _soon = 100;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, focus]),
    builder: (context, _) {
      final pal = context.pal, length = controller.text.characters.length;
      final ready = photo != null || controller.text.trim().isNotEmpty;
      final left = _most - length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Round(
                icon: Icons.add_a_photo_outlined,
                label: 'Add a photo',
                color: Colors.transparent,
                ink: pal.primaryText,
                onTap: onAddPhoto,
              ),
              const SizedBox(width: Gap.xs),
              Expanded(
                child: AnimatedContainer(
                  key: fieldKey,
                  duration: Motion.quick,
                  constraints: const BoxConstraints(minHeight: 48),
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: focus.hasFocus ? pal.primaryText : pal.line,
                      width: focus.hasFocus ? 1.6 : 1,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Unfold(
                        child: switch (photo) {
                          null => null,
                          final photo => _Staged(photo, key: ValueKey(photo), onDrop: onDropPhoto),
                        },
                      ),
                      Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        includeSemantics: false,
                        onKeyEvent: _key,
                        child: TextField(
                          controller: controller,
                          focusNode: focus,
                          minLines: 1,
                          maxLines: _linesFor(context),
                          style: context.text.bodyLarge,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          textCapitalization: TextCapitalization.sentences,
                          inputFormatters: [LengthLimitingTextInputFormatter(_most)],
                          decoration: InputDecoration(
                            hintText: context.roomy ? hint : 'Write',
                            hintStyle: context.text.bodyLarge!.copyWith(color: pal.muted),
                            hintMaxLines: 1,
                            filled: false,
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: kWordsPadding,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Gap.s),
              Springy(
                target: ready ? 1 : 0.9,
                spring: Motion.bouncy,
                builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                child: _Round(
                  icon: Icons.arrow_upward_rounded,
                  label: 'Send',
                  color: ready ? pal.primary : pal.sunken,
                  ink: ready ? pal.onPrimary : pal.muted,
                  onTap: ready ? onSend : null,
                ),
              ),
            ],
          ),
          Unfold(
            child: left > _soon
                ? null
                : Padding(
                    key: const ValueKey('left'),
                    padding: const EdgeInsets.fromLTRB(68, Gap.xs, 0, 0),
                    child: Text(
                      left == 0
                          ? 'No more letters fit in one message'
                          : '${count(left, 'letter')} left',
                      style: context.text.bodySmall,
                    ),
                  ),
          ),
        ],
      );
    },
  );

  /// At a desk Enter sends, and Shift with Enter begins a new line. The keyboard of a phone
  /// has its key for new lines, and the button to send right above it.
  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final desk = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };
    final enter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!desk || !enter || event is KeyUpEvent) return KeyEventResult.ignored;
    // In some languages Enter picks a word first.
    if (HardwareKeyboard.instance.isShiftPressed || controller.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) onSend();
    return KeyEventResult.handled;
  }

  /// Large letters on a small phone would leave no room to read what was asked.
  static int _linesFor(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(24);
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    return (room * 0.24 / line).floor().clamp(2, 6);
  }
}

class _Round extends StatelessWidget {
  const _Round({
    required this.icon,
    required this.label,
    required this.color,
    required this.ink,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color, ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Pressable(
      onTap: onTap,
      depth: 0.86,
      label: label,
      shape: const CircleBorder(),
      child: AnimatedContainer(
        duration: Motion.quick,
        width: 48,
        height: 48,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        child: Icon(icon, size: 24, color: ink),
      ),
    ),
  );
}

/// A photo that waits for the words that go with it.
class _Staged extends StatelessWidget {
  const _Staged(this.photo, {super.key, required this.onDrop});

  final String photo;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 0, 0),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StoredPhoto(photo, width: 84, height: 104, radius: 16, label: 'Photo to send'),
        RoundButton(icon: Icons.close_rounded, label: 'Remove the photo', onTap: onDrop),
      ],
    ),
  );
}
