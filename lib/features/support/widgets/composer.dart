import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'bubble.dart';

/// Where messages are written: a field with a camera in it, and beside it the way out.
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
  });

  final TextEditingController controller;
  final FocusNode focus;

  /// On the coloured shape around the words, which a message leaves from.
  final Key fieldKey;

  /// A photo that goes along with the words.
  final String? photo;
  final VoidCallback onAddPhoto, onDropPhoto, onSend;

  /// The longest message the pharmacy takes, and when to say how much is left of it.
  static const _most = 1000, _soon = 100;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, focus]),
    builder: (context, _) {
      final pal = context.pal, style = context.text.bodyMedium!;
      final ready = photo != null || controller.text.trim().isNotEmpty;
      final left = _most - controller.text.characters.length;
      final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
      // The buttons are as high as a field with one line.
      final high = math.max(50.0, line + kWordsPadding.vertical);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: Gap.s,
            children: [
              Expanded(
                child: AnimatedContainer(
                  key: fieldKey,
                  duration: Motion.quick,
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(25),
                    border: Border.all(
                      color: focus.hasFocus ? pal.primaryText : pal.line,
                      width: focus.hasFocus ? 1.6 : 1,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Unfold(
                              child: switch (photo) {
                                null => null,
                                final photo => _Staged(
                                  photo,
                                  key: ValueKey(photo),
                                  onDrop: onDropPhoto,
                                ),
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
                                maxLines: _linesFor(context, line),
                                style: style,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                textCapitalization: TextCapitalization.sentences,
                                inputFormatters: [LengthLimitingTextInputFormatter(_most)],
                                decoration: InputDecoration(
                                  hintText: 'Message',
                                  hintStyle: style.copyWith(color: pal.muted),
                                  hintMaxLines: 1,
                                  filled: false,
                                  isDense: true,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: kWordsPadding.copyWith(
                                    top: (high - line) / 2,
                                    right: 0,
                                    bottom: (high - line) / 2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _Round(
                        size: high,
                        icon: Icons.photo_camera_outlined,
                        label: 'Add photo',
                        color: Colors.transparent,
                        ink: pal.primaryText,
                        onTap: onAddPhoto,
                      ),
                    ],
                  ),
                ),
              ),
              Springy(
                target: ready ? 1 : 0.92,
                spring: Motion.bouncy,
                builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                child: _Round(
                  size: high,
                  icon: Icons.arrow_upward_rounded,
                  label: 'Send',
                  color: ready ? pal.primary : pal.soft,
                  ink: ready ? pal.onPrimary : pal.onSoft.withValues(alpha: 0.5),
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
                    padding: EdgeInsets.fromLTRB(kWordsPadding.left, Gap.xs, 0, 0),
                    child: Text('${count(left, 'letter')} left', style: context.text.bodySmall),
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
  static int _linesFor(BuildContext context, double line) {
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    return (room * 0.24 / line).floor().clamp(2, 6);
  }
}

class _Round extends StatelessWidget {
  const _Round({
    required this.size,
    required this.icon,
    required this.label,
    required this.color,
    required this.ink,
    required this.onTap,
  });

  final double size;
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
        width: size,
        height: size,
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
    child: Stack(
      children: [
        StoredPhoto(photo, width: 96, height: 120, radius: 16, label: 'Photo to send'),
        Positioned(
          top: 0,
          right: 0,
          child: Pressable(
            onTap: onDrop,
            depth: 0.86,
            label: 'Remove photo',
            shape: const CircleBorder(),
            child: const SizedBox.square(
              dimension: 48,
              child: Center(
                // Dark on any photo.
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Color(0x99000000)),
                  child: Padding(
                    padding: EdgeInsets.all(5),
                    child: Icon(Icons.close_rounded, size: 18, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
