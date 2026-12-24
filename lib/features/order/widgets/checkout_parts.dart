import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../common/order_parts.dart';
import '../../common/pickers.dart';

/// The delivery at a glance: the road from the shop to the door, and below it where, when
/// and how it is paid.
class DeliveryPlan extends StatelessWidget {
  const DeliveryPlan({
    super.key,
    required this.shop,
    required this.address,
    required this.tooFar,
    required this.children,
  });

  final ShopSettings shop;
  final Address? address;
  final bool tooFar;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final address = this.address;
    return ClipRRect(
      borderRadius: Corner.large,
      child: Panel(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          children: [
            if (address != null)
              SizedBox(
                height: 136,
                child: Swap(
                  child: LiveMap(
                    key: ValueKey(address.id),
                    shop: shop.at,
                    home: address.at,
                    interactive: false,
                  ),
                ),
              ),
            if (address == null)
              PanelRow(
                icon: Icons.add_location_alt_outlined,
                title: 'Where should it go?',
                subtitle: 'Add your address to order',
                onTap: () => context.push<void>(Paths.newAddress).ignore(),
              )
            else
              AddressRow(address: address, onTap: () => pickAddress(context).ignore()),
            Unfold(
              child: tooFar
                  ? Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.small),
                      child: Text(
                        'This is ${distanceLabel(shop.at.kmTo(address!.at))} away. '
                        'We deliver up to ${distanceLabel(shop.radiusKm)} from the shop.',
                        style: context.text.labelMedium!.copyWith(color: pal.warn),
                      ),
                    )
                  : null,
            ),
            for (final child in children) ...[const Divider(indent: 18, endIndent: 18), child],
          ],
        ),
      ),
    );
  }
}

/// A choice that is already made. A tap opens it, right where it is.
class FoldRow extends StatelessWidget {
  const FoldRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.open,
    required this.onTap,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        expanded: open,
        child: PanelRow(
          icon: icon,
          title: title,
          subtitle: subtitle,
          onTap: onTap,
          trailing: AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: Motion.base,
            curve: Motion.out,
            child: Icon(Icons.expand_more_rounded, size: 24, color: context.pal.muted),
          ),
        ),
      ),
      Unfold(child: open ? child : null),
    ],
  );
}

/// How to pay: the chips, and the wallet for a first part when it does not cover all of it.
class PayChoice extends StatelessWidget {
  const PayChoice({super.key, required this.cart, required this.view, required this.onChanged});

  final Cart cart;
  final CartView view;
  final void Function(Cart Function(Cart) edit) onChanged;

  @override
  Widget build(BuildContext context) {
    final covers = view.wallet >= view.bill.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: ChoiceChips<PayMethod>(
            wraps: true,
            options: [
              for (final m in PayMethod.values)
                if (m != PayMethod.wallet || covers || cart.payMethod == m) Choice(m, m.label),
            ],
            value: cart.payMethod,
            onChanged: (m) => onChanged((c) => c.copyWith(payMethod: m, useWallet: false)),
          ),
        ),
        if (view.wallet.isPositive && !covers && cart.payMethod != PayMethod.wallet)
          SwitchRow(
            title: 'Use your wallet first',
            subtitle: 'You have ${view.wallet}',
            value: cart.useWallet,
            onChanged: (on) => onChanged((c) => c.copyWith(useWallet: on)),
          ),
      ],
    );
  }
}

/// What it comes to, in one line. A tap shows how it adds up.
class ShortBill extends StatelessWidget {
  const ShortBill({super.key, required this.view, required this.onTap});

  final CartView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Bill(:total, :saved) = view.bill;
    return Panel(
      onTap: onTap,
      label: 'Total $total. Show the bill',
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Total', style: context.text.titleMedium),
              Text(
                saved.isPositive ? 'You save $saved' : count(view.units, 'item'),
                style: context.text.bodySmall,
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RollingMoney(
                    value: total,
                    style: numberStyle(22, color: context.pal.ink),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.expand_more_rounded, size: 24, color: context.pal.muted),
            ],
          ),
        ],
      ),
    );
  }
}

/// The total, for above the swipe track when it does not fit on it.
class TotalAbove extends StatelessWidget {
  const TotalAbove(this.total, {super.key});

  final Money total;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.surface),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Total $total', style: context.text.titleMedium),
      ),
    ),
  );
}

/// Something that changed and is worth knowing before ordering.
class HeadsUp extends StatelessWidget {
  const HeadsUp({super.key, required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      color: pal.warnSoft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: pal.warn),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: context.text.bodySmall!.copyWith(color: pal.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Minutes until an order leaves the shop and reaches [address], as the shop plans it. Roads
/// are about a third longer than a straight line.
int minutesTo(ShopSettings shop, Address address) =>
    10 + etaMinutes(shop.at.kmTo(address.at) * 1.35);

/// What a time means: when it is at the door, or what a window of one's own is good for.
String whenWords(DeliverySlot? slot, Address? address, ShopSettings shop, DateTime now) {
  if (slot != null) {
    if (!shop.openOn(now)) return 'The shop is closed now. This is the time you chose.';
    return shop.expressFee.isPositive ? 'Without the ${shop.expressFee} express fee' : 'Two hours';
  }
  if (address == null) return 'Usually within the hour';
  // Rounded, because a promise to the minute would be made up.
  final minutes = (minutesTo(shop, address) / 5).round() * 5;
  return 'About $minutes min, around ${clockLabel(now.add(Duration(minutes: minutes)))}';
}

/// How the order is paid, in a few words.
String payTitle(Cart cart, CartView view) => view.bill.payable.isZero
    ? 'Paid from your wallet'
    : switch (cart.payMethod) {
        PayMethod.cash => 'Cash at the door',
        PayMethod.upi => 'UPI at the door',
        PayMethod.card => 'Card at the door',
        PayMethod.wallet => 'Wallet',
      };

/// What that means at the door.
String payWords(Cart cart, CartView view) {
  final Bill(:payable, :walletUsed) = view.bill;
  if (payable.isZero) return 'Leaves you ${view.wallet - walletUsed}';
  final door = switch (cart.payMethod) {
    PayMethod.cash => 'Keep $payable ready',
    PayMethod.upi => 'The rider shows a QR code for $payable',
    PayMethod.card => 'The rider brings the card machine',
    PayMethod.wallet => 'Your wallet is $payable short',
  };
  return walletUsed.isPositive && cart.payMethod != PayMethod.wallet
      ? '$door, after $walletUsed from your wallet'
      : door;
}
