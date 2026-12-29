import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart';
import '../../core/backend/local_backend.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// Shows whoever is here what goes and what stays with their account, and deletes it if they want
/// that. The shop still refuses while somebody waits for them, or while there is money between
/// them and the shop.
Future<void> deleteAccount(BuildContext context, WidgetRef ref) async {
  final me = ref.read(meProvider);
  if (me != null) await showAppSheet<void>(context, builder: (_) => _DeleteAccount(me));
}

class _DeleteAccount extends ConsumerStatefulWidget {
  const _DeleteAccount(this.me);

  final AppUser me;

  @override
  ConsumerState<_DeleteAccount> createState() => _DeleteAccountState();
}

class _DeleteAccountState extends ConsumerState<_DeleteAccount> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final pal = context.pal, api = ref.read(apiProvider), demo = ref.read(backendProvider);
    final overlay = Overlay.of(context, rootOverlay: true);
    await RevealHost.of(context).doors(
      a: pal.primary,
      b: pal.accent,
      work: () => demo is LocalBackend ? demo.closeAccount() : api.deleteAccount(_password.text),
    );
    if (overlay.mounted) Toast.show(overlay.context, 'Account deleted', on: overlay);
  }

  void _seeOrders() {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.go(Paths.customerOrders);
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    // Nobody can go while the shop still owes them a bag.
    final waits = me.role == Role.customer && ref.watch(openOrdersProvider).isNotEmpty;
    final isDemo = ref.watch(backendProvider).isDemo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _Going(me)),
        const SizedBox(height: Gap.m),
        Semantics(
          header: true,
          child: Text(
            'Delete account?',
            textAlign: TextAlign.center,
            style: context.text.headlineMedium,
          ),
        ),
        const SizedBox(height: Gap.xl),
        ..._fates(waits: waits).expand((fate) => [fate, const SizedBox(height: 18)]),
        const SizedBox(height: 6),
        if (waits)
          CapsuleButton(
            label: 'View orders',
            icon: Icons.receipt_long_rounded,
            celebrate: false,
            onPressed: _seeOrders,
          )
        else ...[
          // The demo lets people in by their number alone.
          if (!isDemo) ...[
            PasswordField(controller: _password, textInputAction: TextInputAction.done),
            const SizedBox(height: Gap.l),
          ],
          ValueListenableBuilder(
            valueListenable: _password,
            builder: (context, typed, _) => CapsuleButton(
              label: 'Delete account',
              icon: Icons.delete_forever_rounded,
              tone: ButtonTone.danger,
              celebrate: false,
              onPressed: isDemo || typed.text.isNotEmpty ? _delete : null,
            ),
          ),
        ],
        const SizedBox(height: 10),
        CapsuleButton(
          label: 'Cancel',
          tone: ButtonTone.soft,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }

  /// What goes, what stays, and what is open between them and the shop. Both stores and the law
  /// want people to read that first.
  List<_Fate> _fates({required bool waits}) {
    final pal = context.pal;
    if (widget.me.role != Role.customer) {
      return [
        const _Fate(Icons.delete_rounded, 'Deleted', 'Your number, email and sign-in', bad: true),
        const _Fate(Icons.history_rounded, 'Kept', 'Your name in shop records'),
        if (widget.me.role == Role.rider)
          const _Fate(
            Icons.two_wheeler_rounded,
            'Do this first',
            'Finish your deliveries, deposit the cash and collect your pay',
          ),
      ];
    }
    return [
      const _Fate(
        Icons.delete_rounded,
        'Deleted',
        'Profile, addresses, family, prescriptions, reminders, messages and reviews',
        bad: true,
      ),
      const _Fate(
        Icons.receipt_long_rounded,
        'Kept by law',
        'Bills without your name, and records of prescription medicines',
      ),
      if (waits)
        _Fate(
          Icons.schedule_rounded,
          'Open order',
          'Wait until it is delivered',
          color: pal.warnSoft,
          ink: pal.warn,
        )
      else if (_balance() case final balance when balance.isNotEmpty)
        _Fate(
          Icons.account_balance_wallet_rounded,
          'Wallet and points',
          balance,
          color: pal.accent,
          ink: pal.onAccent,
        ),
    ];
  }

  /// What they give up, or nothing when there is nothing.
  String _balance() {
    // The phone of somebody who is blocked is not told any more how much that is.
    if (widget.me.status == UserStatus.blocked) return 'What is left will be lost';
    final money = Money(ref.watch(balanceProvider(LedgerKind.wallet)));
    final points = ref.watch(balanceProvider(LedgerKind.points));
    final lost = [if (money > Money.zero) '$money', if (points > 0) count(points, 'point')];
    return lost.isEmpty ? '' : '${lost.join(' and ')} will be lost';
  }
}

/// The person who is going, with a bin that drops onto the corner of their picture.
class _Going extends StatelessWidget {
  const _Going(this.me);

  final AppUser me;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: 104,
      child: Stack(
        children: [
          Avatar(name: me.name, tint: me.tint, size: 96),
          Positioned(
            right: 0,
            bottom: 0,
            child: Springy(
              from: 0,
              target: 1,
              spring: Motion.bouncy,
              builder: (context, grown, bin) => Transform.scale(scale: grown, child: bin),
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.surface),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: IconWell(
                    Icons.delete_rounded,
                    color: context.pal.bad,
                    ink: context.pal.surface,
                    size: 40,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// What becomes of one part of the account.
class _Fate extends StatelessWidget {
  const _Fate(this.icon, this.title, this.words, {this.bad = false, this.color, this.ink});

  final IconData icon;
  final String title, words;

  /// Whether it is gone for good.
  final bool bad;

  /// The colours of the picture, when it is neither gone nor kept.
  final Color? color, ink;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          IconWell(
            icon,
            color: color ?? (bad ? pal.badSoft : null),
            ink: ink ?? (bad ? pal.bad : null),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleMedium),
                const SizedBox(height: 1),
                Text(words, style: context.text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
