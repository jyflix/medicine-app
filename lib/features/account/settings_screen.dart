import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/brand.dart';
import '../../core/edition.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import '../common/delete_account.dart';
import '../common/look_picker.dart';
import '../common/policies.dart';
import '../common/sign_out.dart';
import '../common/text_size_panel.dart';
import 'widgets/language_row.dart';

/// How the app looks, feels and talks on this phone, and the ways out of the account.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    void change(AppSettings Function(AppSettings now) edit) =>
        ref.read(settingsProvider.notifier).change(edit);
    final isCustomer = ref.watch(roleProvider) == Role.customer;
    final support = ref.watch(editionProvider).supportPage;
    // Somebody who asked their phone for less motion has already asked this app too.
    final phoneIsCalm = MediaQuery.disableAnimationsOf(context) && !settings.lessMotion;
    return AppPage(
      title: 'Settings',
      children: [
        const LookPicker(),
        const TextSizePanel(),
        const SectionTitle('General'),
        PanelGroup(
          children: [
            if (isCustomer) const LanguageRow(),
            SwitchRow(
              title: 'Reduce motion',
              // Says why the switch does not move.
              subtitle: phoneIsCalm ? 'On in your phone settings' : null,
              icon: Icons.animation_rounded,
              value: phoneIsCalm || settings.lessMotion,
              onChanged: phoneIsCalm ? null : (on) => change((s) => s.copyWith(lessMotion: on)),
            ),
            SwitchRow(
              title: 'Vibration',
              icon: Icons.vibration_rounded,
              value: settings.haptics,
              onChanged: (on) {
                change((s) => s.copyWith(haptics: on));
                // So that you feel what you have just switched on.
                WidgetsBinding.instance.addPostFrameCallback((_) => Haptics.snap());
              },
            ),
          ],
        ),
        const SectionTitle('Privacy'),
        PanelGroup(
          children: [
            SwitchRow(
              title: 'Hide medicine names',
              subtitle: 'In notifications',
              icon: Icons.visibility_off_rounded,
              value: settings.privateAlerts,
              onChanged: (on) => change((s) => s.copyWith(privateAlerts: on)),
            ),
            const PrivacyRow(),
            const TermsRow(),
          ],
        ),
        const SectionTitle('Account'),
        PanelGroup(
          children: [
            // The demo lets people in by their number alone.
            if (!ref.watch(backendProvider).isDemo)
              PanelRow(
                title: 'Change password',
                icon: Icons.lock_rounded,
                onTap: () => context.push(Paths.password),
              ),
            // Customers do that at the end of their account page.
            if (!isCustomer)
              PanelRow(
                title: 'Sign out',
                icon: Icons.logout_rounded,
                tone: Tone.bad,
                onTap: () => signOut(context, ref),
              ),
            PanelRow(
              title: 'Delete account',
              icon: Icons.delete_forever_rounded,
              tone: Tone.bad,
              onTap: () => deleteAccount(context, ref),
            ),
          ],
        ),
        PanelGroup(
          children: [
            if (support.isNotEmpty) SupportRow(support),
            PanelRow(
              title: 'About $appName',
              icon: Icons.info_rounded,
              onTap: () => context.push(Paths.about),
            ),
          ],
        ),
      ],
    );
  }
}
