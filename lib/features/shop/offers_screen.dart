import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../common/shelf.dart';
import 'glance.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_frame.dart';
import 'widgets/ticket.dart';

/// Coupons to tear off, and what costs less at the moment.
class OffersScreen extends ConsumerWidget {
  const OffersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(offersProvider);
    final products = ref.watch(goodPricesProvider);
    return ShopFrame(
      child: AppPage(
        title: 'Offers',
        slivers: [
          if (offers.isNotEmpty)
            PageSliver(
              top: Gap.m,
              child: SliverList.separated(
                itemCount: offers.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (context, i) {
                  final ticket = CouponTicket(key: ValueKey(offers[i].coupon.id), offer: offers[i]);
                  return i < 5 ? Arrive(index: i, child: ticket) : ticket;
                },
              ),
            ),
          if (products.isNotEmpty) ...[
            PageSliver(
              top: offers.isEmpty ? 0 : Gap.xl,
              child: const SliverToBoxAdapter(child: SectionTitle('Good prices today')),
            ),
            PageSliver(
              top: Gap.m,
              child: ShelfGrid(products: products),
            ),
          ],
          if (offers.isEmpty && products.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                title: 'No offers right now',
                body: 'New ones show up here and on your home page.',
                action: 'Look around the shop',
                onAction: () => context.go(Paths.customerHome),
              ),
            ),
        ],
      ),
    );
  }
}
