import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A small button in a row that can be tapped as well, or next to others.
class SmallButton extends StatelessWidget {
  const SmallButton(
    this.label, {
    super.key,
    this.loud = false,
    this.expand = false,
    required this.onPressed,
  });

  final String label;

  /// Whether this is what somebody came to the page for.
  final bool loud;

  /// As wide as there is room, instead of as wide as its words.
  final bool expand;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    // The words of the row around it would otherwise be read as the button's.
    container: true,
    child: CapsuleButton(
      label: label,
      small: true,
      expand: expand,
      tone: loud ? ButtonTone.primary : ButtonTone.soft,
      onPressed: onPressed,
    ),
  );
}
