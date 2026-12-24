import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Buttons that share a line, or stand under each other when their words need the room.
class ButtonRow extends StatelessWidget {
  const ButtonRow({super.key, required this.buttons});

  /// Each with its share of the line.
  final List<(int, Widget)> buttons;

  /// The least width that three short words fit in.
  static const _enough = 290.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final inRow = MediaQuery.textScalerOf(context).scale(_enough) < box.maxWidth;
      return Flex(
        direction: inRow ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        spacing: Gap.s,
        children: [
          for (final (share, button) in buttons)
            if (inRow) Expanded(flex: share, child: button) else button,
        ],
      );
    },
  );
}
