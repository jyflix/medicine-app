import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// What is open between the shop and a rider: the cash from the doors, and the pay for the trips.
typedef OpenMoney = ({Money cash, Money pay});

/// What can be read out of [OpenMoney].
extension OpenMoneyReads on OpenMoney {
  /// Whether nobody has to hand in or to pay out anything.
  bool get isEven => !cash.isPositive && !pay.isPositive;
}

/// The [OpenMoney] of a rider, by their id. It follows the ledger.
final openMoneyProvider = Provider.autoDispose.family<OpenMoney, String>(
  (ref, riderId) => (
    cash: Money(ref.watch(balanceOfProvider((riderId, LedgerKind.cash)))),
    pay: Money(ref.watch(balanceOfProvider((riderId, LedgerKind.earning)))),
  ),
);

/// What somebody chose who was about to block a rider with [OpenMoney]: to settle up first, or
/// to block all the same.
enum BeforeBlocking { settle, block }

/// Asks before [rider] is blocked. Once they cannot use the app any more, nobody gets the money
/// back so easily, so settling up comes first. [consequences] says what else happens.
Future<BeforeBlocking?> askAboutMoney(
  BuildContext context,
  AppUser rider, {
  required OpenMoney money,
  required String consequences,
}) => showAppSheet<BeforeBlocking>(
  context,
  title: 'Block ${rider.firstName}?',
  builder: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(color: context.pal.warnSoft, borderRadius: Corner.medium),
        child: DefaultTextStyle.merge(
          style: context.text.titleMedium!.copyWith(color: context.pal.warn),
          child: Column(
            spacing: Gap.xs,
            children: [
              if (money.cash.isPositive) _sum('To collect', money.cash),
              if (money.pay.isPositive) _sum('To pay', money.pay),
            ],
          ),
        ),
      ),
      const SizedBox(height: Gap.l),
      Text(consequences, style: context.text.bodyLarge!.copyWith(color: context.pal.muted)),
      const SizedBox(height: Gap.xl),
      CapsuleButton(
        label: 'Settle up first',
        onPressed: () => Navigator.pop(context, BeforeBlocking.settle),
      ),
      const SizedBox(height: 10),
      CapsuleButton(
        label: 'Block anyway',
        tone: ButtonTone.danger,
        onPressed: () => Navigator.pop(context, BeforeBlocking.block),
      ),
    ],
  ),
);

Widget _sum(String what, Money amount) => MergeSemantics(
  child: Row(
    spacing: Gap.m,
    children: [
      Expanded(child: Text(what)),
      Text('$amount'),
    ],
  ),
);
