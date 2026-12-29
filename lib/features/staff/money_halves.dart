import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import 'large_text.dart';

/// The money between the shop and its riders as the two halves of a capsule: the cash to collect,
/// and the pay that is due. They click shut when the page opens.
class MoneyHalves extends StatelessWidget {
  const MoneyHalves({super.key, required this.cash, required this.pay, this.only});

  final Money cash, pay;

  /// The one half that matters now. The other one turns pale and moves away from it.
  final LedgerKind? only;

  static const _far = 34.0, _near = 5.0, _shut = 1.5;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    // In very large text one stands above the other.
    final stands = isLargeText(context);
    return Springy(
      from: _far,
      target: only == null ? _shut : _near,
      spring: Motion.bouncy,
      builder: (context, at, _) {
        final gap = math.max(_shut, at);
        final halves = [
          _Half(
            label: 'To collect',
            sum: cash,
            isOn: cash.isPositive && only != LedgerKind.earning,
            fill: pal.primary,
            ink: pal.onPrimary,
            side: stands ? AxisDirection.up : AxisDirection.left,
            gap: gap,
          ),
          _Half(
            label: 'To pay',
            sum: pay,
            isOn: pay.isPositive && only != LedgerKind.cash,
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
    required this.isOn,
    required this.fill,
    required this.ink,
    required this.side,
    required this.gap,
  });

  final String label;
  final Money sum;

  /// Whether it has its colours, [fill] and [ink]. Otherwise it is pale.
  final bool isOn;
  final Color fill, ink;

  /// Which end of the capsule it is.
  final AxisDirection side;

  /// How far it is from the middle.
  final double gap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = isOn ? this.ink : pal.muted;
    const round = Radius.circular(44), seam = Radius.circular(8);
    Radius corner(AxisDirection a, AxisDirection b) => side == a || side == b ? round : seam;
    return Transform.translate(
      offset: switch (side) {
        AxisDirection.up => Offset(0, -gap),
        AxisDirection.down => Offset(0, gap),
        AxisDirection.left => Offset(-gap, 0),
        AxisDirection.right => Offset(gap, 0),
      },
      child: MergeSemantics(
        child: AnimatedContainer(
          duration: Motion.quick,
          padding: EdgeInsets.fromLTRB(side == AxisDirection.right ? 20 : 26, 20, 14, 20),
          decoration: BoxDecoration(
            color: isOn ? fill : pal.sunken,
            borderRadius: BorderRadius.only(
              topLeft: corner(AxisDirection.left, AxisDirection.up),
              topRight: corner(AxisDirection.right, AxisDirection.up),
              bottomLeft: corner(AxisDirection.left, AxisDirection.down),
              bottomRight: corner(AxisDirection.right, AxisDirection.down),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: Gap.xs,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RollingMoney(
                  value: sum,
                  style: numberStyle(32, color: ink),
                ),
              ),
              Text(label, style: context.text.titleSmall!.copyWith(color: ink)),
            ],
          ),
        ),
      ),
    );
  }
}
