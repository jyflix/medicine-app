import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import '../common/delete_account.dart';
import '../common/layout.dart' show wholeTimes;
import '../common/role_switch.dart';
import '../common/sign_out.dart';
import '../common/tube_steps.dart';

/// For people who have an account but may not use the pharmacy: an admin still has to approve
/// them, or has blocked them. The router moves them on the moment that changes.
class WaitingScreen extends ConsumerStatefulWidget {
  const WaitingScreen({super.key});

  @override
  ConsumerState<WaitingScreen> createState() => _WaitingScreenState();
}

class _WaitingScreenState extends ConsumerState<WaitingScreen> {
  /// Whoever was here last. While they leave there is nobody, but the page is still in view.
  AppUser? _last;

  @override
  Widget build(BuildContext context) {
    final me = _last = ref.watch(meProvider) ?? _last;
    final status = me?.status ?? UserStatus.pending;
    final shop = ref.row(Col.settings, 'shop');
    final isDemo = ref.watch(backendProvider).isDemo;
    return AppPage(
      title: switch (status) {
        UserStatus.pending => 'Almost there',
        UserStatus.blocked => 'Account blocked',
        UserStatus.active => 'You are approved',
      },
      bottom: switch (status) {
        UserStatus.blocked when shop != null => CapsuleButton(
          label: 'Call the pharmacy',
          icon: Icons.call_rounded,
          celebrate: false,
          onPressed: () => Launch.call(context, shop.phone),
        ),
        // In the demo there is nobody else to say yes.
        UserStatus.pending when isDemo => Builder(
          builder: (context) => CapsuleButton(
            label: 'Step in as the admin',
            celebrate: false,
            onPressed: () => enterRole(context, ref, Role.admin, from: globalRect(context)),
          ),
        ),
        _ => null,
      },
      children: [
        Center(
          child: Swap(
            child: Spot(key: ValueKey(status), switch (status) {
              UserStatus.pending => SpotKind.waiting,
              UserStatus.blocked => SpotKind.messages,
              UserStatus.active => SpotKind.allDone,
            }, size: context.roomy ? 180 : 120),
          ),
        ),
        if (status == UserStatus.blocked)
          const _Blocked()
        else if (me != null)
          _NextSteps(me, isDemo: isDemo),
        if (shop != null) _Contacts(shop, withCall: status != UserStatus.blocked),
        PanelGroup(
          children: [
            PanelRow(
              title: 'Sign out',
              icon: Icons.logout_rounded,
              tone: Tone.bad,
              onTap: () => signOut(context, ref),
            ),
            // The shop answers nothing to somebody it has blocked, so they have to call.
            if (status != UserStatus.blocked)
              PanelRow(
                title: 'Delete account',
                icon: Icons.delete_forever_rounded,
                tone: Tone.bad,
                onTap: () => deleteAccount(context, ref),
              ),
          ],
        ),
      ],
    );
  }
}

/// What being blocked means, and what to do about it.
class _Blocked extends ConsumerWidget {
  const _Blocked();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'The pharmacy has blocked this account for now. If you think that is a mistake, call or '
        'write to them. This page moves on by itself once they let you back in.',
        style: context.text.bodyLarge,
      ),
      if (ref.rows(Col.reminders).any((r) => r.active)) ...[
        const SizedBox(height: Gap.l),
        Panel(
          color: context.pal.soft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.alarm_on_rounded, size: 22, color: context.pal.onSoft),
              const SizedBox(width: Gap.m),
              Expanded(
                child: Text(
                  'Your medicine reminders keep ringing on this phone as long as you stay '
                  'signed in.',
                  style: context.text.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}

/// What has happened, what is happening and what comes after.
class _NextSteps extends ConsumerWidget {
  const _NextSteps(this.me, {required this.isDemo});

  final AppUser me;
  final bool isDemo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final approved = me.status == UserStatus.active;
    return Panel(
      child: Column(
        children: [
          _said(
            'Done',
            TubeStep(
              mark: const StepMark(Icons.check_rounded),
              title: me.role == Role.rider
                  ? 'You signed up as a rider'
                  : 'You signed up as shop staff',
              body: wholeTimes(dayTimeLabel(me.createdAt, ref.watch(clockProvider)())),
              fill: 1,
            ),
          ),
          _said(
            approved ? 'Done' : 'Now',
            TubeStep(
              mark: StepMark(
                approved ? Icons.check_rounded : Icons.badge_rounded,
                waits: !approved,
              ),
              title: 'An admin looks at your details',
              body: !isDemo
                  ? 'They may call you on ${phoneLabel(me.phone)}.'
                  : ref.watch(settingsProvider.select((s) => s.lively))
                  ? 'In the demo one says yes within a few seconds. You can also step in and do it '
                        'yourself.'
                  : 'In the demo that can be you. Step in and say yes.',
              fill: approved ? 1 : 0,
            ),
          ),
          _said(
            approved ? 'Now' : 'Next',
            TubeStep(
              mark: StepMark(approved ? Icons.check_rounded : null),
              title: 'You can start',
              body: 'This page moves on by itself as soon as they say yes.',
              ahead: !approved,
              last: true,
            ),
          ),
        ],
      ),
    );
  }

  /// What the picture beside a step shows, for those who hear the page.
  static Widget _said(String word, Widget step) => MergeSemantics(
    child: Semantics(label: word, child: step),
  );
}

/// Every way to reach the pharmacy. [withCall] is false where a button does that.
class _Contacts extends StatelessWidget {
  const _Contacts(this.shop, {required this.withCall});

  final ShopSettings shop;
  final bool withCall;

  @override
  Widget build(BuildContext context) {
    final rows = [
      if (withCall)
        PanelRow(
          title: 'Call',
          subtitle: phoneLabel(shop.phone),
          icon: Icons.call_rounded,
          onTap: () => Launch.call(context, shop.phone),
        ),
      if (shop.whatsapp.isNotEmpty)
        PanelRow(
          title: 'WhatsApp',
          subtitle: phoneLabel(shop.whatsapp),
          icon: Icons.chat_rounded,
          onTap: () => Launch.whatsapp(context, shop.whatsapp),
        ),
      if (shop.email.isNotEmpty)
        PanelRow(
          title: 'Email',
          subtitle: shop.email,
          icon: Icons.mail_rounded,
          onTap: () => Launch.email(context, shop.email),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('Ask ${shop.name}'),
        const SizedBox(height: Gap.m),
        PanelGroup(children: rows),
      ],
    );
  }
}
