import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import '../common/form_parts.dart';
import '../common/removals.dart';
import '../common/rx_stamp.dart';
import 'new_prescription_screen.dart';
import 'reminder_edit_screen.dart';
import 'widgets/basket_button.dart';
import 'widgets/care_row.dart';
import 'widgets/rx_look.dart';
import 'widgets/rx_story.dart';

/// One prescription: its pages, what the pharmacist said, and the basket that came of it.
class PrescriptionScreen extends ConsumerWidget {
  const PrescriptionScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = ref.watch(papersProvider).where((rx) => rx.id == id).firstOrNull;
    if (rx == null) {
      return GonePage(
        title: 'Prescription',
        what: 'This prescription',
        back: 'See your prescriptions',
        onBack: () => context.canPop() ? context.pop() : context.go(Paths.customerPrescriptions),
      );
    }
    // "2 hours ago" and the last day of a prescription change while the page is open.
    return EveryMinute<DateTime>(read: minuteOf, builder: (context, now) => _Paper(rx, now));
  }
}

class _Paper extends ConsumerStatefulWidget {
  const _Paper(this.rx, this.now);

  final Prescription rx;
  final DateTime now;

  @override
  ConsumerState<_Paper> createState() => _PaperState();
}

class _PaperState extends ConsumerState<_Paper> with SingleTickerProviderStateMixin {
  /// How far the story is told: 1 while the pharmacist is reading, 2 with the answer.
  late final _story = AnimationController.unbounded(vsync: this, value: _end)..addListener(_tell);

  /// An answer that comes in while somebody looks is told by the story first. What follows from
  /// it waits until then, and arrives piece by piece.
  bool _told = true, _live = false;

  Prescription get rx => widget.rx;
  DateTime get now => widget.now;

  double get _end => rx.status == RxStatus.pending ? 1 : 2;

  static final _flow = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 900),
    bounce: 0,
  );

  @override
  void didUpdateWidget(_Paper old) {
    super.didUpdateWidget(old);
    if (old.rx.status == rx.status) return;
    if (Motion.reduced(context)) {
      _story.value = _end;
      _feel();
    } else {
      _told = false;
      _story.animateWith(SpringSimulation(_flow, _story.value, _end, 0, snapToEnd: true));
    }
  }

  void _tell() {
    if (_told || !RxStory.answered(_story.value)) return;
    // The stamp is felt when it lands on the paper.
    if (rx.photos.isEmpty) _feel();
    setState(() => _told = _live = true);
  }

  void _feel() => rx.status == RxStatus.rejected ? Haptics.error() : Haptics.success();

  @override
  void dispose() {
    _story.dispose();
    super.dispose();
  }

  Widget _arriving(int index, Widget child) =>
      _live ? Arrive(key: child.key, index: index, child: child) : child;

  /// What the pharmacist put together and the shop still sells.
  List<PricedItem> get _suggested => [
    if (rx.status == RxStatus.approved)
      for (final i in rx.suggested)
        if (ref.row(Col.products, i.productId) case final p? when p.active)
          (product: p, qty: i.qty),
  ];

  @override
  Widget build(BuildContext context) {
    final answered = _told && rx.status != RxStatus.pending;
    final items = answered ? _suggested : const <PricedItem>[];
    final orders = [
      ...ref.watch(ordersProvider).where((o) => o.prescriptionId == rx.id && !o.status.isFailed),
    ];
    // What cannot go on before this one is accepted, or another one.
    final held = rx.status == RxStatus.approved
        ? const <Order>[]
        : [...orders.where((o) => o.status == OrderStatus.placed)];
    return AppPage(
      title: rx.patientName,
      subtitle: rx.doctorName.isEmpty ? 'Prescription' : 'From ${rx.doctorName}',
      actions: const [BasketButton()],
      bottom: _action(items, answered: answered),
      gap: 0,
      children: [
        _Pages(
          rx.photos,
          stamp: !answered || rx.isOver(now)
              ? null
              : RxStamp(
                  approved: rx.status == RxStatus.approved,
                  width: RxStamp.kept,
                  still: !_live,
                ),
        ),
        const SizedBox(height: Gap.xl),
        Panel(
          child: RxStory(
            rx,
            line: _story,
            now: now,
            orders: [for (final o in held) o.number],
            soon: checkedWhen(ref.watch(shopProvider), now),
          ),
        ),
        Unfold(
          child: Column(
            key: ValueKey(answered),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: answered
                ? _answer(items)
                : [
                    const SizedBox(height: Gap.m),
                    Text(
                      'You can order on it already. The pharmacist checks it before anything is '
                      'packed.',
                      style: context.text.bodySmall,
                    ),
                  ],
          ),
        ),
        if (rx.note.isNotEmpty) ...[
          const SizedBox(height: Gap.xl),
          const SectionTitle('What you wrote'),
          const SizedBox(height: Gap.s),
          Text(rx.note, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
        ],
        const SizedBox(height: Gap.xl),
        // The shop has to keep what it handed medicines out on.
        if (orders.firstOrNull case final order?)
          Text(
            rx.status == RxStatus.rejected && held.isNotEmpty
                ? 'You can delete this one after you have sent a new photo.'
                : 'The pharmacy keeps this prescription, because ${order.number} was ordered on it.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          )
        else
          RemoveRow('Delete prescription', onTap: _delete),
      ],
    );
  }

  /// What the pharmacist wrote, and the medicines that can be ordered now.
  List<Widget> _answer(List<PricedItem> items) {
    final longest = CareRow.longestWord(items.map((i) => i.product.name));
    final usable = rx.usableOn(now);
    return [
      if (rx.reviewNote.isNotEmpty) ...[
        const SizedBox(height: Gap.m),
        _Said(rx.reviewNote, by: rx.reviewedBy, bad: rx.status == RxStatus.rejected),
      ],
      if (items.isNotEmpty) ...[
        const SizedBox(height: Gap.xl),
        const SectionTitle('Your medicines'),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            for (final (n, i) in items.indexed)
              _arriving(
                n + 2,
                _Suggestion(i, enabled: usable, alike: longest, key: ValueKey(i.product.id)),
              ),
          ],
        ),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.alarm_add_rounded,
              title: 'Set reminders for these',
              subtitle: 'One after another, each with its own times.',
              onTap: () => _remind(items).ignore(),
            ),
          ],
        ),
      ],
    ];
  }

  /// The one thing to do next. It is the same button all the time, also when the answer comes in
  /// while somebody looks. Until then there is no need for anything, so it is a quiet one.
  Widget _action(List<PricedItem> items, {required bool answered}) => Builder(
    builder: (button) {
      if (answered && !rx.usableOn(now)) {
        return CapsuleButton(
          step: 'again',
          label: rx.status == RxStatus.rejected ? 'Send a new photo' : 'Add a new prescription',
          icon: Icons.add_a_photo_outlined,
          onPressed: () => addPrescription(context, instead: rx),
        );
      }
      if (items.isEmpty) {
        return CapsuleButton(
          step: 'find',
          label: 'Add its medicines',
          icon: Icons.search_rounded,
          tone: answered ? ButtonTone.primary : ButtonTone.soft,
          onPressed: () {
            _orderOn();
            context.push<void>(Paths.search).ignore();
          },
        );
      }
      final basket = ref.watch(cartProvider);
      if (items.every((i) => (basket.items[i.product.id] ?? 0) >= i.qty)) {
        return CapsuleButton(
          step: 'go',
          label: 'Go to your basket',
          icon: Icons.shopping_basket_outlined,
          onPressed: () => context.push<void>(Paths.cart).ignore(),
        );
      }
      return CapsuleButton(
        step: 'fill',
        label: 'Add all to basket',
        trailing: '${items.fold(Money.zero, (sum, i) => sum + i.product.price * i.qty)}',
        onPressed: () {
          _orderOn();
          fillBasket(button, ref, [
            for (final i in items) CartItem(productId: i.product.id, qty: i.qty),
          ]).ignore();
        },
      );
    },
  );

  /// Checkout then knows which prescription these medicines are on.
  void _orderOn() =>
      ref.read(cartProvider.notifier).change((c) => c.copyWith(prescriptionId: () => rx.id));

  /// Opens the page for a new reminder once for every medicine, until somebody has enough.
  Future<void> _remind(List<PricedItem> items) async {
    final me = ref.read(meProvider);
    final who = me == null
        ? null
        : everyoneAt(me)
              .where((p) => p.name.toLowerCase() == rx.patientName.trim().toLowerCase())
              .firstOrNull;
    final set = {
      for (final r in ref.read(remindersProvider))
        if (r.patientId == (who?.id ?? '')) r.productId,
    };
    final open = [...items.where((i) => !set.contains(i.product.id))];
    if (open.isEmpty) {
      Toast.show(context, 'All of these have a reminder already.', tone: Tone.good);
      return;
    }
    var made = 0;
    for (final (n, i) in open.indexed) {
      final how = await context.push<ReminderMade>(
        Paths.newReminder,
        extra: ReminderStart(
          productId: i.product.id,
          patientId: who?.id ?? '',
          step: open.length == 1 ? '' : '${n + 1} of ${open.length}',
        ).extra,
      );
      if (!mounted || how == null) break;
      if (how == ReminderMade.saved) made++;
    }
    if (made > 1 && mounted) {
      Toast.show(context, '${count(made, 'reminder')} set', tone: Tone.good);
    }
  }

  void _delete() {
    final api = ref.read(apiProvider);
    deleteWithUndo(
      context,
      ref,
      id: rx.id,
      said: 'Prescription deleted',
      delete: () => api.deletePrescription(rx.id),
    );
    context.canPop() ? context.pop() : context.go(Paths.customerPrescriptions);
  }
}

/// The photos, large enough to recognise. Tap one to read it.
class _Pages extends StatelessWidget {
  const _Pages(this.photos, {required this.stamp});

  final List<String> photos;

  /// Lies half on the first page and half beside it, so that nothing written there is covered.
  final RxStamp? stamp;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    // Large letters below it need the room more than something that is only to be recognised.
    final share = context.roomy ? 0.32 : 0.22;
    final height = (MediaQuery.sizeOf(context).height * share).clamp(150.0, 340.0);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = height * 3 / 4, all = photos.length * (width + Gap.m) - Gap.m;
          final beside = math.max(0, box.maxWidth - all) / 2 + Gap.page - Gap.s;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth),
              child: Row(
                mainAxisAlignment: all < box.maxWidth
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                spacing: Gap.m,
                children: [
                  for (final (i, photo) in photos.indexed)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Pressable(
                          onTap: () => PhotoViewer.open(context, photos, i).ignore(),
                          label: photos.length == 1
                              ? 'Photo of the prescription'
                              : 'Page ${i + 1} of ${photos.length}',
                          hint: 'Opens it large',
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: Corner.medium,
                              boxShadow: [
                                BoxShadow(
                                  color: context.pal.shadow.withValues(alpha: 0.18),
                                  blurRadius: 24,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            child: StoredPhoto(
                              photo,
                              height: height,
                              width: width,
                              radius: Corner.m,
                            ),
                          ),
                        ),
                        if (i == 0 && stamp != null)
                          Positioned(
                            left: -math.min(RxStamp.kept / 2, beside),
                            bottom: height * 0.12,
                            // The steps below say it as well.
                            child: IgnorePointer(child: ExcludeSemantics(child: stamp)),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The pharmacist's own words.
class _Said extends StatelessWidget {
  const _Said(this.words, {required this.by, required this.bad});

  final String words;
  final String? by;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, by = this.by;
    final ink = bad ? pal.bad : pal.onSoft;
    return Panel(
      color: bad ? pal.badSoft : pal.soft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Icon(Icons.format_quote_rounded, color: ink, size: 26),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(words, style: context.text.bodyLarge!.copyWith(color: ink)),
                if (by != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '$by, pharmacist',
                      style: context.text.labelMedium!.copyWith(color: ink),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Suggestion extends ConsumerWidget {
  const _Suggestion(this.item, {super.key, required this.enabled, required this.alike});

  final PricedItem item;
  final bool enabled;
  final String alike;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = item.product, cart = ref.read(cartProvider.notifier);
    final qty = ref.watch(cartProvider.select((c) => c.items[p.id] ?? 0));
    return CareRow(
      picture: MedicineArt.product(p, size: 48),
      alike: alike,
      title: p.name,
      subtitle: '${item.qty} × ${p.pack}\n${p.price} each',
      onTap: () => context.push<void>(Paths.product(p.id)).ignore(),
      room: 104,
      control: !enabled || qty == 0
          ? null
          : QuantityStepper(
              small: true,
              name: p.name,
              value: qty,
              max: cart.mostOf(p),
              onChanged: (qty) => cart.setQty(p, qty),
              onFull: () => Toast.show(context, cart.whyNoMore(p), tone: Tone.warn),
            ),
    );
  }
}
