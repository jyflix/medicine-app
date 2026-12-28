import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// The look of the kit's chips for a capsule with something else in it, such as a cross to
/// remove it. It is 40 px high to the eye and 48 to the finger.
class CapsuleFace extends StatelessWidget {
  const CapsuleFace({super.key, required this.child});

  final Widget child;

  /// The space above and below the words in it. Large ones make the capsule taller.
  static const double pad = 13;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Positioned.fill(
        top: 4,
        bottom: 4,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: StadiumBorder(side: BorderSide(color: context.pal.line)),
            color: context.pal.surface,
          ),
        ),
      ),
      ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: child),
    ],
  );
}
