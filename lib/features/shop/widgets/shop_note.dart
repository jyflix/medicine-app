import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Something to know before going on, for a coloured panel: an icon, a title, at most a sentence
/// or two, and what can be done about it.
class ShopNote extends StatelessWidget {
  const ShopNote({
    super.key,
    required this.icon,
    this.ink,
    this.title,
    required this.text,
    this.action,
  });

  final IconData icon;

  /// Of the icon. Null uses the colour of information.
  final Color? ink;
  final String? title;
  final String text;

  /// A button below the words.
  final Widget? action;

  /// For the panel around it.
  static const pad = EdgeInsets.all(16);

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 24, color: ink ?? context.pal.info),
      const SizedBox(width: Gap.m),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 1),
            if (title case final title?) Text(title, style: context.text.titleMedium),
            Text(text, style: context.text.bodySmall!.copyWith(color: context.pal.ink)),
            if (action case final action?) ...[const SizedBox(height: Gap.s), action],
          ],
        ),
      ),
    ],
  );
}
