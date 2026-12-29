import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/living_list.dart';
import '../../staff/shelves.dart';
import '../order_list.dart';
import '../receive_screen.dart';
import 'box_scene.dart';

/// The ways from the shelves to what they need: the list for the wholesaler, the categories, and
/// every delivery that is on its way.
class StockTools extends StatelessWidget {
  const StockTools({super.key, required this.filter, required this.toBuy, required this.awaited});

  final StockFilter filter;

  /// How many products run out.
  final int toBuy;

  /// Deliveries that have yet to come.
  final List<Purchase> awaited;

  @override
  Widget build(BuildContext context) => Unfold(
    child: switch (filter) {
      StockFilter.all => _All(toBuy, awaited, key: const ValueKey('all')),
      // Here it is about nothing else than buying.
      StockFilter.low || StockFilter.out => CapsuleButton(
        key: const ValueKey('buying'),
        label: 'Order list',
        icon: Icons.playlist_add_check_rounded,
        trailing: toBuy == 0 ? null : '$toBuy',
        tone: ButtonTone.soft,
        celebrate: false,
        onPressed: () => openOrderList(context),
      ),
      _ => null,
    },
  );
}

class _All extends StatelessWidget {
  const _All(this.toBuy, this.awaited, {super.key});

  final int toBuy;
  final List<Purchase> awaited;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _Tile(
        title: 'Order list',
        art: SpotKind.orders,
        waiting: toBuy,
        onTap: () => openOrderList(context),
      ),
      _Tile(
        title: 'Categories',
        art: SpotKind.stock,
        onTap: () => context.push<void>(Paths.shopCategories).ignore(),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (context.roomy)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: [for (final tile in tiles) Expanded(child: tile)],
            ),
          )
        else
          Column(spacing: Gap.m, children: tiles),
        LivingList(
          items: awaited,
          idOf: (p) => p.id,
          builder: (context, p) => Padding(
            padding: const EdgeInsets.only(top: Gap.m),
            child: _Delivery(p),
          ),
          gap: 0,
        ),
      ],
    );
  }
}

/// A picture with its name, and with the number of what waits behind it.
class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.art, this.waiting = 0, required this.onTap});

  final String title;
  final SpotKind art;
  final int waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      radius: Corner.m,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      label: waiting == 0 ? title : '$title, ${count(waiting, 'product')} to buy',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 1, style: context.text.titleMedium),
          Row(
            children: [
              if (waiting > 0)
                DecoratedBox(
                  decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.accent),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: RollingNumber(
                      value: waiting,
                      style: numberStyle(15, color: pal.onAccent),
                    ),
                  ),
                ),
              const Spacer(),
              // A page that is open all day needs no pictures that never rest.
              TickerMode(enabled: false, child: Spot(art, size: 60)),
            ],
          ),
        ],
      ),
    );
  }
}

/// A box that is on its way, with the button for the moment it is here.
class _Delivery extends StatelessWidget {
  const _Delivery(this.purchase);

  final Purchase purchase;

  @override
  Widget build(BuildContext context) {
    final words = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('On the way', style: context.text.titleMedium),
          Text(count(purchase.lines.length, 'product'), style: context.text.bodySmall),
        ],
      ),
    );
    final button = CapsuleButton(
      label: 'Receive',
      small: true,
      expand: !context.roomy,
      celebrate: false,
      onPressed: () => openBox(context, purchase.id),
    );
    return Panel(
      radius: Corner.m,
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      child: context.roomy
          ? Row(
              spacing: Gap.m,
              children: [
                const BoxMark(),
                Expanded(child: words),
                button,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.s,
              children: [words, button],
            ),
    );
  }
}
