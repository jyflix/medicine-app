import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/people_facts.dart';
import '../../staff/section.dart';
import '../../staff/settle_up.dart';
import 'new_password.dart';
import 'open_money.dart';

// The part of a person's page that is about their account: what they have told about themselves,
// their password, and blocking or unblocking them.

/// What to say once [person] is back.
String unblockedWords(AppUser person) => '${person.firstName} unblocked';

/// What an account says about somebody, and what an admin can do with it.
class AccountPart extends ConsumerWidget {
  const AccountPart(this.person, {super.key, required this.isMe});

  final AppUser person;

  /// Nobody can lock themselves out, and their own password is on their own page.
  final bool isMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rider = person.rider, email = person.email ?? '';
    return Section(
      'Account',
      child: PanelGroup(
        children: [
          if (email.isNotEmpty) PanelRow(icon: Icons.mail_outline_rounded, title: email),
          PanelRow(icon: Icons.event_rounded, title: sinceOf(person)),
          if (rider != null)
            PanelRow(
              icon: rider.vehicle == VehicleType.bicycle
                  ? Icons.pedal_bike_rounded
                  : Icons.two_wheeler_rounded,
              title: rider.vehicle.label,
              subtitle: rider.plate.isEmpty ? null : rider.plate,
            ),
          if (rider != null && rider.licenceNo.isNotEmpty)
            PanelRow(
              icon: Icons.badge_outlined,
              title: 'Driving licence',
              subtitle: rider.licenceNo,
            ),
          if (!isMe)
            PanelRow(
              icon: Icons.key_rounded,
              title: 'Reset password',
              onTap: () => showPasswordReset(context, person),
            ),
          if (!isMe && person.isActive)
            PanelRow(
              icon: Icons.block_rounded,
              tone: Tone.bad,
              title: 'Block ${person.firstName}',
              onTap: () => _block(context, ref).ignore(),
            ),
          if (!person.needsApproval &&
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
      ),
    );
  }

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
        title: 'Block ${person.firstName}?',
        body: consequencesOfBlocking(person, orders),
        confirm: 'Block',
        cancel: 'Cancel',
        danger: true,
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(
      context,
      () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.blocked),
      done: '${person.firstName} blocked',
    );
  }
}

/// What happens when [person] is blocked right now. [orders] are the open ones of a customer, or
/// the jobs a rider has.
String consequencesOfBlocking(AppUser person, Iterable<Order> orders) {
  final onTheWay = [...orders.where((o) => o.status.index >= OrderStatus.pickedUp.index)];
  final waiting = orders.length - onTheWay.length, riding = onTheWay.length;
  bool hasPaid(Order o) => o.payStatus == PayStatus.paid || o.bill.walletUsed.isPositive;
  String are(int n) => n == 1 ? 'is' : 'are';
  final closed = '${count(riding, 'delivery', 'deliveries')} on the way ${are(riding)} closed.';
  final (bags, trips) = riding == 1 ? ('bag', 'trip') : ('bags', 'trips');
  if (person.role == Role.customer) {
    return [
      'They cannot use the app until you unblock them.',
      if (waiting > 0) '${count(waiting, 'order')} not picked up ${are(waiting)} cancelled.',
      if (riding > 0) '$closed The rider returns the $bags and is paid for the $trips.',
      orders.any(hasPaid)
          ? 'Payments are refunded to the wallet, which keeps its balance.'
          : 'The wallet keeps its balance.',
    ].join('\n\n');
  }
  final paid = onTheWay.where(hasPaid).length;
  final money = paid == 0
      ? 'Nothing was paid yet.'
      : paid < riding
      ? 'Those who paid get a refund.'
      : riding == 1
      ? 'The customer gets a refund.'
      : 'The customers get a refund.';
  return [
    'They cannot use the app until you unblock them.',
    if (waiting > 0)
      '${count(waiting, 'order')} not picked up ${waiting == 1 ? 'goes' : 'go'} to other riders.',
    if (riding > 0)
      '$closed $money ${person.firstName} returns the $bags and is paid for the $trips.',
  ].join('\n\n');
}
