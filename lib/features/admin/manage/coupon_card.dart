import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/coupon_words.dart';
import 'coupon_reads.dart';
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
    final lately = ref.watch(couponUsesProvider.select((uses) => uses[c.id] ?? 0));
    final used = usedWords(c.used, lately);
    final dates = c.active || over ? c.datesOn(now) : 'Switched off';
    final ink = quiet ? pal.muted : pal.ink;
    return TicketPaper(
      quiet: quiet,
      onTap: () => context.push<void>(Paths.coupon(c.id)).ignore(),
      label: '${c.code}, ${c.title}. ${c.worth}. $used. $dates. Change it',
      words: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WholeWords(
            child: Text(
              c.worth,
              style: context.text.headlineMedium!.copyWith(color: quiet ? pal.muted : null),
            ),
          ),
          const SizedBox(height: 2),
          Text(c.title, style: context.text.bodySmall),
          const SizedBox(height: 10),
          _Fact(Icons.shopping_basket_rounded, used, ink: ink),
          const SizedBox(height: 4),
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
        children: [
          TicketCode(c.code, size: 13.5, color: quiet ? pal.muted : pal.onAccent),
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
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 17, color: ink),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(words, style: context.text.labelMedium!.copyWith(color: ink, height: 1.35)),
      ),
    ],
  );
}
