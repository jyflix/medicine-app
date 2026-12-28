import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'large_text.dart';
import 'rider_money.dart';

/// Makes the shop and [rider] even in one go: the cash from the doors against what the shop owes
/// for the trips, so that only the difference changes hands.
Future<void> settleUp(BuildContext context, AppUser rider) async {
  final part = await showAppSheet<LedgerKind>(
    context,
    title: 'Settle up with ${rider.firstName}',
    builder: (_) => _SettleUp(rider),
  );
  if (part == null || !context.mounted) return;
  await (part == LedgerKind.cash ? takeCash(context, rider) : payOut(context, rider));
}

class _SettleUp extends ConsumerStatefulWidget {
  const _SettleUp(this.rider);

  final AppUser rider;

  @override
  ConsumerState<_SettleUp> createState() => _SettleUpState();
}

class _SettleUpState extends ConsumerState<_SettleUp> {
  PayMethod _by = PayMethod.cash;

  /// What was settled. It stays on show while the sheet leaves, when both are zero already.
  ({Money cash, Money pay})? _done;

  Money _balance(LedgerKind kind) => Money(ref.watch(balanceOfProvider((widget.rider.id, kind))));

  Future<void> _settle(Money cash, Money pay) async {
    setState(() => _done = (cash: cash, pay: pay));
    try {
      await ref.read(apiProvider).settleRider(widget.rider.id, cash: cash, pay: pay, by: _by);
    } catch (_) {
      // More came in meanwhile, or the shop did not answer. The current sums count again.
      if (mounted) setState(() => _done = null);
      rethrow;
    }
    if (!mounted) return;
    Haptics.success();
    popIfOnTop(context);
    Toast.show(context, 'You and ${widget.rider.firstName} are even', tone: Tone.good);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.rider.firstName;
    final (:cash, :pay) =
        _done ?? (cash: _balance(LedgerKind.cash), pay: _balance(LedgerKind.earning));
    final both = cash.isPositive && pay.isPositive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Halves(name: name, cash: cash, pay: pay, apart: both && _by == PayMethod.upi),
        const SizedBox(height: Gap.l),
        Semantics(
          liveRegion: true,
          child: Stretch(
            child: Swap(
              waits: true,
              child: Text(
                settleWords(name, cash: cash, pay: pay, by: _by),
                key: ValueKey((cash, pay, _by)),
                textAlign: TextAlign.center,
                style: context.text.titleLarge,
              ),
            ),
          ),
        ),
        Unfold(
          child: !pay.isPositive
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: CapsuleTabs(
                    options: const [
                      Choice(PayMethod.cash, 'All in cash', icon: Icons.payments_outlined),
                      Choice(PayMethod.upi, 'Pay by UPI', icon: Icons.qr_code_2_rounded),
                    ],
                    value: _by,
                    onChanged: (by) => setState(() => _by = by),
                  ),
                ),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'We are even',
          onPressed: cash.isZero && pay.isZero ? null : () => _settle(cash, pay),
        ),
        const SizedBox(height: Gap.xs),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (cash.isPositive) _part(LedgerKind.cash, both ? 'Only the cash' : 'Only a part'),
            if (pay.isPositive) _part(LedgerKind.earning, both ? 'Only the pay' : 'Only a part'),
          ],
        ),
      ],
    );
  }

  Widget _part(LedgerKind kind, String words) =>
      TextButton(onPressed: () => Navigator.pop(context, kind), child: Text(words));
}

/// The two sums as the halves of a capsule: what the rider holds, and what the shop owes. They
/// meet and make one, as only the difference changes hands. Paid by UPI they stay [apart],
/// because then both sums move.
class _Halves extends StatelessWidget {
  const _Halves({required this.name, required this.cash, required this.pay, required this.apart});

  final String name;
  final Money cash, pay;
  final bool apart;

  static const _far = 34.0, _near = 5.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    // In very large text one stands above the other.
    final stands = isLargeText(context);
    return Springy(
      from: _far,
      target: apart ? _near : 0,
      spring: Motion.bouncy,
      builder: (context, at, _) {
        final gap = math.max(0.0, at);
        final halves = [
          _Half(
            label: '$name has in cash',
            sum: cash,
            fill: pal.primary,
            ink: pal.onPrimary,
            side: stands ? AxisDirection.up : AxisDirection.left,
            gap: gap,
          ),
          _Half(
            label: 'The shop owes $name',
            sum: pay,
            fill: pal.accent,
            ink: pal.onAccent,
            side: stands ? AxisDirection.down : AxisDirection.right,
            gap: gap,
          ),
        ];
        return stands
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: halves)
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final half in halves) Expanded(child: half)],
                ),
              );
      },
    );
  }
}

class _Half extends StatelessWidget {
  const _Half({
    required this.label,
    required this.sum,
    required this.fill,
    required this.ink,
    required this.side,
    required this.gap,
  });

  final String label;
  final Money sum;

  /// Its colours. With nothing in it, it is pale.
  final Color fill, ink;

  /// Which end of the capsule it is.
  final AxisDirection side;

  /// How far it is from the middle.
  final double gap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = sum.isZero ? pal.muted : this.ink;
    // Where they touch, they are one.
    const round = Radius.circular(44);
    final seam = Radius.circular(math.min(6, gap));
    Radius corner(AxisDirection a, AxisDirection b) => side == a || side == b ? round : seam;
    return Transform.translate(
      offset: switch (side) {
        AxisDirection.up => Offset(0, -gap),
        AxisDirection.down => Offset(0, gap),
        AxisDirection.left => Offset(-gap, 0),
        AxisDirection.right => Offset(gap, 0),
      },
      child: MergeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 88),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: sum.isZero ? pal.sunken : fill,
            borderRadius: BorderRadius.only(
              topLeft: corner(AxisDirection.left, AxisDirection.up),
              topRight: corner(AxisDirection.right, AxisDirection.up),
              bottomLeft: corner(AxisDirection.left, AxisDirection.down),
              bottomRight: corner(AxisDirection.right, AxisDirection.down),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: context.text.bodySmall!.copyWith(color: ink),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RollingMoney(
                  value: sum,
                  style: numberStyle(24, color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
