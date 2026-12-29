import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A card that opens on a tap and has one small button of its own in the corner. The two
/// lie on top of each other instead of one inside the other, so a screen reader finds both.
class ButtonCard extends StatelessWidget {
  const ButtonCard({
    super.key,
    required this.label,
    required this.hint,
    required this.onTap,
    this.onLongPress,
    required this.button,
    required this.child,
  });

  /// Everything the card says, read as one.
  final String label;

  /// What a tap does.
  final String hint;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final RoundButton button;

  /// Leaves [corner] free at the top right.
  final Widget child;

  /// Room for the button beside the first lines of [child], and for some air between the two.
  static const corner = 52.0;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      SizedBox(
        width: double.infinity,
        child: Pressable(
          onTap: onTap,
          onLongPress: onLongPress,
          label: label,
          hint: hint,
          depth: 0.98,
          child: Panel(child: child),
        ),
      ),
      Positioned(top: 17, right: 14, child: button),
    ],
  );
}
