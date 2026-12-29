import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/capsule_face.dart';

/// A quiet button in the look of the chips, for what is not needed every time.
class ChipButton extends StatelessWidget {
  const ChipButton({
    super.key,
    required this.icon,
    required this.label,
    this.spoken,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// Read aloud instead of [label], where that alone does not say what it does.
  final String? spoken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: spoken ?? label,
    depth: 0.94,
    shape: const StadiumBorder(),
    child: CapsuleFace(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Icon(icon, size: 19, color: context.pal.primaryText),
            Stretch(
              duration: Motion.quick,
              alignment: Alignment.center,
              child: Text(label, style: context.text.titleSmall),
            ),
          ],
        ),
      ),
    ),
  );
}
