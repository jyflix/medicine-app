import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/pickers.dart';
import '../common/promo_pager.dart' show promoPath;
import 'coupon_words.dart';

// Where a banner or a notification can lead, and the field to choose that with.

/// The places in the shop that a banner or a notification can lead to.
enum LeadKind {
  nowhere('Nothing', Icons.block_rounded),
  offers('Offers', Icons.local_offer_rounded),
  category('Category', Icons.grid_view_rounded),
  product('Product', Icons.medication_rounded),
  coupon('Coupon', Icons.confirmation_number_rounded),
  prescription('Upload prescription', Icons.description_rounded);

  const LeadKind(this.label, this.icon);

  final String label;
  final IconData icon;

  static const _offers = 'route:${Paths.offers}', _prescription = 'route:${Paths.newPrescription}';

  /// Reads the text stored in [Promo.target].
  static LeadKind of(String target) => switch (target.split(':').first) {
    'category' => category,
    'product' => product,
    'coupon' => coupon,
    'route' when target == _prescription => prescription,
    'route' => offers,
    _ => nowhere,
  };

  /// What to store when this kind is chosen. Those that need a choice end with a colon.
  String get target => switch (this) {
    nowhere => '',
    offers => _offers,
    category => 'category:',
    product => 'product:',
    coupon => 'coupon:',
    prescription => _prescription,
  };
}

/// The part after the colon: an id or a code.
String _idIn(String target) => target.substring(target.indexOf(':') + 1);

/// The page a target opens, for a notification. Empty when it leads nowhere.
String routeOf(String target) => target.isEmpty ? '' : promoPath(target);

/// What something leads to by its name, and why nobody can get there at the moment. `problem` is
/// null when everybody can.
typedef Lead = ({String place, String? problem});

/// Reads [target] against what is in the shop at the moment.
Lead leadOf(WidgetRef ref, String target, DateTime now) {
  final kind = LeadKind.of(target), id = _idIn(target);
  switch (kind) {
    case LeadKind.nowhere || LeadKind.offers || LeadKind.prescription:
      return (place: kind.label, problem: null);
    case LeadKind.category:
      final name = ref.row(Col.categories, id)?.name;
      return (place: name ?? kind.label, problem: name == null ? 'Category deleted' : null);
    case LeadKind.product:
      final product = ref.row(Col.products, id);
      return (
        place: product?.name ?? kind.label,
        problem: product == null
            ? 'Product deleted'
            : !product.active
            ? 'Not on sale'
            : product.mayPromote
            ? null
            : 'Needs a prescription',
      );
    case LeadKind.coupon:
      final coupon = ref.rows(Col.coupons).where((c) => c.code == id).firstOrNull;
      return (
        place: id,
        problem: coupon == null
            ? 'Coupon deleted'
            : coupon.liveOn(now)
            ? null
            : switch (coupon.stageOn(now)) {
                CouponStage.scheduled => 'Starts ${dayInside(coupon.startsAt, now)}',
                CouponStage.ended => 'Coupon ended',
                CouponStage.running => 'Coupon switched off',
              },
      );
  }
}

/// The field for where a banner or a notification leads. It looks like the others of its form and
/// opens a sheet with the places. Sits in a [Form], which points out a place that may not be
/// advertised.
class LeadPicker extends ConsumerWidget {
  const LeadPicker({
    super.key,
    required this.target,
    required this.onChanged,
    this.kinds = LeadKind.values,
  });

  /// See [Promo.target].
  final String target;
  final ValueChanged<String> onChanged;

  /// The kinds to choose from. A banner always leads somewhere, and a notification cannot lead to
  /// a coupon.
  final List<LeadKind> kinds;

  Future<void> _choose(BuildContext context) async {
    final kind = await showAppSheet<LeadKind>(
      context,
      title: 'Opens',
      padding: EdgeInsets.zero,
      builder: (context) => _Kinds(kinds, chosen: LeadKind.of(target)),
    );
    if (kind == null || !context.mounted) return;
    final to = await _which(context, kind);
    if (to != null) onChanged(to);
  }

  /// Asks which one, for a kind of which there are many. Null when nobody has chosen.
  Future<String?> _which(BuildContext context, LeadKind kind) async {
    Future<String?> ask(Widget choice) => showAppSheet<String>(
      context,
      title: kind.label,
      padding: EdgeInsets.zero,
      builder: (_) => choice,
    );
    switch (kind) {
      case LeadKind.category:
        return ask(_Categories(chosen: target));
      case LeadKind.coupon:
        return ask(_Codes(chosen: target));
      case LeadKind.product:
        final product = await pickProduct(context, title: kind.label);
        return product == null ? null : '${kind.target}${product.id}';
      case _:
        return kind.target;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppField(
    // A new one for every choice, so that a complaint is gone once it is answered.
    key: ValueKey(target),
    label: 'Opens',
    initialValue: leadOf(ref, target, ref.watch(clockProvider)()).place,
    icon: LeadKind.of(target).icon,
    suffix: Icon(Icons.expand_more_rounded, color: context.pal.muted),
    onTap: () => _choose(context).ignore(),
    validator: (_) => whyNotAdvertised(target, ref.read(backendProvider).db.all(Col.products)),
  );
}

/// Closes its sheet with one of the kinds.
class _Kinds extends StatelessWidget {
  const _Kinds(this.kinds, {required this.chosen});

  final List<LeadKind> kinds;
  final LeadKind chosen;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final kind in kinds)
        PanelRow(
          icon: kind.icon,
          title: kind.label,
          // Those that need another choice have the arrow of a row that leads on.
          trailing: kind.target.endsWith(':') ? null : _Chosen(kind == chosen),
          onTap: () => Navigator.pop(context, kind),
        ),
    ],
  );
}

/// Closes its sheet with the target of a category.
class _Categories extends ConsumerWidget {
  const _Categories({required this.chosen});

  final String chosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(productsProvider);
    return Column(
      children: [
        for (final c in ref.watch(categoriesProvider))
          // A shelf with nothing but prescription medicines is not advertised.
          if (whyNotAdvertised('category:${c.id}', products) == null)
            PanelRow(
              leading: CategoryArt(c.art, tint: Color(c.tint), size: 42),
              title: c.name,
              trailing: _Chosen('category:${c.id}' == chosen),
              onTap: () => Navigator.pop(context, 'category:${c.id}'),
            ),
      ],
    );
  }
}

/// Closes its sheet with the target of a coupon.
class _Codes extends ConsumerWidget {
  const _Codes({required this.chosen});

  final String chosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final codes = [
      for (final c in ref.rows(Col.coupons))
        if (c.stageOn(now) != CouponStage.ended) c.code,
    ];
    if (codes.isEmpty) {
      return const EmptyState(art: Spot(SpotKind.search), title: 'No coupons yet');
    }
    return Column(
      children: [
        for (final code in codes)
          PanelRow(
            icon: LeadKind.coupon.icon,
            title: code,
            trailing: _Chosen('coupon:$code' == chosen),
            onTap: () => Navigator.pop(context, 'coupon:$code'),
          ),
      ],
    );
  }
}

/// Marks the row that is chosen at the moment.
class _Chosen extends StatelessWidget {
  const _Chosen(this.isIt);

  final bool isIt;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 24,
    child: isIt
        ? Icon(Icons.check_rounded, color: context.pal.primaryText, semanticLabel: 'Chosen')
        : null,
  );
}
