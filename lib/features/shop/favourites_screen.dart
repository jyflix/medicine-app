import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/shelf.dart';
import 'widgets/heart.dart';
import 'widgets/shelf_grid.dart';
import 'widgets/shop_frame.dart';

/// Everything the person has put a heart on.
class FavouritesScreen extends ConsumerStatefulWidget {
  const FavouritesScreen({super.key});

  @override
  ConsumerState<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends ConsumerState<FavouritesScreen> {
  /// Taken off a moment ago and still shrinking away, with the place each had.
  final _leaving = <String, int>{};
  final _timers = <Timer>[];

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    super.dispose();
  }

  Future<void> _remove(Product product, int place) async {
    final api = ref.read(apiProvider);
    if (_leaving.containsKey(product.id)) return;
    Haptics.tap();
    setState(() => _leaving[product.id] = place);
    _timers.add(Timer(Motion.quick, () => setState(() => _leaving.remove(product.id))));
    await attempt(context, () => api.toggleFavourite(product.id));
    if (!mounted || ref.read(isSavedProvider(product.id))) return;
    Toast.show(
      context,
      '${product.name} removed',
      action: 'Undo',
      onAction: () => api.toggleFavourite(product.id).ignore(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedProvider);
    final shown = [...saved];
    for (final MapEntry(key: id, value: place) in _leaving.entries) {
      if (saved.any((p) => p.id == id)) continue;
      if (ref.row(Col.products, id) case final p?) shown.insert(math.min(place, shown.length), p);
    }
    return ShopFrame(
      child: AppPage(
        title: 'Saved items',
        subtitle: saved.isEmpty ? null : count(saved.length, 'product'),
        slivers: [
          PageSliver(
            top: Gap.m,
            child: ShelfGrid(
              products: shown,
              leaving: _leaving.keys.toSet(),
              corner: (p) =>
                  HeartButton(product: p, small: true, onTap: () => _remove(p, shown.indexOf(p))),
            ),
          ),
          if (shown.isEmpty)
            SliverToBoxAdapter(
              child: Arrive(
                child: EmptyState(
                  art: const Spot(SpotKind.favourites),
                  title: 'Nothing saved yet',
                  body: 'Tap the heart on a product and it waits for you here.',
                  action: 'Find something',
                  onAction: () => context.push<void>(Paths.search).ignore(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
