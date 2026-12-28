import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/living_list.dart';
import '../../common/swipe_away.dart';
import '../../staff/cautions.dart';
import '../../staff/order_steps.dart' show firstNameOf;
import '../bill.dart';
import '../regulars.dart';
import '../send_home_screen.dart';
import '../till.dart';
import 'aside_bills.dart';
import 'landing.dart';
import 'regular.dart';
import 'till_sheets.dart';

// The bill as the till shows it: the running total, and the paper with a line for every product. A
// pack that is added falls onto its line first, and only then does the total count it.

/// The packs that are falling onto the bill, and how many have landed. The bill knows at once
/// what is on it, but the total waits for them: first the pack, then the money.
final fallingProvider = NotifierProvider<Falling, ({int packs, int landed})>(Falling.new);

/// Counts the packs in the air. `packs` are still falling, `landed` have come down so far.
final class Falling extends Notifier<({int packs, int landed})> {
  @override
  ({int packs, int landed}) build() => (packs: 0, landed: 0);

  void drop() => state = (packs: state.packs + 1, landed: state.landed);

  void land() {
    Haptics.tick();
    if (ref.mounted) state = (packs: state.packs - 1, landed: state.landed + 1);
  }
}

/// The running total, whose bill it is, and the way to put the whole bill aside.
class BillTotal extends ConsumerStatefulWidget {
  const BillTotal({super.key});

  @override
  ConsumerState<BillTotal> createState() => _BillTotalState();
}

class _BillTotalState extends ConsumerState<BillTotal> {
  /// The bill that the total is of. It stays behind the real one while a pack is falling.
  late BillView _shown = ref.read(billViewProvider);

  /// How many packs had landed when this was built last.
  int _landed = 0;

  /// The regular whose face is up here. It is still needed while it leaves.
  Widget? _face;
  static const _faceSize = 38.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final view = ref.watch(billViewProvider), falling = ref.watch(fallingProvider);
    if (falling.packs == 0 || falling.landed != _landed) _shown = view;
    _landed = falling.landed;
    final (id, name) = ref.watch(counterBillProvider.select((b) => (b.customerId, b.customer)));
    if (id.isNotEmpty) {
      _face = Padding(
        key: ValueKey(id),
        padding: const EdgeInsets.only(right: 10),
        child: Landing(
          customerFace,
          child: ExcludeSemantics(
            child: Avatar(name: name, tint: tintOf(id), size: _faceSize),
          ),
        ),
      );
    }
    final title = id.isEmpty ? 'Bill' : firstNameOf(name);
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Springy(
            target: id.isEmpty ? 0 : 1,
            builder: (context, t, face) => Align(
              alignment: Alignment.centerLeft,
              widthFactor: t.clamp(0, 1),
              child: Transform.scale(
                scale: t.clamp(0, 1.2),
                child: Opacity(opacity: t.clamp(0, 1), child: face),
              ),
            ),
            child: _face ?? const SizedBox(),
          ),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Swap(
                    alignment: Alignment.centerLeft,
                    waits: true,
                    child: Text(
                      title,
                      key: ValueKey(title),
                      semanticsLabel: id.isEmpty ? null : 'Bill for $title',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleLarge,
                    ),
                  ),
                  Text(
                    _shown.isEmpty ? 'Nothing on it yet' : packs(_shown.units),
                    maxLines: context.roomy ? 1 : null,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          // Large letters need the room, so then it is a row under the bill.
          if (context.roomy) ...[
            const SizedBox(width: Gap.s),
            Swap(
              child: view.isEmpty
                  ? const SizedBox()
                  : KeyedSubtree(
                      key: const ValueKey('aside'),
                      child: id.isEmpty && _hasRoomForWords(context, box.maxWidth, view.total)
                          ? CapsuleButton(
                              label: 'Put aside',
                              tone: ButtonTone.soft,
                              small: true,
                              expand: false,
                              onPressed: () => putBillAside(context, ref),
                            )
                          : RoundButton(
                              icon: Icons.push_pin_outlined,
                              label: 'Put aside',
                              onTap: () => putBillAside(context, ref),
                            ),
                    ),
            ),
          ],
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
    final seen = bill.rxSeen && view.missingFor(bill) == null;
    final cautions = ref.watch(billCautionsProvider), allergies = regularAllergies(ref);
    final last = ref.watch(lastSaleProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(
          child: view.isEmpty
              ? const _Waiting(key: ValueKey('empty'))
              : Column(
                  key: const ValueKey('bill'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Unfold(
                      child: cautions.isEmpty
                          ? null
                          : Padding(
                              key: const ValueKey('cautions'),
                              padding: const EdgeInsets.only(bottom: Gap.m),
                              child: CautionList(cautions: cautions),
                            ),
                    ),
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
                            builder: (context, l) =>
                                Column(children: [if (l != lines.first) const _Rule(), _Line(l)]),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Gap.m),
                  ],
                ),
        ),
        // One group for the empty bill and the full one, so that whoever it is for stays put.
        PanelGroup(
          children: [
            Column(
              children: [
                Unfold(
                  child: !view.needsRx
                      ? null
                      : Column(
                          key: const ValueKey('rx'),
                          children: [
                            PanelRow(
                              leading: Swap(
                                child: IconWell(
                                  key: ValueKey(seen),
                                  seen ? Icons.verified_rounded : Icons.front_hand_rounded,
                                  color: seen ? context.pal.goodSoft : context.pal.warnSoft,
                                  ink: seen ? context.pal.good : context.pal.warn,
                                ),
                              ),
                              title: bill.rxSeen
                                  ? 'Prescription seen'
                                  : 'Prescription not seen yet',
                              subtitle: bill.rxSeen
                                  ? view.missingFor(bill) ?? _paper(ref, bill)
                                  : null,
                              onTap: () => askForPrescription(context, ref),
                            ),
                            const _Rule(),
                          ],
                        ),
                ),
                const CustomerRow(),
                Unfold(
                  child: allergies.isEmpty
                      ? null
                      : Column(
                          key: const ValueKey('allergies'),
                          children: [const _Rule(), _Allergies(allergies)],
                        ),
                ),
                Unfold(
                  child: !view.isEmpty || last == null
                      ? null
                      : Column(
                          key: const ValueKey('last'),
                          children: [const _Rule(), _LastSale(last)],
                        ),
                ),
                Unfold(
                  child: view.isEmpty
                      ? null
                      : Column(
                          key: const ValueKey('ways'),
                          children: [
                            const _Rule(),
                            PanelRow(
                              icon: Icons.two_wheeler_rounded,
                              title: 'Send it home',
                              subtitle: 'Also for somebody on the phone',
                              onTap: () => openSendHome(context),
                            ),
                            const _Rule(),
                            if (!context.roomy) ...[
                              PanelRow(
                                icon: Icons.push_pin_outlined,
                                title: 'Put aside',
                                onTap: () => putBillAside(context, ref),
                              ),
                              const _Rule(),
                            ],
                            PanelRow(
                              icon: Icons.delete_outline_rounded,
                              tone: Tone.bad,
                              title: 'Clear the bill',
                              onTap: () => _clear(context, ref),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// The line between two rows, on the paper and in the group below it.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const Divider(indent: 18, endIndent: 18);
}

/// The sale before this bill, for whoever comes back with a question about it.
class _LastSale extends ConsumerWidget {
  const _LastSale(this.sale);

  final Order sale;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelRow(
    icon: Icons.receipt_long_rounded,
    title: 'Last sale',
    subtitle: dayTimeLabel(sale.createdAt, ref.watch(clockProvider)()),
    value: '${sale.bill.total}',
    onTap: () => context.push<void>(Paths.shopOrder(sale.id)).ignore(),
  );
}

/// Who wrote the prescription on [bill], and for whom in the family of a regular.
String? _paper(WidgetRef ref, CounterBill bill) {
  final family = ref.watch(billCustomerProvider)?.patients ?? const [];
  final patient = family.where((p) => p.id == bill.patientId).firstOrNull;
  final words = [
    if (bill.doctor.isNotEmpty) bill.doctor,
    if (patient != null) 'for ${firstNameOf(patient.name)}',
  ].join(', ');
  return words.isEmpty ? null : '${words[0].toUpperCase()}${words.substring(1)}';
}

/// The allergies on record in the family of the regular, for a look before anything is handed
/// over.
class _Allergies extends StatelessWidget {
  const _Allergies(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.health_and_safety_outlined,
    title: 'Allergies in this family',
    subtitle: words,
  );
}

/// The [Landing] of a product on the bill.
String lineOf(String productId) => 'line/$productId';

/// One product on the bill.
class _Line extends ConsumerWidget {
  const _Line(this.line);

  final BillLine line;

  void _remove(BuildContext context, WidgetRef ref) {
    final keeper = ref.read(counterBillProvider.notifier);
    final before = ref.read(counterBillProvider);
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
    // On the narrowest phones the name needs the place of the picture.
    final pictured = MediaQuery.sizeOf(context).width >= 350;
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
        // Two makers of the same thing can only be told apart by the maker.
        if (ref.watch(sharedNamesProvider.select((names) => names.contains(product.name))))
          Text(product.maker, style: context.text.bodySmall),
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
            if (product.schedule.namesDoctor)
              Text(product.schedule.label, style: context.text.bodySmall),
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
              if (context.roomy)
                Row(
                  children: [
                    if (pictured) ...[
                      Landing(
                        lineOf(product.id),
                        under: 'total',
                        bounces: true,
                        child: MedicineArt.product(product, size: 46),
                      ),
                      const SizedBox(width: 12),
                    ],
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
          const SizedBox(height: Gap.l),
        ],
      ),
    );
  }
}
