import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../shop/widgets/promo_pager.dart' show promosProvider;
import 'manage/banner_editor.dart';
import 'manage/banner_list.dart';
import 'manage/banner_paint.dart';
import 'widgets/pulse.dart';

/// The banners on the shop's home page: as customers see them, and below that all of them in
/// the order they come in.
class PromosScreen extends ConsumerStatefulWidget {
  const PromosScreen({super.key});

  @override
  ConsumerState<PromosScreen> createState() => _PromosScreenState();
}

class _PromosScreenState extends ConsumerState<PromosScreen> with EveryMinute {
  /// The new order while it is being saved, so that the list does not jump back meanwhile.
  List<String>? _order;

  /// The banner that was moved last.
  String? _moved;

  List<Promo> _sorted(List<Promo> all) {
    final order = _order;
    int place(Promo p) => order == null
        ? p.sort
        : order.contains(p.id)
        ? order.indexOf(p.id)
        : order.length;
    return all..sort((a, b) {
      final by = place(a) - place(b);
      return by != 0 ? by : a.id.compareTo(b.id);
    });
  }

  Future<void> _move(int from, int to) async {
    final next = _sorted(ref.read(backendProvider).db.all(Col.promos).toList());
    if (from == to || from >= next.length) return;
    final moved = next.removeAt(from);
    next.insert(to.clamp(0, next.length), moved);
    setState(() {
      _order = [for (final p in next) p.id];
      _moved = moved.id;
    });
    await attempt(context, () async {
      for (final (i, p) in next.indexed) {
        if (p.sort != i + 1) await ref.read(apiProvider).savePromo(p.copyWith(sort: i + 1));
      }
    });
    if (mounted) setState(() => _order = null);
  }

  @override
  Widget build(BuildContext context) {
    final all = _sorted(ref.rows(Col.promos)), seen = ref.watch(promosProvider);
    final showing = _order == null ? seen : _sorted([...seen]);
    return AppPage(
      title: 'Banners',
      subtitle: all.isEmpty
          ? null
          : showing.isEmpty
          ? 'None showing'
          : '${showing.length} showing',
      bottom: CapsuleButton(
        label: 'New banner',
        icon: Icons.add_rounded,
        onPressed: () => editBanner(context, sort: all.isEmpty ? 1 : all.last.sort + 1).ignore(),
      ),
      hero: showing.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: Gap.s),
              child: BannerCarousel(
                showing,
                show: _moved,
                onOpen: (promo) => editBanner(context, id: promo.id).ignore(),
              ),
            ),
      slivers: [
        if (all.isEmpty)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: _Sample(),
                title: 'No banners yet',
                body: 'Banners are the first thing customers see when they open the shop.',
              ),
            ),
          )
        else ...[
          PageSliver(
            top: Gap.l,
            child: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle('All banners'),
                  Text('Hold a handle and drag to change the order', style: context.text.bodySmall),
                ],
              ),
            ),
          ),
          PageSliver(
            top: Gap.m,
            child: SliverReorderableList(
              itemCount: all.length,
              onReorderStart: (_) => Haptics.snap(),
              onReorderItem: _move,
              proxyDecorator: (child, _, animation) => _Lifted(animation, child: child),
              itemBuilder: (context, i) => Padding(
                key: ValueKey(all[i].id),
                padding: const EdgeInsets.only(bottom: Gap.m),
                child: BannerCard(
                  all[i],
                  index: i,
                  now: now,
                  onOpen: () => editBanner(context, id: all[i].id).ignore(),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A card in the hand: a little larger, with a shadow under it.
class _Lifted extends StatelessWidget {
  const _Lifted(this.animation, {required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final t = Motion.reduced(context) ? 1.0 : Curves.easeOut.transform(animation.value);
      return Transform.scale(
        scale: 1 + 0.03 * t,
        child: Stack(
          children: [
            Positioned.fill(
              bottom: Gap.m,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: Corner.large,
                  boxShadow: [
                    for (final s in context.pal.lift)
                      s.copyWith(color: s.color.withValues(alpha: s.color.a * t)),
                  ],
                ),
              ),
            ),
            child!,
          ],
        ),
      );
    },
    child: child,
  );
}

/// What a banner looks like, for somebody who has never made one.
class _Sample extends StatelessWidget {
  const _Sample();

  static const _banner = Promo(
    id: 'sample',
    title: 'Your first banner',
    body: 'An offer, something new or a reminder',
    cta: 'Look inside',
    target: '',
    art: 'vitamins',
  );

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: Gap.m),
    child: SizedBox(width: 300, child: ExcludeSemantics(child: PaintedBanner(_banner))),
  );
}
