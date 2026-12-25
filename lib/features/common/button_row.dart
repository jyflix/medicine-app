import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// Buttons that share a line, or stand under each other when their words need the room.
class ButtonRow extends StatelessWidget {
  const ButtonRow({super.key, required this.buttons, this.least = 290});

  /// Each with its share of the line.
  final List<(int, Widget)> buttons;

  /// The least width their words fit in at the usual size of text. The one given is enough for
  /// three short words.
  final double least;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final inRow = MediaQuery.textScalerOf(context).scale(least) < box.maxWidth;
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
