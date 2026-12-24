import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A heading and what belongs to it.
class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.action, this.onAction, required this.child});

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title, action: action, onAction: onAction),
      // A button beside the title has room around it already.
      SizedBox(height: action == null ? Gap.m : Gap.xs),
      child,
    ],
  );
}
