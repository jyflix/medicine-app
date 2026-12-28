import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/cautions.dart';
import '../../staff/order_steps.dart' show firstNameOf;
import '../bill.dart';
import '../regulars.dart';
import '../till.dart';
import 'customer_sheet.dart';
import 'into_view.dart';
import 'till_products.dart' show Ring;

// What the till shows about a customer it knows: the products they usually take, and whose bill it
// is.

/// The place of the regular's face at the top of the bill.
const customerFace = 'customer';

/// What the regular at the counter comes back for, as far as it is not on the bill yet: one tap
/// for each, or the first button for all of it. Without a regular, and once everything is on
/// the bill, there is nothing.
class UsualStrip extends ConsumerStatefulWidget {
  const UsualStrip({super.key, required this.onAdd});

  final Ring onAdd;

  @override
  ConsumerState<UsualStrip> createState() => _UsualStripState();
}

class _UsualStripState extends ConsumerState<UsualStrip> {
  /// One after another, so that the eye can follow them onto the bill.
  static const _pace = Duration(milliseconds: 90);

  final _chips = <String, GlobalKey>{};

  Future<void> _addAll(List<Product> left) async {
    for (final (i, p) in left.indexed) {
      if (i > 0 && !Motion.reduced(context)) await Future<void>.delayed(_pace);
      if (!mounted) return;
      // A finger or the scanner was quicker.
      if (ref.read(counterBillProvider).items.containsKey(p.id)) continue;
      final chip = _chips[p.id]?.currentContext;
      if (chip == null || !chip.mounted) return;
      widget.onAdd(chip, p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usual = ref.watch(usualProvider);
    final onBill = ref.watch(counterBillProvider.select((b) => b.items));
    final left = [...usual.where((p) => !onBill.containsKey(p.id))];
    // On a small phone it opens above the bill that is on the screen.
    ref.listen(counterBillProvider.select((b) => b.customerId), (_, _) {
      final items = ref.read(counterBillProvider).items;
      final opens = ref.read(usualProvider).any((p) => !items.containsKey(p.id));
      if (opens) comeIntoView(context).ignore();
    });
    return Unfold(
      child: left.isEmpty
          ? null
          : LayoutBuilder(
              key: ValueKey(ref.watch(counterBillProvider.select((b) => b.customerId))),
              builder: (context, box) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: EdgeInsets.fromLTRB(
                  pageInset(box.maxWidth),
                  Gap.m,
                  pageInset(box.maxWidth) - Gap.s,
                  0,
                ),
                child: Row(
                  children: [
                    if (usual.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(right: Gap.s),
                        child: CapsuleButton(
                          label: 'The usual',
                          tone: ButtonTone.soft,
                          small: true,
                          expand: false,
                          celebrate: false,
                          onPressed: () => _addAll(left),
                        ),
                      ),
                    for (final p in usual)
                      _Chip(
                        p,
                        key: _chips[p.id] ??= GlobalKey(),
                        onBill: onBill.containsKey(p.id),
                        onAdd: widget.onAdd,
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// One product of the usual. It leaves the strip as its pack drops onto the bill, and the next
/// one comes to the same finger.
class _Chip extends ConsumerWidget {
  const _Chip(this.product, {super.key, required this.onBill, required this.onAdd});

  final Product product;
  final bool onBill;
  final Ring onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    // Two makers of the same thing can only be told apart by the maker.
    final twin = ref.watch(sharedNamesProvider.select((names) => names.contains(product.name)));
    return Springy(
      target: onBill ? 0 : 1,
      builder: (context, t, chip) => ClipRect(
        clipBehavior: t < 1 ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: t.clamp(0, 1),
          child: Opacity(opacity: t.clamp(0, 1), child: chip),
        ),
      ),
      child: IgnorePointer(
        ignoring: onBill,
        child: ExcludeSemantics(
          excluding: onBill,
          child: Padding(
            padding: const EdgeInsets.only(right: Gap.s),
            child: Pressable(
              onTap: () => onAdd(context, product),
              label: ['Add ${product.name}', if (twin) product.maker, 'as usual'].join(', '),
              shape: const StadiumBorder(),
              child: DecoratedBox(
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.surface),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
                  child: Row(
                    children: [
                      MedicineArt.product(product, size: 34),
                      const SizedBox(width: 6),
                      Text.rich(
                        TextSpan(
                          text: product.name,
                          children: [
                            if (twin)
                              TextSpan(
                                text: '  ${product.maker.split(' ').first}',
                                style: TextStyle(color: pal.muted, fontWeight: FontWeight.w400),
                              ),
                          ],
                        ),
                        style: context.text.labelMedium!.copyWith(color: pal.ink),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.add_rounded, size: 18, color: pal.primaryText),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Who the bill is for: a way to say so, a name to write on it, or a regular and what they get.
class CustomerRow extends ConsumerWidget {
  const CustomerRow({super.key});

  void _takeOff(BuildContext context, WidgetRef ref) {
    final keeper = ref.read(counterBillProvider.notifier), before = ref.read(counterBillProvider);
    keeper.noteCustomer(name: '', phone: '');
    Toast.show(
      context,
      '${firstNameOf(before.customer)} is off the bill',
      icon: Icons.person_off_rounded,
      action: 'Undo',
      onAction: () => keeper.restore(before.copyWith(items: ref.read(counterBillProvider).items)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CounterBill(:customerId, :customer, :phone) = ref.watch(counterBillProvider);
    if (customerId.isEmpty) {
      final nobody = customer.isEmpty && phone.isEmpty;
      return PanelRow(
        icon: nobody ? Icons.person_add_alt_1_rounded : Icons.person_rounded,
        title: nobody
            ? 'Add a customer'
            : customer.isEmpty
            ? phoneLabel(phone)
            : customer,
        subtitle: nobody
            ? 'For points, their usual, or a name on the bill'
            : customer.isEmpty || phone.isEmpty
            ? null
            : phoneLabel(phone),
        onTap: () => askForCustomer(context, ref),
      );
    }
    final gone = ref.watch(billCustomerProvider) == null;
    final points = pointsFor(
      ref.watch(billViewProvider.select((v) => v.bill.subtotal)),
      ref.watch(shopProvider),
    );
    return PanelRow(
      leading: ExcludeSemantics(
        child: Avatar(name: customer, tint: tintOf(customerId), size: 42),
      ),
      title: customer,
      subtitle: gone
          ? 'This account was closed. Take it off the bill.'
          : 'Gets ${points > 0 ? '${count(points, 'point')} and ' : ''}the receipt on the phone',
      trailing: RoundButton(
        icon: Icons.close_rounded,
        label: 'Take ${firstNameOf(customer)} off the bill',
        onTap: () => _takeOff(context, ref),
      ),
    );
  }
}

/// The allergies on record in the family of the regular.
String regularAllergies(WidgetRef ref) =>
    familyAllergies(ref.watch(billCustomerProvider)?.patients ?? const []);
