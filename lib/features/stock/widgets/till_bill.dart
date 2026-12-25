import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/living_list.dart';
import '../../common/swipe_away.dart';
import '../bill.dart';
import '../till.dart';
import 'aside_bills.dart';
import 'landing.dart';
import 'till_sheets.dart';

/// The packs that are falling onto the bill, and how many have landed. The bill knows at once
/// what is on it, but the total waits for them: first the pack, then the money.
final fallingProvider = NotifierProvider<Falling, ({int packs, int landed})>(Falling.new);

final class Falling extends Notifier<({int packs, int landed})> {
  @override
  ({int packs, int landed}) build() => (packs: 0, landed: 0);

  void drop() => state = (packs: state.packs + 1, landed: state.landed);

  void land() {
    Haptics.tick();
    if (ref.mounted) state = (packs: state.packs - 1, landed: state.landed + 1);
  }
}

/// The running total, and the way to put the whole bill aside.
class BillTotal extends ConsumerStatefulWidget {
  const BillTotal({super.key});

  @override
  ConsumerState<BillTotal> createState() => _BillTotalState();
}

class _BillTotalState extends ConsumerState<BillTotal> {
  late BillView _shown = ref.read(billViewProvider);
  int _landed = 0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final view = ref.watch(billViewProvider), falling = ref.watch(fallingProvider);
    if (falling.packs == 0 || falling.landed != _landed) _shown = view;
    _landed = falling.landed;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bill', style: context.text.titleLarge),
                  Text(
                    _shown.isEmpty ? 'Nothing on it yet' : count(_shown.units, 'item'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Gap.s),
          Swap(
            child: view.isEmpty
                ? const SizedBox()
                : _hasRoomForWords(context, box.maxWidth, view.total)
                ? CapsuleButton(
                    key: const ValueKey('words'),
                    label: 'Put aside',
                    tone: ButtonTone.light,
                    small: true,
                    expand: false,
                    onPressed: () => putBillAside(context, ref),
                  )
                : RoundButton(
                    key: const ValueKey('icon'),
                    icon: Icons.push_pin_outlined,
                    label: 'Put aside',
                    onTap: () => putBillAside(context, ref),
                  ),
          ),
          const SizedBox(width: Gap.m),
          Landing(
            'total',
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: RollingMoney(
                value: _shown.total,
                style: numberStyle(34, color: _shown.isEmpty ? pal.muted : pal.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Beside "12 items" and the total, whose figures are about 20 wide.
  static bool _hasRoomForWords(BuildContext context, double width, Money total) =>
      MediaQuery.textScalerOf(context).scale(66 + 64 + 20.0 * '$total'.length) +
          2 * Gap.l +
          Gap.s +
          Gap.m <=
      width;
}

/// The bill as it grows: a slip of paper with a line for everything on it, and underneath who
/// it is for.
class BillSlip extends ConsumerWidget {
  const BillSlip({super.key});

  void _clear(BuildContext context, WidgetRef ref) {
    final keeper = ref.read(counterBillProvider.notifier);
    final before = ref.read(counterBillProvider);
    keeper.clear();
    Haptics.snap();
    Toast.show(
      context,
      'Bill cleared',
      icon: Icons.delete_outline_rounded,
      action: 'Undo',
      onAction: () => keeper.restore(
        before.copyWith(items: {...before.items, ...ref.read(counterBillProvider).items}),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(billViewProvider);
    final bill = ref.watch(counterBillProvider);
    final lines = view.lines;
    return Unfold(
      child: view.isEmpty
          ? const _Waiting(key: ValueKey('empty'))
          : Column(
              key: const ValueKey('bill'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Landing(
                  billPaper,
                  under: 'total',
                  long: true,
                  child: ReceiptPaper(
                    padding: const EdgeInsets.fromLTRB(0, 6, 0, 16),
                    child: ClipRect(
                      child: LivingList(
                        items: lines,
                        idOf: (l) => l.product.id,
                        gap: 0,
                        builder: (context, l) => Column(
                          children: [
                            if (l != lines.first) const Divider(indent: 18, endIndent: 18),
                            _Line(l),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Gap.m),
                PanelGroup(
                  children: [
                    if (view.needsRx)
                      PanelRow(
                        leading: Swap(
                          child: IconWell(
                            key: ValueKey(bill.rxSeen),
                            bill.rxSeen ? Icons.verified_rounded : Icons.front_hand_rounded,
                            color: bill.rxSeen ? context.pal.goodSoft : context.pal.warnSoft,
                            ink: bill.rxSeen ? context.pal.good : context.pal.warn,
                          ),
                        ),
                        title: bill.rxSeen ? 'Prescription seen' : 'Prescription not seen yet',
                        subtitle: bill.rxSeen && bill.doctor.isNotEmpty ? bill.doctor : null,
                        onTap: () => askForPrescription(context, ref),
                      ),
                    PanelRow(
                      icon: Icons.person_rounded,
                      title: bill.customer.isEmpty ? 'Customer' : bill.customer,
                      subtitle: bill.phone.isNotEmpty
                          ? phoneLabel(bill.phone)
                          : bill.customer.isEmpty
                          ? 'A name for the invoice'
                          : null,
                      onTap: () => askForCustomer(context, ref),
                    ),
                    PanelRow(
                      icon: Icons.delete_outline_rounded,
                      tone: Tone.bad,
                      title: 'Clear the bill',
                      onTap: () => _clear(context, ref),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// The [Landing] of a product on the bill.
String lineOf(String productId) => 'line/$productId';

/// One product on the bill.
class _Line extends ConsumerWidget {
  const _Line(this.line);

  final BillLine line;

  static const _art = 46.0;

  void _remove(BuildContext context, WidgetRef ref) {
    final keeper = ref.read(counterBillProvider.notifier);
    final before = ref.read(counterBillProvider).items;
    final id = line.product.id;
    keeper.setQty(line.product, 0);
    Toast.show(
      context,
      '${line.product.name} removed',
      icon: Icons.delete_outline_rounded,
      action: 'Undo',
      onAction: () => keeper.putBack(id, before),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:product, :qty, :stock) = line;
    final roomy = MediaQuery.textScalerOf(context).scale(16) < 23;
    final stepper = QuantityStepper(
      small: true,
      name: product.name,
      value: qty,
      max: stock,
      onChanged: (q) => q == 0
          ? _remove(context, ref)
          : ref.read(counterBillProvider.notifier).setQty(product, q),
      onFull: () => sayNoMore(context, ref, product),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.name, style: context.text.titleMedium),
        const SizedBox(height: 1),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RollingMoney(
              value: product.price * qty,
              style: numberStyle(17, color: context.pal.ink),
            ),
            if (qty > 1) Text('${product.price} each', style: context.text.bodySmall),
            if (product.needsRx) const RxBadge(height: 18),
          ],
        ),
      ],
    );
    return SwipeAway(
      label: 'Remove ${product.name}',
      onAway: () => _remove(context, ref),
      child: _Glow(
        trigger: qty,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          child: Column(
            children: [
              if (roomy)
                Row(
                  children: [
                    Landing(
                      lineOf(product.id),
                      under: 'total',
                      bounces: true,
                      child: MedicineArt.product(product, size: _art),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: words),
                    const SizedBox(width: 8),
                    stepper,
                  ],
                )
              else ...[
                SizedBox(width: double.infinity, child: words),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: stepper),
              ],
              Unfold(child: qty <= stock ? null : _TooMany(line, key: const ValueKey('short'))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Somebody else took some of them while the bill was open.
class _TooMany extends ConsumerWidget {
  const _TooMany(this.line, {super.key});

  final BillLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, left = line.stock;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.small),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  left == 0 ? 'Just sold out' : 'Only $left left now',
                  style: context.text.labelMedium!.copyWith(color: pal.warn),
                ),
              ),
              Pressable(
                onTap: () => ref.read(counterBillProvider.notifier).setQty(line.product, left),
                shape: const StadiumBorder(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                  child: Text(
                    left == 0 ? 'Remove' : 'Make it $left',
                    style: context.text.labelMedium!.copyWith(
                      color: pal.ink,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lights up behind a line whose count has just changed, so that the eye finds it after a scan.
class _Glow extends StatefulWidget {
  const _Glow({required this.trigger, required this.child});

  final Object trigger;
  final Widget child;

  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> with SingleTickerProviderStateMixin {
  late final _light = AnimationController(vsync: this, duration: Motion.scene);

  @override
  void didUpdateWidget(_Glow old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) _light.reverse(from: 1);
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBoxTransition(
    decoration: _light
        .drive(CurveTween(curve: Curves.easeIn))
        .drive(
          DecorationTween(
            begin: BoxDecoration(color: context.pal.soft.withValues(alpha: 0)),
            end: BoxDecoration(color: context.pal.soft.withValues(alpha: 0.75)),
          ),
        ),
    child: widget.child,
  );
}

/// Nothing on the bill: says how to begin, and keeps the last sale at hand.
class _Waiting extends ConsumerWidget {
  const _Waiting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastSaleProvider);
    final now = ref.watch(clockProvider)();
    final going = ref.watch(billViewProvider.select((v) => !v.isEmpty));
    return AnimatedOpacity(
      // The first line comes where this was, so it leaves at once.
      opacity: going ? 0 : 1,
      duration: Motion.tap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: Spot(SpotKind.basket, size: 92)),
          const SizedBox(height: Gap.s),
          Text(
            'Tap a product, search for one or scan its barcode.',
            textAlign: TextAlign.center,
            style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
          ),
          if (last != null) ...[
            const SizedBox(height: Gap.l),
            PanelGroup(
              children: [
                PanelRow(
                  icon: Icons.receipt_long_rounded,
                  title: 'Last sale',
                  subtitle: dayTimeLabel(last.createdAt, now),
                  value: '${last.bill.total}',
                  onTap: () => context.push<void>(Paths.shopOrder(last.id)).ignore(),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
