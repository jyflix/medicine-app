import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/living_list.dart';
import '../staff/coupon_words.dart';
import '../staff/pulse.dart';
import 'manage/coupon_card.dart';
import 'manage/coupon_reads.dart';

/// Every coupon as the ticket customers see it, with a switch on the stub.
class CouponsScreen extends ConsumerStatefulWidget {
  const CouponsScreen({super.key});

  @override
  ConsumerState<CouponsScreen> createState() => _CouponsScreenState();
}

class _CouponsScreenState extends ConsumerState<CouponsScreen> with EveryMinute {
  static const _titles = {
    CouponStage.running: 'Running',
    CouponStage.scheduled: 'Scheduled',
    CouponStage.ended: 'Ended',
  };

  @override
  Widget build(BuildContext context) {
    final now = this.now;
    final all = ref.rows(Col.coupons);
    final stages = couponsByStage(all, now);
    return AppPage(
      title: 'Coupons',
      subtitle: all.isEmpty ? null : couponFact(all, now),
      bottom: CapsuleButton(
        label: 'New coupon',
        icon: Icons.add_rounded,
        onPressed: () => context.push<void>(Paths.newCoupon).ignore(),
      ),
      children: [
        if (all.isEmpty)
          const EmptyState(
            art: Spot(SpotKind.wallet),
            title: 'No coupons yet',
            body: 'Make one, and customers find it with their offers and at the checkout.',
          ),
        for (final MapEntry(key: stage, value: coupons) in stages.entries)
          if (coupons.isNotEmpty)
            Column(
              key: ValueKey(stage),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle(_titles[stage]!),
                const SizedBox(height: Gap.m),
                LivingList(
                  items: coupons,
                  idOf: (c) => c.id,
                  builder: (context, c) => CouponCard(c, now: now),
                ),
              ],
            ),
      ],
    );
  }
}
