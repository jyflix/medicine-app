import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// Opens the page on which the pharmacy says what it does with what it knows about people.
class PrivacyRow extends StatelessWidget {
  const PrivacyRow(this.url, {super.key});

  final String url;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.policy_rounded,
    title: 'Privacy policy',
    subtitle: 'What the pharmacy does with your details',
    onTap: () => Launch.web(context, url),
  );
}
