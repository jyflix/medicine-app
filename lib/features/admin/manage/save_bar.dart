import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/button_row.dart';

/// Stands at the bottom of a page as long as something on it is not saved.
class SaveBar extends StatefulWidget {
  const SaveBar({super.key, required this.onSave, required this.onUndo});

  final Future<void> Function() onSave;

  /// Puts everything on the page back to what is saved.
  final VoidCallback onUndo;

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
  Widget build(BuildContext context) => ButtonRow(
    least: 220,
    buttons: [
      (
        2,
        CapsuleButton(
          label: 'Undo',
          icon: Icons.undo_rounded,
          tone: ButtonTone.soft,
          celebrate: false,
          onPressed: widget.onUndo,
        ),
      ),
      (3, CapsuleButton(label: 'Save', celebrate: false, onPressed: widget.onSave)),
    ],
  );
}
