import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../widgets/words.dart';

/// Comes up at the bottom as soon as something is different, says what it is, and saves all of
/// it at once. When there is nothing left to save it goes down again.
class SaveBar extends StatefulWidget {
  const SaveBar({
    super.key,
    required this.words,
    required this.onSave,
    required this.onReset,
    required this.onGone,
  });

  /// What changed: "delivery fee". Nothing when it is time to go.
  final List<String> words;
  final Future<void> Function() onSave;
  final VoidCallback onReset;

  /// Called when the bar is out of sight.
  final VoidCallback onGone;

  @override
  State<SaveBar> createState() => _SaveBarState();
}

class _SaveBarState extends State<SaveBar> with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: Motion.base,
    reverseDuration: Motion.quick,
  )..addStatusListener(_onStatus);
  late final _size = CurvedAnimation(
    parent: _open,
    curve: Motion.out,
    reverseCurve: Motion.exit.flipped,
  );
  final _content = GlobalKey();
  bool _started = false;

  /// Goes on saying what was saved while the bar leaves.
  late List<String> _words = widget.words;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _move(up: true);
  }

  @override
  void didUpdateWidget(SaveBar old) {
    super.didUpdateWidget(old);
    if (widget.words.isNotEmpty) _words = widget.words;
    if (widget.words.isEmpty != old.words.isEmpty) _move(up: widget.words.isNotEmpty);
  }

  @override
  void dispose() {
    _size.dispose();
    _open.dispose();
    super.dispose();
  }

  void _move({required bool up}) {
    if (up) WidgetsBinding.instance.addPostFrameCallback((_) => _makeRoom());
    if (Motion.reduced(context)) {
      // The page may not change while it is being built.
      scheduleMicrotask(() {
        if (mounted) _open.value = up ? 1 : 0;
      });
    } else {
      unawaited(up ? _open.forward() : _open.reverse());
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) widget.onGone();
  }

  /// The bar covers the end of the page, so a field somebody is typing in moves out of its way.
  void _makeRoom() {
    final typing = FocusManager.instance.primaryFocus?.context;
    if (typing == null || !mounted) return;
    if (typing.findAncestorWidgetOfExactType<EditableText>() == null) return;
    final field = typing.findRenderObject(), high = _content.currentContext?.size?.height;
    if (field is! RenderBox || !field.hasSize || high == null) return;
    // The page goes on behind the keyboard, and behind the frame of a bar that is not up yet.
    final covered = MediaQuery.paddingOf(typing).bottom + high + Gap.m;
    field.showOnScreen(
      rect: Rect.fromLTRB(0, -44, field.size.width, field.size.height + covered),
      duration: Motion.reduced(context) ? Duration.zero : Motion.base,
      curve: Motion.out,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, still = Motion.reduced(context);
    final words = _words.length > 3
        ? '${_words.length} things changed'
        : '${asLine(joinWords(_words))} changed';
    // It is not clipped, so it comes in over the edge of the screen.
    return AnimatedBuilder(
      animation: _size,
      builder: (context, bar) =>
          Align(alignment: Alignment.topCenter, heightFactor: _size.value, child: bar),
      child: FadeTransition(
        opacity: _size,
        child: Column(
          key: _content,
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                color: pal.surface,
                shape: StadiumBorder(side: BorderSide(color: pal.line)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: AnimatedSize(
                  duration: still ? Duration.zero : Motion.base,
                  curve: Motion.out,
                  child: Swap(
                    child: Text(
                      words,
                      key: ValueKey(words),
                      textAlign: TextAlign.center,
                      style: context.text.labelMedium,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: Gap.s),
            Row(
              spacing: Gap.s,
              children: [
                RoundButton(
                  icon: Icons.undo_rounded,
                  label: 'Undo all changes',
                  onTap: widget.onReset,
                ),
                Expanded(
                  child: CapsuleButton(
                    label: 'Save changes',
                    celebrate: false,
                    onPressed: widget.onSave,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
