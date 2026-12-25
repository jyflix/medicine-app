import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/words.dart';

/// Stands at the bottom of a page as long as something is different, says what it is, and saves
/// all of it at once.
class SaveBar extends StatefulWidget {
  const SaveBar({super.key, required this.words, required this.onSave, required this.onReset});

  /// What changed: "delivery fee".
  final List<String> words;
  final Future<void> Function() onSave;
  final VoidCallback onReset;

  @override
  State<SaveBar> createState() => _SaveBarState();
}

class _SaveBarState extends State<SaveBar> {
  Timer? _up;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _makeRoom());
    // The end of the page is only as far away as it has to be once the bar has come up.
    _up = Timer(Motion.base, _makeRoom);
  }

  @override
  void dispose() {
    _up?.cancel();
    super.dispose();
  }

  /// The bar covers the end of the page, so a field somebody is typing in moves out of its way.
  void _makeRoom() {
    if (!mounted) return;
    final typing = FocusManager.instance.primaryFocus?.context;
    if (typing?.findAncestorWidgetOfExactType<EditableText>() == null) return;
    final field = typing?.findRenderObject();
    final RenderObject? page = RenderAbstractViewport.maybeOf(field);
    if (field is! RenderBox || !field.hasSize || page is! RenderBox) return;
    double high = 0;
    context.visitAncestorElements((above) {
      if (above.widget is PinnedBar) high = above.size?.height ?? 0;
      return high == 0;
    });
    // With the keyboard up the page may end above the edge of the screen already.
    final end = page.localToGlobal(Offset(0, page.size.height)).dy;
    final covered = high + Gap.m - (MediaQuery.sizeOf(context).height - end);
    field.showOnScreen(
      rect: Rect.fromLTRB(0, -44, field.size.width, field.size.height + covered),
      duration: Motion.reduced(context) ? Duration.zero : Motion.base,
      curve: Motion.out,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final words = widget.words.length > 3
        ? '${widget.words.length} things changed'
        : '${asLine(joinWords(widget.words))} changed';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: pal.surface,
            shape: StadiumBorder(side: BorderSide(color: pal.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Stretch(
              alignment: Alignment.center,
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
            RoundButton(icon: Icons.undo_rounded, label: 'Undo all changes', onTap: widget.onReset),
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
    );
  }
}
