import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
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
import 'line_words.dart';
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

/// The amount that the page shows: that of the bill as far as its packs have come down.
final shownTotalProvider = NotifierProvider<ShownTotal, Money>(ShownTotal.new);

/// Stays behind the real total while a pack is falling, and catches up with every one that lands.
final class ShownTotal extends Notifier<Money> {
  int _landed = 0;

  @override
  Money build() {
    final total = ref.watch(billViewProvider.select((v) => v.total));
    final (:packs, :landed) = ref.watch(fallingProvider);
    final hasLanded = landed != _landed;
    _landed = landed;
    return packs == 0 || hasLanded ? total : stateOrNull ?? total;
  }
}

/// The running total, whose bill it is, and the way to put the whole bill on hold.
class BillTotal extends ConsumerStatefulWidget {
  const BillTotal({super.key});

  @override
  ConsumerState<BillTotal> createState() => _BillTotalState();
}

class _BillTotalState extends ConsumerState<BillTotal> {
  /// The regular whose face is up here. It is still needed while it leaves.
  Widget? _face;
  static const _faceSize = 38.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, total = ref.watch(shownTotalProvider);
    final hasItems = ref.watch(billViewProvider.select((v) => !v.isEmpty));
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
    final holdHasWords = id.isEmpty && context.roomy;
    return LayoutBuilder(
      builder: (context, box) => ConstrainedBox(
        // As high as the button in it, so that nothing below moves when that appears.
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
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
              child: Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Swap(
                        alignment: Alignment.centerLeft,
                        waits: true,
                        child: Text(
                          title,
                          key: ValueKey(title),
                          semanticsLabel: id.isEmpty ? null : 'Bill for $title',
                          style: context.text.titleLarge,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  Swap(
                    child: hasItems
                        ? _HoldButton(key: ValueKey(holdHasWords), hasWords: holdHasWords)
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.48),
              child: Landing(
                'total',
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RollingMoney(
                    value: total,
                    style: numberStyle(38, color: total.isZero ? pal.muted : pal.ink),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Puts the bill on hold. Beside the name of a customer, or very large letters, there is only
/// room for its sign.
class _HoldButton extends ConsumerWidget {
  const _HoldButton({super.key, required this.hasWords});

  final bool hasWords;

  @override
  Widget build(BuildContext context, WidgetRef ref) => hasWords
      ? CapsuleButton(
          label: 'Hold',
          icon: Icons.pause_rounded,
          tone: ButtonTone.soft,
          small: true,
          expand: false,
          onPressed: () => holdBill(context, ref),
        )
      : RoundButton(
          icon: Icons.pause_rounded,
          label: 'Hold',
          color: context.pal.soft,
          ink: context.pal.onSoft,
          onTap: () => holdBill(context, ref),
        );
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
    final view = ref.watch(billViewProvider), lines = view.lines;
    final cautions = ref.watch(billCautionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(
          child: view.isEmpty
              ? const _Empty(key: ValueKey('empty'))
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
                        padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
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
                    const SizedBox(height: Gap.l),
                  ],
                ),
        ),
        const _Options(),
        Unfold(
          child: view.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('clear'),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: Center(
                    child: CapsuleButton(
                      label: 'Clear bill',
                      icon: Icons.delete_outline_rounded,
                      tone: ButtonTone.danger,
                      small: true,
                      expand: false,
                      onPressed: () => _clear(context, ref),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// What else belongs to a sale: the prescription, the customer, and the way to their door. One
/// group for the empty bill and the full one, so that the customer stays put.
class _Options extends ConsumerWidget {
  const _Options();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:isEmpty, :needsRx) = ref.watch(
      billViewProvider.select((v) => (isEmpty: v.isEmpty, needsRx: v.needsRx)),
    );
    final allergies = regularAllergies(ref), last = ref.watch(lastSaleProvider);
    return PanelGroup(
      children: [
        Column(
          children: [
            Unfold(
              child: needsRx
                  ? const Column(key: ValueKey('rx'), children: [_RxRow(), _Rule()])
                  : null,
            ),
            const CustomerRow(),
            Unfold(
              child: allergies.isEmpty
                  ? null
                  : Column(
                      key: const ValueKey('allergies'),
                      children: [
                        const _Rule(),
                        PanelRow(
                          icon: Icons.health_and_safety_outlined,
                          title: 'Family allergies',
                          subtitle: allergies,
                        ),
                      ],
                    ),
            ),
            Unfold(
              child: !isEmpty || last == null
                  ? null
                  : Column(key: const ValueKey('last'), children: [const _Rule(), _LastSale(last)]),
            ),
            Unfold(
              child: isEmpty
                  ? null
                  : Column(
                      key: const ValueKey('home'),
                      children: [
                        const _Rule(),
                        PanelRow(
                          icon: Icons.two_wheeler_rounded,
                          title: 'Home delivery',
                          onTap: () => openSendHome(context),
                        ),
                      ],
                    ),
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

/// Whether somebody has looked at the prescription for this bill, and what it says.
class _RxRow extends ConsumerWidget {
  const _RxRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, bill = ref.watch(counterBillProvider);
    final isComplete = ref.watch(billViewProvider).missingFor(bill) == null;
    final done = bill.rxSeen && isComplete;
    return PanelRow(
      leading: Swap(
        child: IconWell(
          key: ValueKey(done),
          done ? Icons.verified_rounded : Icons.receipt_long_rounded,
          color: done ? pal.goodSoft : pal.warnSoft,
          ink: done ? pal.good : pal.warn,
        ),
      ),
      title: 'Prescription',
      subtitle: !bill.rxSeen
          ? null
          : isComplete
          ? _paper(ref, bill)
          : 'Doctor or patient missing',
      trailing: done ? const Tag('Checked', tone: Tone.good) : const Tag('Needed', tone: Tone.warn),
      onTap: () => askForPrescription(context, ref),
    );
  }

  /// Who wrote it, and for whom in the family of a regular.
  static String? _paper(WidgetRef ref, CounterBill bill) {
    final family = ref.watch(billCustomerProvider)?.patients ?? const [];
    final patient = family.where((p) => p.id == bill.patientId).firstOrNull;
    final words = [
      if (bill.doctor.isNotEmpty) bill.doctor,
      if (patient != null) 'for ${firstNameOf(patient.name)}',
    ].join(', ');
    return words.isEmpty ? null : '${words[0].toUpperCase()}${words.substring(1)}';
  }
}

/// The sale before this bill, for whoever comes back with a question about it.
class _LastSale extends StatelessWidget {
  const _LastSale(this.sale);

  final Order sale;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.history_rounded,
    title: 'Last sale',
    value: '${sale.bill.total}',
    onTap: () => context.push<void>(Paths.shopOrder(sale.id)).ignore(),
  );
}

/// The [Landing] of a product on the bill.
String lineOf(String productId) => 'line/$productId';

/// One product on the bill: the name has the whole width, and what is counted stands below it.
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
    return SwipeAway(
      label: 'Remove ${product.name}',
      onAway: () => _remove(context, ref),
      child: _Glow(
        trigger: qty,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Column(
            children: [
              LineWords(
                product,
                qty: qty,
                picture: Landing(
                  lineOf(product.id),
                  under: 'total',
                  bounces: true,
                  child: MedicineArt.product(product, size: LineWords.pictureSize),
                ),
                end: QuantityStepper(
                  small: true,
                  name: product.name,
                  value: qty,
                  max: stock,
                  onChanged: (q) => q == 0
                      ? _remove(context, ref)
                      : ref.read(counterBillProvider.notifier).setQty(product, q),
                  onFull: () => sayNoMore(context, ref, product),
                ),
              ),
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
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.small),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  left == 0 ? 'Out of stock' : 'Only $left left',
                  style: context.text.labelLarge!.copyWith(color: pal.warn),
                ),
              ),
              const SizedBox(width: Gap.s),
              CapsuleButton(
                label: left == 0 ? 'Remove' : 'Set to $left',
                tone: ButtonTone.light,
                small: true,
                expand: false,
                onPressed: () => ref.read(counterBillProvider.notifier).setQty(line.product, left),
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

/// Nothing on the bill yet.
class _Empty extends ConsumerWidget {
  const _Empty({super.key});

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
          const SizedBox(height: Gap.s),
          const Center(child: Spot(SpotKind.basket, size: 104)),
          const SizedBox(height: Gap.m),
          Text(
            'No items yet',
            textAlign: TextAlign.center,
            style: context.text.titleMedium!.copyWith(color: context.pal.muted),
          ),
          const SizedBox(height: Gap.xl),
        ],
      ),
    );
  }
}
