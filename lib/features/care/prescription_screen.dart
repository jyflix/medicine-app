import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import '../common/form_parts.dart';
import '../common/on_paper.dart';
import '../common/order_choice.dart';
import '../common/removals.dart';
import '../common/rx_stamp.dart';
import 'new_prescription_screen.dart';
import 'reminder_edit_screen.dart';
import 'widgets/basket_button.dart';
import 'widgets/rx_look.dart';
import 'widgets/rx_medicines.dart';
import 'widgets/rx_pages.dart';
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

  @override
  Widget build(BuildContext context) {
    final answered = _told && rx.status != RxStatus.pending;
    final medicines = answered ? ref.watch(rxMedicinesProvider(rx.id)) : const RxMedicines();
    final orders = [
      ...ref.watch(ordersProvider).where((o) => o.prescriptionId == rx.id && !o.status.isFailed),
    ];
    // What cannot go on before this one is accepted, or another one.
    final held = rx.status == RxStatus.approved
        ? const <Order>[]
        : [...orders.where((o) => o.status == OrderStatus.placed)];
    final open = ref.watch(toRemindProvider((rxId: rx.id, who: _who(ref.watch(meProvider)))));
    // When the medicines have just been ordered, taking them comes next. A month later it is
    // ordering them again.
    final starts = orders.any((o) => daysBetween(o.timeOf(o.status) ?? o.updatedAt, now) < 7)
        ? open.written.length
        : 0;
    return AppPage(
      title: rx.patientName,
      subtitle: rx.doctorName.isEmpty ? 'Prescription' : 'From ${rx.doctorName}',
      actions: const [BasketButton()],
      bottom: _action(medicines.basket, answered: answered, starts: starts),
      gap: 0,
      children: [
        RxPages(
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
        // The stamp and the steps tell the answer when it comes in here. A toast would only
        // cover them.
        TellsNews(
          (news) =>
              news.kind == NoticeKind.prescription &&
              (news.route == Paths.customerPrescription(rx.id) ||
                  orders.any((o) => news.route == Paths.customerOrder(o.id))),
          child: Panel(
            child: RxStory(
              rx,
              line: _story,
              now: now,
              orders: [for (final o in held) o.number],
              soon: checkedWhen(ref.watch(shopProvider), now),
            ),
          ),
        ),
        Unfold(
          child: Column(
            key: ValueKey(answered),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: answered
                ? _answer(medicines, open, starts: starts)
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
        if (orders.isEmpty)
          RemoveRow('Delete prescription', onTap: _delete)
        else ...[
          const SectionTitle('Ordered on it'),
          const SizedBox(height: Gap.m),
          PanelGroup(
            children: [
              for (final o in orders.take(3))
                OrderRow(
                  order: o,
                  now: now,
                  onTap: () => context.push<void>(Paths.customerOrder(o.id)).ignore(),
                ),
            ],
          ),
          const SizedBox(height: Gap.s),
          Text(
            rx.status == RxStatus.rejected && held.isNotEmpty
                ? 'You can delete this one after you have sent a new photo.'
                : 'The pharmacy has to keep this prescription.',
            style: context.text.bodySmall,
          ),
        ],
      ],
    );
  }

  /// What the pharmacist wrote, and the medicines that can be ordered now. With [starts] the
  /// button at the end of the page starts that many reminders.
  List<Widget> _answer(RxMedicines medicines, ToRemind open, {required int starts}) {
    final (:written, :others) = open;
    final find = ref.watch(findProductProvider);
    return [
      if (rx.reviewNote.isNotEmpty) ...[
        const SizedBox(height: Gap.m),
        _Said(rx.reviewNote, by: rx.reviewedBy, bad: rx.status == RxStatus.rejected),
      ],
      if (!medicines.isEmpty) ...[
        const SizedBox(height: Gap.xl),
        const SectionTitle('Your medicines'),
        const SizedBox(height: Gap.m),
        RxMedicineRows(
          medicines,
          directions: {
            for (final i in medicines.found) i.product.id: ?rx.directionsFor(i.product.id, find),
          },
          canOrder: rx.usableOn(now),
          wrap: (n, row) => _arriving(n + 2, row),
        ),
      ],
      if (others.isNotEmpty || (written.isNotEmpty && starts == 0)) ...[
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            if (written.isNotEmpty && starts == 0) StartRow(rx, written.length),
            if (others.isNotEmpty)
              PanelRow(
                icon: Icons.alarm_add_rounded,
                title: others.length == medicines.found.length
                    ? 'Set reminders for these'
                    : 'Set reminders for the rest',
                subtitle: 'One after another, each with its own times.',
                onTap: () => _remind(others).ignore(),
              ),
          ],
        ),
      ],
    ];
  }

  /// The one thing to do next. It is the same button all the time, also when the answer comes in
  /// while somebody looks. Until then there is no need for anything, so it is a quiet one.
  Widget _action(List<PricedItem> items, {required bool answered, required int starts}) => Builder(
    builder: (button) {
      if (answered && starts > 0) {
        return CapsuleButton(
          step: 'remind',
          label: startWords(starts),
          icon: Icons.alarm_add_rounded,
          onPressed: () => openStart(context, rx),
        );
      }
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

  /// Id of whoever takes these medicines, as far as it is somebody at home.
  String _who(AppUser? me) => whoIs(me, rx.patientName) ?? '';

  /// Opens the page for a new reminder once for every medicine, until somebody has enough.
  Future<void> _remind(List<PricedItem> items) async {
    var made = 0;
    for (final (n, i) in items.indexed) {
      final how = await context.push<ReminderMade>(
        Paths.newReminder,
        extra: ReminderStart(
          productId: i.product.id,
          patientId: _who(ref.read(meProvider)),
          step: items.length == 1 ? '' : '${n + 1} of ${items.length}',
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
