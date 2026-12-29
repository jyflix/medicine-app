import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/coupon_words.dart';
import 'ticket_paper.dart';

/// One coupon in the list. A tap on the ticket opens it, and the stub has the switch.
class CouponCard extends ConsumerWidget {
  const CouponCard(this.coupon, {super.key, required this.now});

  final Coupon coupon;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, c = coupon;
    final stage = c.stageOn(now);
    final over = stage == CouponStage.ended;
    final quiet = over || !c.active;
    final used = c.used == 0 ? 'Not used yet' : 'Used ${timesWord(c.used)}';
    final dates = c.active || over ? c.datesOn(now) : 'Switched off';
    final ink = quiet ? pal.muted : pal.ink;
    return TicketPaper(
      quiet: quiet,
      onTap: () => context.push<void>(Paths.coupon(c.id)).ignore(),
      label: '${c.code}, ${c.worth}. $used. $dates',
      words: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              c.worth,
              style: context.text.headlineMedium!.copyWith(color: quiet ? pal.muted : null),
            ),
          ),
          const SizedBox(height: Gap.m),
          _Fact(Icons.shopping_bag_rounded, used, ink: ink),
          const SizedBox(height: 6),
          Swap(
            alignment: Alignment.centerLeft,
            child: _Fact(
              key: ValueKey(dates),
              c.active || over ? Icons.event_rounded : Icons.pause_circle_rounded,
              dates,
              ink: ink,
            ),
          ),
        ],
      ),
      stub: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: Gap.xs,
        children: [
          TicketCode(c.code, size: 14, color: quiet ? pal.muted : pal.onAccent),
          if (!over)
            CapsuleSwitch(
              value: c.active,
              label: '${c.code} on',
              onChanged: (on) => ref.read(apiProvider).saveCoupon(c.copyWith(active: on)),
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.words, {super.key, required this.ink});

  final IconData icon;
  final String words;
  final Color ink;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 7,
    children: [
      Icon(icon, size: 18, color: ink),
      Expanded(
        child: Text(words, style: context.text.labelMedium!.copyWith(color: ink)),
      ),
    ],
  );
}
