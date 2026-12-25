import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The avatar at the start of a row that says the name itself. Very large letters need its
/// room, as they do with the icons of other rows.
Widget? rowFace(BuildContext context, {required String name, required int tint, bool? online}) =>
    context.roomy
    ? ExcludeSemantics(
        child: Avatar(name: name, tint: tint, online: online),
      )
    : null;

/// A quiet answer and the main one, side by side. With large letters they stand under each
/// other, so that no word is cut, and the main one stays closest to the thumb.
class TwoButtons extends StatelessWidget {
  const TwoButtons({super.key, required this.quiet, required this.main});

  final Widget quiet, main;

  /// The least width that a short word in each of them needs.
  static const _least = 236.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final inRow = MediaQuery.textScalerOf(context).scale(_least) < box.maxWidth;
      return Flex(
        direction: inRow ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        spacing: Gap.m,
        children: [
          for (final button in [quiet, main]) inRow ? Expanded(child: button) : button,
        ],
      );
    },
  );
}
