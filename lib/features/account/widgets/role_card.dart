import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Something the app does, with a picture for it.
typedef _Feature = (IconData icon, String words);

/// What the app does for one role: its picture and its name on its own two colours, and below them
/// the things people do with it. docs/features.md has all of it.
class RoleCard extends StatelessWidget {
  const RoleCard(this.role, {super.key});

  final Role role;

  static const _features = <Role, List<_Feature>>{
    Role.customer: [
      (Icons.search_rounded, 'Find by name or symptom'),
      (Icons.upload_file_rounded, 'Upload prescriptions'),
      (Icons.two_wheeler_rounded, 'Live order tracking'),
      (Icons.alarm_rounded, 'Reminders and refill plans'),
      (Icons.family_restroom_rounded, 'Family allergy checks'),
    ],
    Role.shopkeeper: [
      (Icons.shopping_bag_rounded, 'Accept and pack orders'),
      (Icons.fact_check_rounded, 'Review prescriptions'),
      (Icons.point_of_sale_rounded, 'Counter sales and bills'),
      (Icons.inventory_2_rounded, 'Stock by batch and expiry'),
      (Icons.bar_chart_rounded, 'Sales, profit and GST'),
    ],
    Role.rider: [
      (Icons.toggle_on_rounded, 'Accept or decline orders'),
      (Icons.navigation_rounded, 'Directions to every door'),
      (Icons.pin_rounded, 'Safe handover with a code'),
      (Icons.payments_rounded, 'Exact cash and change'),
      (Icons.account_balance_wallet_rounded, 'Earnings by day and week'),
    ],
    Role.admin: [
      (Icons.dashboard_rounded, 'Live overview of the day'),
      (Icons.groups_rounded, 'Approve and manage staff'),
      (Icons.local_offer_rounded, 'Coupons and notifications'),
      (Icons.map_rounded, 'Delivery area and fees'),
      (Icons.history_rounded, 'Reviews and activity log'),
    ],
    Role.support: [
      (Icons.forum_rounded, 'Chats sorted by urgency'),
      (Icons.receipt_long_rounded, 'Order details in every chat'),
      (Icons.currency_rupee_rounded, 'Refunds for single items'),
      (Icons.quickreply_rounded, 'Ready answers'),
      (Icons.medication_rounded, 'Help from the pharmacist'),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(role, context.pal.brightness);
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.l)),
            child: ColoredBox(
              color: pal.primary,
              child: Row(
                children: [
                  ColoredBox(
                    color: pal.accent,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                      child: RoleEmblem(role, size: 64),
                    ),
                  ),
                  const SizedBox(width: Gap.l),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        role.label,
                        style: context.text.headlineSmall!.copyWith(color: pal.onPrimary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: _Features(_features[role]!, ink: pal.primaryText),
          ),
        ],
      ),
    );
  }
}

/// Says in the demo that this is one, and what that means.
class DemoCard extends ConsumerWidget {
  const DemoCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    return Panel(
      color: pal.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.m,
        children: [
          if (context.roomy)
            Center(child: ShopFront(open: 1, name: ref.watch(shopProvider).name, height: 150)),
          Text('Demo app', style: context.text.titleLarge!.copyWith(color: pal.onSoft)),
          _Features(const [
            (Icons.storefront_rounded, 'The pharmacy, people and medicines are made up'),
            (Icons.money_off_rounded, 'Nothing is ordered or paid'),
            (Icons.switch_account_rounded, 'Switch between five roles'),
            (Icons.restart_alt_rounded, 'Reset the demo anytime'),
          ], ink: pal.onSoft),
        ],
      ),
    );
  }
}

/// A list that is quick to go through with the eyes.
class _Features extends StatelessWidget {
  const _Features(this.features, {required this.ink});

  final List<_Feature> features;

  /// Of the icons.
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyMedium!;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Column(
      spacing: Gap.m,
      children: [
        for (final (icon, words) in features)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.m,
            children: [
              // In the middle of the first line, however large the letters are.
              SizedBox(
                height: line,
                child: Icon(icon, size: 22, color: ink),
              ),
              Expanded(child: Text(words, style: style)),
            ],
          ),
      ],
    );
  }
}
