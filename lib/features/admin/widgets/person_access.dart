import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/settle_up.dart';
import 'new_password.dart';
import 'open_money.dart';

// The part of a person's page that is about getting into the app: their password, and blocking or
// unblocking them.

/// What to say once [person] is back.
String unblockedWords(AppUser person) => '${person.firstName} can use the app again';

/// Password and access.
class AccessPart extends ConsumerWidget {
  const AccessPart(this.person, {super.key});

  final AppUser person;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelGroup(
    children: [
      PanelRow(
        icon: Icons.key_rounded,
        title: 'Reset password',
        subtitle: 'For when ${person.firstName} cannot sign in',
        onTap: () => showPasswordReset(context, person),
      ),
      if (person.isActive)
        PanelRow(
          icon: Icons.block_rounded,
          tone: Tone.bad,
          title: 'Block ${person.firstName}',
          onTap: () => _block(context, ref).ignore(),
        )
      else if (!person.needsApproval &&
          person.status == UserStatus.blocked &&
          !ref.watch(openMoneyProvider(person.id)).isEven)
        PanelRow(
          icon: Icons.lock_open_rounded,
          title: 'Unblock ${person.firstName}',
          onTap: () => attempt(
            context,
            () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.active),
            done: unblockedWords(person),
          ),
        ),
    ],
  );

  Future<void> _block(BuildContext context, WidgetRef ref) async {
    final orders = ref
        .read(openOrdersProvider)
        .where((o) => o.rider?.id == person.id || o.customer.id == person.id);
    final money = ref.read(openMoneyProvider(person.id));
    if (!money.isEven) {
      final first = await askAboutMoney(
        context,
        person,
        money: money,
        consequences: consequencesOfBlocking(person, orders),
      );
      if (first == null || !context.mounted) return;
      if (first == BeforeBlocking.settle) {
        await settleUp(context, person);
        // Once they are even, it goes on with what somebody came for.
        if (!context.mounted || !ref.read(openMoneyProvider(person.id)).isEven) return;
        return _block(context, ref);
      }
    } else {
      final sure = await askFirst(
        context,
        title: 'Block ${person.name}?',
        body: consequencesOfBlocking(person, orders),
        confirm: 'Block ${person.firstName}',
        cancel: 'Keep access',
        danger: true,
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(
      context,
      () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.blocked),
      done: '${person.firstName} is blocked',
    );
  }
}

/// What happens when [person] is blocked right now. [orders] are the open ones of a customer, or
/// the jobs a rider has.
String consequencesOfBlocking(AppUser person, Iterable<Order> orders) {
  final who = person.firstName;
  final onTheWay = [...orders.where((o) => o.status.index >= OrderStatus.pickedUp.index)];
  final waiting = orders.length - onTheWay.length, riding = onTheWay.length;
  bool hasPaid(Order o) => o.payStatus == PayStatus.paid || o.bill.walletUsed.isPositive;
  String are(int n) => n == 1 ? 'is' : 'are';
  final closed = '${count(riding, 'delivery', 'deliveries')} on the way ${are(riding)} closed.';
  if (person.role == Role.customer) {
    return [
      '$who can no longer use the app until you unblock them.',
      if (waiting > 0) '${count(waiting, 'order')} in the shop ${are(waiting)} cancelled.',
      if (riding > 0) '$closed The rider brings the bag back and is still paid for the trip.',
      if (orders.any(hasPaid))
        'What was paid goes back into the wallet, which keeps its money.'
      else
        '${orders.isEmpty ? '' : 'Nothing was paid yet. '}The wallet keeps its money.',
    ].join('\n\n');
  }
  final paid = onTheWay.where(hasPaid).length;
  final money = paid == 0
      ? 'Nothing was paid yet'
      : paid < riding
      ? 'Whoever has paid gets the money back'
      : riding == 1
      ? 'The customer gets the money back'
      : 'The customers get the money back';
  final (bags, trips) = riding == 1 ? ('bag', 'trip') : ('bags', 'trips');
  return [
    '$who can no longer use the app until you unblock them.',
    if (waiting > 0)
      '${count(waiting, 'order')} not collected yet ${are(waiting)} offered to the other riders.',
    if (riding > 0)
      '$closed $money, and $who brings the $bags to the shop and is still paid for the $trips.',
  ].join('\n\n');
}
