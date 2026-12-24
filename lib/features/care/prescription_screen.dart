import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import 'doses.dart';
import 'new_prescription_screen.dart';
import 'reminder_edit_screen.dart';
import 'widgets/basket_button.dart';
import 'widgets/care_row.dart';
import 'widgets/form_parts.dart';
import 'widgets/removals.dart';
import 'widgets/rx_story.dart';
import 'widgets/ticking.dart';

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
    return Ticking<DateTime>(read: minuteOf, builder: (context, now) => _Paper(rx, now));
  }
}

class _Paper extends ConsumerWidget {
  const _Paper(this.rx, this.now);

  final Prescription rx;
  final DateTime now;

  /// What the pharmacist put together and the shop still sells.
  List<PricedItem> _suggested(WidgetRef ref) => [
    if (rx.status == RxStatus.approved)
      for (final i in rx.suggested)
        if (ref.row(Col.products, i.productId) case final p? when p.active)
          (product: p, qty: i.qty),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _suggested(ref), pal = context.pal;
    final longest = CareRow.longestWord(items.map((i) => i.product.name));
    final usable = rx.usableOn(now);
    // The shop has to keep what it handed medicines out on.
    final order = ref
        .watch(ordersProvider)
        .where((o) => o.prescriptionId == rx.id && !o.status.isFailed)
        .firstOrNull;
    return AppPage(
      title: rx.patientName,
      subtitle: rx.doctorName.isEmpty ? 'Prescription' : 'From ${rx.doctorName}',
      actions: const [BasketButton()],
      bottom: _action(context, ref, items),
      gap: 0,
      children: [
        _Pages(rx.photos),
        const SizedBox(height: Gap.xl),
        Panel(child: RxStory(rx, now: now)),
        if (rx.reviewNote.isNotEmpty) ...[
          const SizedBox(height: Gap.m),
          _Said(rx.reviewNote, by: rx.reviewedBy, bad: rx.status == RxStatus.rejected),
        ],
        if (rx.status == RxStatus.pending)
          Padding(
            padding: const EdgeInsets.only(top: Gap.m),
            child: Text(
              'You can order on it already. The pharmacist checks it before anything is packed.',
              style: context.text.bodySmall,
            ),
          ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: Gap.xl),
          const SectionTitle('Your medicines'),
          const SizedBox(height: Gap.m),
          PanelGroup(
            children: [
              for (final i in items)
                _Suggestion(i, enabled: usable, alike: longest, key: ValueKey(i.product.id)),
            ],
          ),
          const SizedBox(height: Gap.m),
          PanelGroup(
            children: [
              PanelRow(
                icon: Icons.alarm_add_rounded,
                title: 'Set reminders for these',
                subtitle: 'One after another, each with its own times.',
                onTap: () => _remind(context, ref, items).ignore(),
              ),
            ],
          ),
        ],
        if (rx.note.isNotEmpty) ...[
          const SizedBox(height: Gap.xl),
          const SectionTitle('What you wrote'),
          const SizedBox(height: Gap.s),
          Text(rx.note, style: context.text.bodyMedium!.copyWith(color: pal.muted)),
        ],
        const SizedBox(height: Gap.xl),
        if (order != null)
          Text(
            'The pharmacy keeps this prescription, because ${order.number} was ordered on it.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          )
        else
          CapsuleButton(
            label: 'Delete prescription',
            icon: Icons.delete_outline_rounded,
            tone: ButtonTone.danger,
            onPressed: () => _delete(context, ref),
          ),
      ],
    );
  }

  /// The one thing to do next. While the pharmacist is reading there is nothing.
  Widget? _action(BuildContext context, WidgetRef ref, List<PricedItem> items) {
    if (rx.status == RxStatus.pending) return null;
    if (!rx.usableOn(now)) {
      return CapsuleButton(
        label: rx.status == RxStatus.rejected ? 'Send a new photo' : 'Add a new prescription',
        icon: Icons.add_a_photo_outlined,
        onPressed: () => addPrescription(context, like: rx),
      );
    }
    if (items.isEmpty) {
      return CapsuleButton(
        label: 'Find the medicines',
        icon: Icons.search_rounded,
        onPressed: () {
          _orderOn(ref);
          context.push<void>(Paths.search).ignore();
        },
      );
    }
    final basket = ref.watch(cartProvider);
    final ready = items.every((i) => (basket.items[i.product.id] ?? 0) >= i.qty);
    final total = items.fold(Money.zero, (sum, i) => sum + i.product.price * i.qty);
    return Swap(
      child: ready
          ? CapsuleButton(
              key: const ValueKey('go'),
              label: 'Go to your basket',
              icon: Icons.shopping_basket_outlined,
              onPressed: () => context.push<void>(Paths.cart).ignore(),
            )
          : Builder(
              key: const ValueKey('add'),
              builder: (context) => CapsuleButton(
                label: 'Add all to basket',
                // Large letters leave no room for both.
                trailing: MediaQuery.textScalerOf(context).scale(10) > 14 ? null : '$total',
                onPressed: () {
                  _orderOn(ref);
                  fillBasket(context, ref, [
                    for (final i in items) CartItem(productId: i.product.id, qty: i.qty),
                  ]).ignore();
                },
              ),
            ),
    );
  }

  /// Checkout then knows which prescription these medicines are on.
  void _orderOn(WidgetRef ref) =>
      ref.read(cartProvider.notifier).change((c) => c.copyWith(prescriptionId: () => rx.id));

  /// Opens the page for a new reminder once for every medicine, until somebody has enough.
  Future<void> _remind(BuildContext context, WidgetRef ref, List<PricedItem> items) async {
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
      if (!context.mounted || how == null) break;
      if (how == ReminderMade.saved) made++;
    }
    if (made > 1 && context.mounted) {
      Toast.show(context, '${count(made, 'reminder')} set', tone: Tone.good);
    }
  }

  void _delete(BuildContext context, WidgetRef ref) {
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
  const _Pages(this.photos);

  final List<String> photos;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    final height = (MediaQuery.sizeOf(context).height * 0.32).clamp(190.0, 340.0);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = height * 3 / 4, all = photos.length * (width + Gap.m) - Gap.m;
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
                        child: StoredPhoto(photo, height: height, width: width, radius: Corner.m),
                      ),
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
