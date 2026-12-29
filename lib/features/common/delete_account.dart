import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// Deletes the account of whoever is here, once they have typed their password. The shop still
/// refuses while somebody waits for them, or while there is money between them and the shop.
Future<void> deleteAccount(BuildContext context, WidgetRef ref) async {
  final isCustomer = ref.read(roleProvider) == Role.customer;
  if (isCustomer && ref.read(openOrdersProvider).isNotEmpty) {
    Toast.show(
      context,
      'Your account can go once your open orders are finished.',
      tone: Tone.warn,
      action: 'View',
      onAction: () => context.go(Paths.customerOrders),
    );
    return;
  }
  final password = await askText(
    context,
    title: 'Delete your account?',
    body: isCustomer ? _customerLoses(ref) : _staffLoses,
    hint: 'Your password',
    confirm: 'Delete account',
    danger: true,
    secret: true,
  );
  if (password == null || !context.mounted) return;
  final pal = context.pal;
  final api = ref.read(apiProvider);
  final overlay = Overlay.of(context, rootOverlay: true);
  final gone = await attempt(
    context,
    () =>
        RevealHost.of(context)
            .doors(a: pal.primary, b: pal.accent, work: () => api.deleteAccount(password)),
  );
  if (gone && overlay.mounted) {
    Toast.show(overlay.context, 'Your account is deleted', on: overlay);
  }
}

String _customerLoses(WidgetRef ref) {
  final money = Money(ref.read(balanceProvider(LedgerKind.wallet)));
  final points = ref.read(balanceProvider(LedgerKind.points));
  // The phone of somebody who is blocked is not told any more how much that is.
  final isBlocked = ref.read(meProvider)?.status == UserStatus.blocked;
  final lost = joinWords([
    if (money > Money.zero) '$money in your wallet',
    if (points > 0) count(points, 'point'),
    if (isBlocked) ...['your points', 'what is in your wallet'],
  ]);
  return [
    'Your addresses, family, prescriptions, reminders and messages are erased for good, and so are '
        'your reviews and stars. The pharmacy has to keep past bills, but without your name and '
        'number. For medicines on prescription it also has to keep the names of the patient and '
        'the doctor.',
    if (lost.isNotEmpty) 'You also give up $lost.',
  ].join(' ');
}

const _staffLoses =
    'Your number, your email and your way in are erased for good. The pharmacy keeps its books, '
    'and your name stays in its list of who did what.';
