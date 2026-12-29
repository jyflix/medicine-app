import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A small button for a row that can be tapped itself, or for a place beside other buttons.
class SmallButton extends StatelessWidget {
  const SmallButton(
    this.label, {
    super.key,
    this.icon,
    this.tone = ButtonTone.soft,
    this.expand = false,
    required this.onPressed,
  });

  final String label;
  final IconData? icon;
  final ButtonTone tone;

  /// As wide as there is room, instead of as wide as its words.
  final bool expand;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    // The words of the row around it would otherwise be read as the button's.
    container: true,
    child: CapsuleButton(
      label: label,
      icon: icon,
      small: true,
      expand: expand,
      tone: tone,
      onPressed: onPressed,
    ),
  );
}
