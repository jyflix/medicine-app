import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/order_steps.dart' show riderBooksProvider;
import '../admin_paths.dart';
import 'wallet_book.dart';

/// What is still open between the shop and the people around it: the cash that riders have to hand
/// in, what they have earned, and what is in the wallets of the customers.
typedef OpenSums = ({Money cash, Money earned, Money wallets});

/// The [OpenSums] of this moment. Null as long as there is nobody who could owe anything.
final openSumsProvider = Provider.autoDispose<OpenSums?>((ref) {
  final books = ref.watch(riderBooksProvider), today = ref.watch(clockProvider)();
  final wallets = ref.watch(walletBookProvider(DateTime(today.year, today.month)));
  if (books.isEmpty && wallets.wallets.isEmpty) return null;
  Money open(Iterable<Money> sums) => Money.sum(sums.where((sum) => sum.isPositive));
  return (
    cash: open(books.map((b) => b.cash)),
    earned: open(books.map((b) => b.owed)),
    wallets: wallets.total,
  );
});

/// The two sums as one capsule: what the shop gets in one half, what it owes in the other.
class MoneyCard extends StatelessWidget {
  const MoneyCard(this.sums, {super.key});

  final OpenSums sums;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Half(
              label: 'To collect',
              sum: sums.cash,
              icon: Icons.south_west_rounded,
              color: pal.primary,
              ink: pal.onPrimary,
              shape: const BorderRadius.horizontal(left: Radius.circular(Corner.sheet)),
              onTap: () => context.push<void>(Paths.shopRiders).ignore(),
            ),
          ),
          Expanded(
            child: _Half(
              label: 'To pay',
              sum: sums.earned + sums.wallets,
              icon: Icons.north_east_rounded,
              color: pal.accent,
              ink: pal.onAccent,
              shape: const BorderRadius.horizontal(right: Radius.circular(Corner.sheet)),
              onTap: () => showAppSheet<void>(
                context,
                title: 'To pay',
                padding: EdgeInsets.zero,
                builder: (context) => const _ToPay(),
              ).ignore(),
            ),
          ),
        ],
      ),
    );
  }
}

class _Half extends StatelessWidget {
  const _Half({
    required this.label,
    required this.sum,
    required this.icon,
    required this.color,
    required this.ink,
    required this.shape,
    required this.onTap,
  });

  final String label;
  final Money sum;

  /// Which way the money goes.
  final IconData icon;
  final Color color, ink;
  final BorderRadius shape;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: '$label, $sum',
    depth: 0.98,
    shape: RoundedRectangleBorder(borderRadius: shape),
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: shape),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: WholeWords(
                    child: Text(label, style: context.text.titleSmall!.copyWith(color: ink)),
                  ),
                ),
                if (context.roomy)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ink.withValues(alpha: 0.14),
                    ),
                    child: SizedBox.square(dimension: 30, child: Icon(icon, size: 18, color: ink)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: RollingMoney(
                value: sum,
                style: numberStyle(27, color: ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Whose money it is that the shop still has.
class _ToPay extends ConsumerWidget {
  const _ToPay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sums = ref.watch(openSumsProvider);
    void open(String path) {
      Navigator.pop(context);
      context.push<void>(path).ignore();
    }

    return Column(
      children: [
        for (final (role, name, sum, path) in [
          (Role.rider, 'Riders', sums?.earned, Paths.shopRiders),
          (Role.customer, 'Wallets', sums?.wallets, AdminPaths.wallets),
        ])
          PanelRow(
            leading: RoleIcon(role, size: 42),
            title: name,
            value: '${sum ?? Money.zero}',
            onTap: () => open(path),
          ),
      ],
    );
  }
}
