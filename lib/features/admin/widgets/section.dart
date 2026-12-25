import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A heading and what belongs to it.
class Section extends StatelessWidget {
  const Section(this.title, {super.key, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title),
      const SizedBox(height: Gap.m),
      child,
    ],
  );
}

/// The last row of a panel that starts with only a few of its rows.
class MoreRow extends StatelessWidget {
  const MoreRow(this.label, {super.key, this.open = false, required this.onTap});

  /// "Show all 17", or "Show less" once it is [open].
  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Divider(indent: 18, endIndent: 18),
      PanelRow(
        title: label,
        trailing: AnimatedRotation(
          turns: open ? 0.5 : 0,
          duration: Motion.reduced(context) ? Duration.zero : Motion.base,
          curve: Motion.out,
          child: const Icon(Icons.expand_more_rounded),
        ),
        onTap: onTap,
      ),
    ],
  );
}
