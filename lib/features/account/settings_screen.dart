import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/backends.dart';
import '../../core/brand.dart';
import '../../core/edition.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import '../common/connect_sheet.dart';
import '../common/delete_account.dart';
import '../common/demo_restart.dart';
import '../common/look_picker.dart';
import '../common/policies.dart';
import '../common/role_switch.dart';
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
    final isDemo = ref.watch(backendProvider).isDemo;
    final isCustomer = ref.watch(roleProvider) == Role.customer;
    final own = ref.watch(backendsProvider).own;
    final support = ref.watch(editionProvider).supportPage;
    // Somebody who asked their phone for less motion has already asked this app too.
    final phoneIsCalm = MediaQuery.disableAnimationsOf(context) && !settings.lessMotion;
    return AppPage(
      title: 'Settings',
      children: [
        const LookPicker(),
        const TextSizePanel(),
        if (isCustomer) const PanelGroup(children: [LanguageRow()]),
        PanelGroup(
          children: [
            SwitchRow(
              title: 'Less motion',
              subtitle: phoneIsCalm
                  ? 'Your phone asks every app for this'
                  : 'Things change without sliding or bouncing',
              icon: Icons.animation_rounded,
              value: phoneIsCalm || settings.lessMotion,
              onChanged: phoneIsCalm ? null : (on) => change((s) => s.copyWith(lessMotion: on)),
            ),
            SwitchRow(
              title: 'Vibration',
              subtitle: 'A light tap when you press something',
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
              title: 'Private notifications',
              subtitle: 'No medicine names on the lock screen',
              icon: Icons.visibility_off_rounded,
              value: settings.privateAlerts,
              onChanged: (on) => change((s) => s.copyWith(privateAlerts: on)),
            ),
            if (MapStyle.tiles.isNotEmpty)
              SwitchRow(
                title: 'Street map',
                subtitle: 'Real streets, loaded from the internet',
                icon: Icons.map_rounded,
                value: settings.streetMap,
                onChanged: (on) => change((s) => s.copyWith(streetMap: on)),
              ),
            const PrivacyRow(),
            const TermsRow(),
          ],
        ),
        SectionTitle(isDemo ? 'Demo' : 'Pharmacy'),
        PanelGroup(
          children: [
            if (isDemo) ...[
              SwitchRow(
                title: 'Lively demo',
                subtitle: 'The other people act on their own',
                icon: Icons.groups_rounded,
                value: settings.lively,
                onChanged: (on) => change((s) => s.copyWith(lively: on)),
              ),
              PanelRow(
                title: 'Start the demo again',
                subtitle: 'Back to its first day',
                icon: Icons.restart_alt_rounded,
                onTap: () => restartDemo(context, ref),
              ),
            ],
            if (isDemo && own != null)
              PanelRow(
                title: 'Go back to ${own.name}',
                subtitle: 'Leave the demo',
                icon: Icons.storefront_rounded,
                onTap: () => moveTo(context, ref, own),
              )
            else if (Backends.canConnect)
              PanelRow(
                title: isDemo ? 'Connect to your pharmacy' : settings.serverName,
                subtitle: isDemo
                    ? 'If it runs its own server'
                    : own == null
                    ? 'Change the pharmacy, or go back to the demo'
                    : 'Change the pharmacy, or go to the demo',
                icon: Icons.storefront_rounded,
                onTap: () => openConnectSheet(context, ref),
              ),
          ],
        ),
        const SectionTitle('Account'),
        PanelGroup(
          children: [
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
              subtitle: 'Where your things are kept, and licences',
              icon: Icons.info_rounded,
              onTap: () => context.push(Paths.about),
            ),
          ],
        ),
      ],
    );
  }
}
