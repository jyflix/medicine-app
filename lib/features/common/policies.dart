// The rows that lead to the privacy policy and the terms of use, which everybody can read before they
// sign in and whenever they like. Both stores want that, in the demo too. And one for help on the web.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/edition.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// Leads to the privacy policy.
class PrivacyRow extends ConsumerWidget {
  const PrivacyRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A server is asked for the pharmacy's page as soon as this can be seen, so that the answer is
    // here when somebody taps.
    ref.watch(privacyUrlProvider);
    return PanelRow(
      icon: Icons.policy_rounded,
      title: 'Privacy policy',
      subtitle: 'What happens with your details',
      onTap: () => openPrivacyPolicy(context, ref),
    );
  }
}

/// Leads to the terms of use.
class TermsRow extends ConsumerWidget {
  const TermsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelRow(
    icon: Icons.handshake_rounded,
    title: 'Terms of use',
    subtitle: 'Between you and the pharmacy',
    onTap: () => openTermsOfUse(context, ref),
  );
}

/// Leads to the web [page] on which whoever publishes the app answers questions about it.
class SupportRow extends StatelessWidget {
  const SupportRow(this.page, {super.key});

  final String page;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.help_rounded,
    title: 'Help on the web',
    subtitle: 'Questions about the app itself',
    onTap: () => Launch.web(context, page),
  );
}

/// Opens the privacy policy of the pharmacy, or else that of whoever publishes the app. The one
/// inside the app is for when neither has any.
void openPrivacyPolicy(BuildContext context, WidgetRef ref) => _open(context, [
  ref.read(privacyUrlProvider).value ?? '',
  ref.read(editionProvider).privacyPolicy,
], or: Paths.privacy);

/// Opens the terms of whoever publishes the app, or else those inside the app.
void openTermsOfUse(BuildContext context, WidgetRef ref) =>
    _open(context, [ref.read(editionProvider).termsOfUse], or: Paths.terms);

/// Opens the first of the web [pages] that there is, or the page of the app at [or].
void _open(BuildContext context, List<String> pages, {required String or}) {
  final page = pages.where((page) => page.isNotEmpty).firstOrNull;
  (page == null ? context.push<void>(or) : Launch.web(context, page)).ignore();
}
