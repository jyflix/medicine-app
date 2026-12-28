import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/pickers.dart';
import '../common/promo_pager.dart' show promoPath;
import 'coupon_words.dart';

// Where a banner or a message can lead, and the field to choose that with.

/// The places in the shop that a banner or a message can lead to.
enum LeadKind {
  nowhere('Nowhere', Icons.block_rounded),
  offers('Offers', Icons.local_offer_rounded),
  category('Category', Icons.grid_view_rounded),
  product('Product', Icons.medication_rounded),
  coupon('Coupon', Icons.confirmation_number_rounded),
  prescription('Prescription', Icons.description_rounded);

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

/// The page a target opens, for a message. Empty when it leads nowhere.
String routeOf(String target) => target.isEmpty ? '' : promoPath(target);

/// Where something leads, in words, and why nobody can get there at the moment. `problem` is null
/// when everybody can.
typedef Lead = ({String place, String? problem});

/// Reads [target] against what is in the shop at the moment.
Lead leadOf(WidgetRef ref, String target, DateTime now) {
  final id = _idIn(target);
  switch (LeadKind.of(target)) {
    case LeadKind.nowhere || LeadKind.offers:
      return (place: 'Opens the offers', problem: null);
    case LeadKind.prescription:
      return (place: 'Opens the prescription upload', problem: null);
    case LeadKind.category:
      final name = ref.row(Col.categories, id)?.name;
      return name == null
          ? (place: 'Opens a category', problem: 'The category is gone')
          : (place: 'Opens $name', problem: null);
    case LeadKind.product:
      final product = ref.row(Col.products, id);
      if (product == null) return (place: 'Opens a product', problem: 'The product is gone');
      return (
        place: 'Opens ${product.name}',
        problem: !product.active
            ? '${product.name} is off sale'
            : product.mayPromote
            ? null
            : '${product.name} needs a prescription',
      );
    case LeadKind.coupon:
      final coupon = ref.rows(Col.coupons).where((c) => c.code == id).firstOrNull;
      if (coupon == null) return (place: 'Shows the coupon $id', problem: 'The coupon is gone');
      return (
        place: 'Shows the coupon $id',
        problem: coupon.liveOn(now)
            ? null
            : switch (coupon.stageOn(now)) {
                CouponStage.scheduled => '$id starts ${dayInside(coupon.startsAt, now)}',
                CouponStage.ended => '$id has ended',
                CouponStage.running => '$id is switched off',
              },
      );
  }
}

/// Lets somebody choose where a banner or a message leads. Sits in a [Form]: a choice that
/// is only half made is pointed out when the form is checked.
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

  /// The kinds to choose from. A banner always leads somewhere, and a message cannot lead to a
  /// coupon.
  final List<LeadKind> kinds;

  Future<void> _pick(BuildContext context, LeadKind kind) async {
    if (kind != LeadKind.product) return onChanged(kind.target);
    final product = await pickProduct(context, title: 'Which product?');
    if (product != null) onChanged('product:${product.id}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = LeadKind.of(target), id = _idIn(target);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips<LeadKind>(
          wraps: true,
          options: [for (final kind in kinds) Choice(kind, kind.label, icon: kind.icon)],
          value: kind,
          onChanged: (kind) => _pick(context, kind),
        ),
        Unfold(child: _more(context, ref, kind, id)),
        // Starts afresh with every choice, so that a complaint is gone once it is answered.
        FormField<String>(
          key: ValueKey(target),
          initialValue: target,
          validator: (target) => switch (LeadKind.of(target!)) {
            LeadKind.category when target.endsWith(':') => 'Choose which category.',
            LeadKind.coupon when target.endsWith(':') => 'Choose which coupon.',
            _ => whyNotAdvertised(target, ref.read(backendProvider).db.all(Col.products)),
          },
          builder: (field) => Unfold(
            child: field.hasError ? FaultNote(field.errorText!, key: const ValueKey('no')) : null,
          ),
        ),
      ],
    );
  }

  Widget? _more(BuildContext context, WidgetRef ref, LeadKind kind, String id) {
    switch (kind) {
      case LeadKind.category:
        final products = ref.rows(Col.products);
        return Padding(
          key: const ValueKey(LeadKind.category),
          padding: const EdgeInsets.only(top: Gap.s),
          child: ChoiceChips<String>(
            wraps: true,
            options: [
              // A shelf with nothing but prescription medicines is not advertised.
              for (final c in ref.watch(categoriesProvider))
                if (c.id == id || whyNotAdvertised('category:${c.id}', products) == null)
                  Choice(c.id, c.name),
            ],
            value: id,
            onChanged: (id) => onChanged('category:$id'),
          ),
        );
      case LeadKind.coupon:
        final now = ref.watch(clockProvider)();
        final codes = [
          for (final c in ref.rows(Col.coupons))
            if (c.code == id || c.stageOn(now) != CouponStage.ended) c.code,
        ];
        return Padding(
          key: const ValueKey(LeadKind.coupon),
          padding: const EdgeInsets.only(top: Gap.s),
          child: codes.isEmpty
              ? Text('There is no coupon to lead to yet.', style: context.text.bodySmall)
              : ChoiceChips<String>(
                  wraps: true,
                  options: [for (final code in codes) Choice(code, code)],
                  value: id,
                  onChanged: (code) => onChanged('coupon:$code'),
                ),
        );
      case LeadKind.product:
        final product = ref.row(Col.products, id);
        return Padding(
          key: const ValueKey(LeadKind.product),
          padding: const EdgeInsets.only(top: Gap.s),
          child: PanelGroup(
            children: [
              PanelRow(
                leading: product == null ? null : MedicineArt.product(product, size: 48),
                title: product?.name ?? 'This product is gone',
                subtitle: product == null ? 'Choose another one' : 'Tap to choose another one',
                onTap: () => _pick(context, LeadKind.product),
              ),
            ],
          ),
        );
      case _:
        return null;
    }
  }
}

/// What is wrong with something that is not a text field, in the words and colours a text
/// field would use.
class FaultNote extends StatelessWidget {
  const FaultNote(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.error_rounded, size: 17, color: context.pal.bad),
        const SizedBox(width: 6),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(words, style: context.text.bodySmall!.copyWith(color: context.pal.bad)),
          ),
        ),
      ],
    ),
  );
}
