import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/on_paper.dart';
import '../common/order_parts.dart';
import '../common/rx_stamp.dart';
import '../staff/cautions.dart';
import '../staff/decisions.dart';
import '../staff/large_text.dart';
import '../staff/minute_builder.dart';
import '../staff/order_steps.dart';
import '../staff/prescriptions.dart';
import '../staff/rx_look.dart';
import '../staff/rx_register.dart';
import 'widgets/directions_sheet.dart';
import 'widgets/rx_paper.dart';
import 'widgets/suggested_basket.dart';
import 'widgets/tick_ring.dart';

/// Checks one prescription after another. When an order waits for it, the paper and what was
/// ordered on it are on show together. A decision comes down as a stamp, and the next one that
/// waits slides in.
class RxReviewScreen extends ConsumerStatefulWidget {
  const RxReviewScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<RxReviewScreen> createState() => _RxReviewScreenState();
}

/// What the pharmacist filled in for a paper.
typedef _Draft = ({
  String doctor,
  List<CartItem> items,
  String note,
  bool once,
  int? days,
  Set<String> absent,
  Map<String, Directions> how,
});

class _RxReviewScreenState extends ConsumerState<RxReviewScreen> {
  late String _id = widget.id;

  /// Whether the paper on show slid in after another one. A thumb may still be on its way to the
  /// buttons of the one before.
  bool _followed = false;

  /// How the paper on show was filled in, when it is back because its approval was undone. Null for
  /// any other.
  _Draft? _undone;

  @override
  void didUpdateWidget(RxReviewScreen old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _id = widget.id;
  }

  void _next() {
    final back = cameFromOrder(context);
    final waiting = ref.read(rxWaitingProvider).where((rx) => rx.id != _id);
    if (!back && waiting.isNotEmpty) {
      return setState(() {
        _id = waiting.first.id;
        _followed = true;
        _undone = null;
      });
    }
    // While the last decision can still be undone, the message that offers it stays on show.
    if (!back && ref.read(decisionsProvider).isEmpty) {
      Toast.show(context, 'Every prescription is checked', tone: Tone.good);
    }
    context.canPop() ? context.pop() : context.go(Paths.shopPrescriptions);
  }

  void _bringBack(String id, _Draft draft) {
    // After the last paper the page is closed, and there is nothing to bring this one back to.
    if (!mounted || id == _id) return;
    setState(() {
      _id = id;
      _followed = false;
      _undone = draft;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(roleProvider) == Role.admin) return const RxForShopkeepers();
    final current = ValueKey(_id), side = _undone == null ? 1.04 : -1.04;
    return ColoredBox(
      // Shows between two papers.
      color: context.pal.bg,
      child: AnimatedSwitcher(
        duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
        switchInCurve: Motion.out,
        switchOutCurve: Motion.out.flipped,
        transitionBuilder: (page, animation) => SlideTransition(
          // Like a pile: what is done goes to the left, and comes back from there.
          position: Tween(
            begin: Offset(page.key == current ? side : -side, 0),
            end: Offset.zero,
          ).animate(animation),
          child: page,
        ),
        child: _RxPage(
          key: current,
          id: _id,
          followed: _followed,
          draft: _undone,
          onDone: _next,
          onUndo: _bringBack,
        ),
      ),
    );
  }
}

/// One prescription, with everything the decision needs. When it was decided it only tells
/// how, until somebody wants to change that.
class _RxPage extends ConsumerStatefulWidget {
  const _RxPage({
    super.key,
    required this.id,
    required this.followed,
    required this.draft,
    required this.onDone,
    required this.onUndo,
  });

  final String id;

  /// It came in after another one, so its buttons wake up a little later.
  final bool followed;
  final _Draft? draft;

  /// Called when one that was waiting is decided.
  final VoidCallback onDone;

  /// Called when that is taken back.
  final void Function(String id, _Draft draft) onUndo;

  @override
  ConsumerState<_RxPage> createState() => _RxPageState();
}

class _RxPageState extends ConsumerState<_RxPage> {
  final _scroll = ScrollController();
  final _doctor = TextEditingController();
  List<CartItem> _items = const [];
  String _note = '';

  static const _choices = [30, 90, 180];

  /// Good for one order. Unless the doctor wrote something else, that is what a paper is for.
  bool _once = true;

  /// How long it is good from today. Null leaves that as it was: a second look for one more
  /// medicine makes no paper younger.
  int? _days;

  /// What was ordered on it, but is not on the paper.
  Set<String> _absent = const {};

  /// How each medicine is taken, by product, copied from the paper.
  Map<String, Directions> _how = const {};

  /// A decision that was made before is being changed.
  bool _again = false;

  /// The answer is on its way to the customer, so the page keeps its shape.
  bool _sending = false;

  /// The stamp that has come down on the paper. Null until there is a decision.
  RxStamp? _stamp;

  /// What the stamp is about, as it was at that moment. The page goes on showing this until it
  /// goes away, although the records have changed by then.
  ({Prescription rx, Order? order})? _under;

  /// Whether [_fill] has run.
  bool _filled = false;

  /// Whether the two buttons take taps. After another paper they wait a moment, so that nothing
  /// is decided by a tap that was meant for that one.
  late bool _awake = !widget.followed;
  Timer? _wake;

  /// Takes the paper away once its stamp was seen.
  Timer? _leave;

  @override
  void initState() {
    super.initState();
    if (_awake) return;
    _wake = Timer(
      Motion.slow + const Duration(milliseconds: 800),
      () => setState(() => _awake = true),
    );
  }

  /// Starts the form from what is known: when the record is here, which can be later than the
  /// page, and when a decision is changed, because a colleague can have made it meanwhile.
  void _fill(Prescription rx) {
    _filled = true;
    if (widget.draft case final draft? when !_again) {
      _doctor.text = draft.doctor;
      _items = draft.items;
      _note = draft.note;
      _once = draft.once;
      _days = draft.days;
      _absent = draft.absent;
      _how = draft.how;
      return;
    }
    _doctor.text = rx.doctorName;
    _items = rx.suggested;
    // Whoever changes one thing about an approval keeps the rest of it.
    final wasGood = rx.status == RxStatus.approved;
    _note = wasGood ? rx.reviewNote : '';
    _once = !wasGood || rx.onceOnly;
    _days = null;
    _how = rx.directions;
    final order = ref.read(orderHeldUpByProvider(rx.id)), find = ref.read(findProductProvider);
    _absent = {
      for (final id in order?.onRx.keys ?? const <String>[])
        if (rx.misses(id, find)) id,
    };
  }

  @override
  void dispose() {
    _wake?.cancel();
    _leave?.cancel();
    _scroll.dispose();
    _doctor.dispose();
    super.dispose();
  }

  /// What was typed, when it says something new.
  static String? _changed(TextEditingController typed, String before) {
    final now = typed.text.trim();
    return now.isEmpty || now == before ? null : now;
  }

  _Draft get _draft => (
    doctor: _doctor.text,
    items: _items,
    note: _note,
    once: _once,
    days: _days,
    absent: _absent,
    how: _how,
  );

  /// How [productId] is taken, as far as it was written down.
  Directions? _howTo(Prescription rx, String productId) =>
      _how[productId] ?? rx.directionsFor(productId, ref.read(findProductProvider));

  void _tell(String productId, Directions how) => setState(() => _how = {..._how, productId: how});

  /// Whether [order] can go on with a yes to all of the paper. What only goes over the counter has
  /// to come off first.
  bool _goesOn(Order? order) =>
      order != null && counterOnlyIn(order, ref.read(findProductProvider)) == null;

  /// Says yes to the paper, and to the [order] that waits for it when all of that is there.
  /// What is approved is what this page shows, even when another order came in meanwhile.
  void _approve(Prescription rx, Order? order) {
    final now = ref.read(clockProvider)(), doctor = _changed(_doctor, rx.doctorName);
    final draft = _draft;
    final (doctor: _, :items, :note, :once, :days, :absent, :how) = draft;
    final found = {for (final id in order?.onRx.keys ?? const <String>[]) id: !absent.contains(id)};
    // Only what is new, and only for what the customer gets on it.
    final told = {
      for (final MapEntry(key: id, value: d) in how.entries)
        if (!identical(d, rx.directions[id]))
          if (found[id] ?? items.any((i) => i.productId == id)) id: d,
    };
    ref
        .read(decisionsProvider.notifier)
        .approve(
          context,
          rx
              .copyWith(
                status: RxStatus.approved,
                doctorName: doctor,
                reviewNote: note,
                reviewedBy: () => ref.read(meProvider)?.name,
                reviewedAt: () => now,
                validUntil: () => _until(rx, now),
                suggested: items,
                onceOnly: once,
                usedOn: () => once ? order?.number ?? rx.usedOn : null,
                directions: {
                  for (final e in {...rx.directions, ...told}.entries)
                    if (!e.value.isEmpty) e.key: e.value,
                },
              )
              .withFound(found, ref.read(findProductProvider)),
          accepts: absent.isEmpty && _goesOn(order) ? order : null,
          pause: RxStamp.stay,
          review: (api) => api.reviewPrescription(
            rx.id,
            approve: true,
            note: note,
            doctorName: doctor,
            suggested: items,
            validDays: days,
            onceOnly: once,
            found: found,
            directions: told.isEmpty ? null : told,
          ),
          onUndo: () => widget.onUndo(rx.id, draft),
        );
    _bringDown(rx, order, const RxStamp(approved: true));
  }

  /// Says that [missing] is not on a paper that stays good for everything else.
  void _leaveOut(Prescription rx, Order order, Set<String> missing) {
    final found = {for (final id in missing) id: false}, draft = _draft;
    ref
        .read(decisionsProvider.notifier)
        .misses(
          context,
          rx.withFound(found, ref.read(findProductProvider)),
          pause: RxStamp.stay,
          review: (api) => api.reviewPrescription(rx.id, approve: false, found: found),
          onUndo: () => widget.onUndo(rx.id, draft),
        );
    _absent = missing;
    _bringDown(rx, order, const RxStamp.missing());
  }

  /// Lets the [stamp] fall and be seen. Then the next paper comes, or, for a decision that was
  /// changed, this one shows how it was decided. The answer is not held up by it.
  void _bringDown(Prescription rx, Order? order, RxStamp stamp) {
    FocusScope.of(context).unfocus();
    setState(() {
      _stamp = stamp;
      _under = (rx: rx, order: order);
    });
    _leave = Timer(RxStamp.stay, () {
      if (!_again) return widget.onDone();
      setState(() {
        _again = _sending = false;
        _stamp = _under = null;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  /// Says no to the paper. [absent] are names of what was looked for on it in vain.
  Future<void> _refuse(Prescription rx, List<String> absent) async {
    final reason = await askText(
      context,
      title: 'What is wrong with it?',
      body: '${firstNameOf(rx.customerName)} reads this and can send another one.',
      hint: 'Reason',
      confirm: 'Do not accept',
      suggestions: [
        if (absent.isNotEmpty)
          '${joinWords(absent)} ${absent.length == 1 ? 'is' : 'are'} not on it.',
        'The photo is not sharp enough to read.',
        'The date is missing.',
        'The doctor’s stamp or signature is missing.',
        'The prescription is too old.',
        'The name is not the patient’s.',
      ],
      maxLength: 500,
    );
    if (reason == null || !mounted) return;
    final order = ref.read(orderHeldUpByProvider(rx.id));
    setState(() => _sending = true);
    final sent = await attempt(context, () async {
      await ref.read(decisionsProvider.notifier).send();
      await ref
          .read(apiProvider)
          .reviewPrescription(
            rx.id,
            approve: false,
            note: reason,
            doctorName: _changed(_doctor, rx.doctorName),
            // The whole paper, also when it was good before.
            found: const {},
          );
    });
    if (!mounted) return;
    if (!sent) return setState(() => _sending = false);
    _bringDown(rx, order, const RxStamp(approved: false));
  }

  Future<void> _writeNote(Prescription rx) async {
    final note = await askText(
      context,
      title: 'Note to ${firstNameOf(rx.customerName, unknown: 'the customer')}',
      hint: 'For example: ask us how to use the inhaler',
      confirm: 'Keep note',
      initial: _note,
      required: false,
      maxLength: 500,
    );
    if (note != null && mounted) setState(() => _note = note);
  }

  /// How much of the screen the paper takes. With an order below it, two items of that are
  /// in sight as well.
  double _shareOf(Order? order) => switch (MediaQuery.sizeOf(context).height) {
    _ when order == null => 0.5,
    < 700 => 0.29,
    _ => 0.36,
  };

  @override
  Widget build(BuildContext context) {
    final rx = _under?.rx ?? ref.watch(prescriptionNowProvider(widget.id));
    if (rx == null) return const _Gone();
    if (!_filled) _fill(rx);
    final order = _under == null ? ref.watch(orderHeldUpByProvider(rx.id)) : _under!.order;
    final missing = {
      if (order != null && rx.status == RxStatus.approved)
        for (final l in uncovered(order, rx, ref.watch(findProductProvider))) l.productId,
    };
    final deciding =
        rx.status == RxStatus.pending || missing.isNotEmpty || _again || _sending || _under != null;
    // On a paper that was approved before, only what is new on it is a question. It has one
    // answer for all of it.
    final isSecondLook = missing.isNotEmpty && !_again;
    final open = isSecondLook ? missing : {...?order?.onRx.keys};
    final absent = [
      for (final l in order?.lines ?? const <OrderLine>[])
        if (!isSecondLook && _absent.contains(l.productId)) l.name,
    ];
    final page = MinuteBuilder(
      since: rx.createdAt,
      builder: (context, now) => AppPage(
        controller: _scroll,
        title: rx.patientName,
        subtitle: [
          ?rx.sender,
          midSentence(agoLabel(rx.createdAt, now)),
        ].join(', ').replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
        actions: [
          if (rx.customerPhone.isNotEmpty)
            RoundButton(
              icon: Icons.call_outlined,
              label: 'Call ${firstNameOf(rx.customerName, unknown: 'the customer')}',
              onTap: () => Launch.call(context, rx.customerPhone),
            ),
        ],
        bottom: deciding
            ? _Verdict(
                awake: _awake,
                plain: absent.isEmpty && !_goesOn(order),
                yes: absent.isNotEmpty
                    ? 'Approve the rest'
                    : _goesOn(order)
                    ? 'Approve and accept'
                    : 'Approve',
                no: !isSecondLook
                    ? 'Refuse'
                    : missing.length == 1
                    ? 'Not on\u00A0it'
                    : 'None is on\u00A0it',
                onApprove: absent.isNotEmpty && open.every(_absent.contains)
                    ? null
                    : () => _approve(rx, order),
                onRefuse: isSecondLook
                    ? () => _leaveOut(rx, order!, missing)
                    : () => _refuse(rx, absent).ignore(),
              )
            : _nextOne(),
        children: [
          Arrive(
            child: RxPhotos(
              rx.photos,
              share: _shareOf(deciding ? order : null),
              beside: order == null ? '' : _namesIn(order, open),
              approved: deciding ? null : rx.status == RxStatus.approved,
            ),
          ),
          ...!deciding
              ? _outcome(rx, now)
              : isSecondLook
              ? _secondLook(rx, order!, missing, now)
              : _form(rx, order, now),
        ],
      ),
    );
    return Stack(
      children: [
        IgnorePointer(ignoring: _under != null, child: page),
        if (_stamp case final stamp?) Positioned.fill(child: Center(child: stamp)),
      ],
    );
  }

  /// What to look for on the paper: "Azithromycin 500 x 1, Cetirizine 10 x 1".
  static String _namesIn(Order order, Set<String> open) => [
    for (final l in order.lines)
      if (open.contains(l.productId)) '${l.name} x ${l.qty}',
  ].join(', ');

  /// Somebody else was faster, or this is an old one. The queue is still there.
  Widget? _nextOne() {
    final waiting = ref.watch(rxWaitingProvider);
    return waiting.isEmpty
        ? null
        : CapsuleButton(
            label: 'Check the next one',
            trailing: isLargeText(context) ? null : '${waiting.length} waiting',
            onPressed: widget.onDone,
          );
  }

  /// What was ordered on the paper, and what to know before saying yes to it.
  List<Widget> _orderedOn(Prescription rx, Order? order, {Set<String> isNew = const {}}) {
    if (order == null) return const [];
    final family = ref.row(Col.users, rx.userId)?.patients ?? const <Patient>[];
    final cautions = _cautionsIn(order, rx, family);
    return [
      if (cautions.isNotEmpty) Arrive(index: 1, child: CautionList(cautions: cautions)),
      Arrive(
        index: 1,
        child: _Ordered(
          order,
          isNew: isNew,
          absent: _absent,
          onMark: (id) => setState(
            () => _absent = _absent.contains(id) ? _absent.difference({id}) : {..._absent, id},
          ),
          howTo: (id) => _howTo(rx, id),
          onTold: _tell,
        ),
      ),
    ];
  }

  /// A paper that is good already only has to be searched for what is new.
  List<Widget> _secondLook(Prescription rx, Order order, Set<String> missing, DateTime now) => [
    ..._orderedOn(rx, order, isNew: missing),
    Arrive(index: 2, child: _Hint('The rest is approved. ${rx.story(now)}.')),
    if (_AboutPatient.of(rx, ref.row(Col.users, rx.userId)) case final facts when facts.isNotEmpty)
      Arrive(index: 2, child: _AboutPatient(facts)),
  ];

  List<Widget> _form(Prescription rx, Order? order, DateTime now) {
    final customer = ref.row(Col.users, rx.userId);
    final family = customer?.patients ?? const <Patient>[];
    final who = firstNameOf(rx.customerName);
    return [
      ..._orderedOn(rx, order),
      Arrive(
        index: 2,
        child: AppField(
          label: 'Doctor',
          icon: Icons.medical_information_outlined,
          controller: _doctor,
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          maxLength: 60,
        ),
      ),
      if (_AboutPatient.of(rx, customer) case final facts when facts.isNotEmpty)
        Arrive(index: 3, child: _AboutPatient(facts)),
      if (order == null) ...[
        const SectionTitle('Basket for the customer'),
        SuggestedBasket(
          items: _items,
          family: family,
          patient: rx.patientName,
          onChanged: (items) => setState(() => _items = items),
          howTo: (id) => _howTo(rx, id),
          onTold: _tell,
        ),
      ],
      const SectionTitle('Valid for'),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChoiceChips(
            options: [
              Choice(0, order == null ? 'One order only' : 'This order only'),
              for (final days in _choices) Choice(days, '$days days'),
            ],
            value: _once ? 0 : _days,
            onChanged: (days) => setState(() {
              _once = days == 0;
              _days = _once ? null : days;
            }),
          ),
          const SizedBox(height: Gap.s),
          _Hint(switch (order?.number ?? rx.usedOn) {
            _ when !_once => '$who can order on it until ${dateLabel(_until(rx, now), now)}.',
            null => '$who can order on it once.',
            final number => 'It is used up with $number.',
          }),
        ],
      ),
      PanelGroup(
        children: [
          PanelRow(
            icon: Icons.sticky_note_2_outlined,
            title: 'Add a note for $who',
            subtitle: _note.isEmpty ? 'If there is something to know' : _note,
            onTap: () => _writeNote(rx).ignore(),
          ),
        ],
      ),
    ];
  }

  DateTime _until(Prescription rx, DateTime now) => switch ((_days, rx.validUntil)) {
    (null, final until?) when !rx.expiredOn(now) => until,
    (final days, _) => DateTime(now.year, now.month, now.day + (days ?? 90)),
  };

  List<Caution> _cautionsIn(Order order, Prescription rx, List<Patient> family) => cautionsFor(
    [for (final l in order.lines) ?ref.row(Col.products, l.productId)],
    family: family,
    patient: rx.patientName,
    catalogue: ref.watch(productsProvider),
  );

  List<Widget> _outcome(Prescription rx, DateTime now) {
    final orders = [...ref.watch(ordersProvider).where((o) => o.prescriptionId == rx.id)];
    final facts = _AboutPatient.of(rx, ref.row(Col.users, rx.userId));
    final suggested = [
      for (final i in rx.suggested)
        if (ref.row(Col.products, i.productId) case final p?) (product: p, qty: i.qty),
    ];
    // What is in the basket has its directions there.
    final told = [
      for (final MapEntry(key: id, value: how) in rx.directions.entries)
        if (orders.any((o) => o.onRx.containsKey(id)) &&
            !rx.suggested.any((i) => i.productId == id))
          if (ref.row(Col.products, id) case final p?) (product: p, words: capital(how.words)),
    ];
    return [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The stamp on the paper says all the rest.
            if (rx.isOver(now)) ...[RxTag(rx, now), const SizedBox(height: Gap.m)],
            Text(rx.doctor, style: context.text.titleLarge),
            const SizedBox(height: 4),
            Text(rx.story(now)),
            if (rx.status != RxStatus.rejected && rx.reviewNote.isNotEmpty) ...[
              const SizedBox(height: Gap.s),
              Text('Your note: ${rx.reviewNote}', style: context.text.bodySmall),
            ],
          ],
        ),
      ),
      if (facts.isNotEmpty) _AboutPatient(facts),
      if (suggested.isNotEmpty) ...[
        const SectionTitle('Basket for the customer'),
        PanelGroup(
          children: [
            for (final (:product, :qty) in suggested)
              PanelRow(
                leading: MedicineArt.product(product, size: 48),
                title: product.name,
                subtitle: [
                  packWords(qty, product.pack),
                  if (rx.directions[product.id] case final how?) capital(how.words),
                ].join('\n'),
              ),
          ],
        ),
      ],
      if (told.isNotEmpty) ...[
        const SectionTitle('Directions'),
        PanelGroup(
          children: [
            for (final (:product, :words) in told)
              PanelRow(
                leading: MedicineArt.product(product, size: 48),
                title: product.name,
                subtitle: words,
              ),
          ],
        ),
      ],
      if (orders.isNotEmpty) ...[
        const SectionTitle('Ordered on it'),
        for (final o in orders.take(5))
          OrderTile(
            key: ValueKey(o.id),
            order: o,
            now: now,
            onTap: () => context.push<void>(Paths.shopOrder(o.id)).ignore(),
          ),
      ],
      PanelGroup(
        children: [
          PanelRow(
            icon: Icons.edit_outlined,
            title: 'Change the decision',
            onTap: () {
              setState(() {
                _fill(rx);
                _again = true;
              });
              if (_scroll.hasClients) _scroll.jumpTo(0);
            },
          ),
        ],
      ),
    ];
  }
}

/// What the customer ordered on this paper, close together and right below it. Of several
/// medicines each can be marked as not being there.
class _Ordered extends StatelessWidget {
  const _Ordered(
    this.order, {
    required this.isNew,
    required this.absent,
    required this.onMark,
    required this.howTo,
    required this.onTold,
  });

  final Order order;

  /// The products nobody has looked for on it yet, on a paper that was approved before. The
  /// others were found then.
  final Set<String> isNew;

  /// What is not on the paper.
  final Set<String> absent;

  /// Turns the answer for one product round.
  final ValueChanged<String> onMark;

  /// How a product is taken, and what to do when that was written down.
  final Directions? Function(String productId) howTo;
  final void Function(String productId, Directions how) onTold;

  @override
  Widget build(BuildContext context) {
    final lines = [...order.lines.where((l) => l.needsRx)];
    bool isOpen(OrderLine l) => isNew.isEmpty || isNew.contains(l.productId);
    // For a single one the two buttons say it all.
    final canMark = lines.where(isOpen).length > 1;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Ordered on it',
                    style: context.text.labelMedium!.copyWith(color: context.pal.muted),
                  ),
                ),
              ),
              Pressable(
                shape: const StadiumBorder(),
                label: 'Open order ${order.number}',
                onTap: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Text(
                    order.number,
                    style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
                  ),
                ),
              ),
            ],
          ),
          for (final line in lines) ...[
            const Divider(),
            _OrderedLine(
              line,
              isNew: isNew.contains(line.productId),
              isThere: !absent.contains(line.productId),
              onMark: canMark && isOpen(line) ? () => onMark(line.productId) : null,
            ),
            Unfold(
              child: absent.contains(line.productId)
                  ? null
                  : DirectionsLine(
                      line.name,
                      howTo(line.productId),
                      onChanged: (how) => onTold(line.productId, how),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderedLine extends StatelessWidget {
  const _OrderedLine(this.line, {required this.isNew, required this.isThere, required this.onMark});

  final OrderLine line;

  /// Nobody has looked for it on this paper yet, though that was approved.
  final bool isNew;
  final bool isThere;

  /// Null when there is nothing to choose.
  final VoidCallback? onMark;

  @override
  Widget build(BuildContext context) {
    final amount = [
      if (line.schedule.namesDoctor) line.schedule.label,
      packWords(line.qty, line.pack),
    ].join(', ');
    final row = Container(
      constraints: BoxConstraints(minHeight: onMark == null ? 44 : 52),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          // How much stands at the right, or below a name that needs the whole line.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Gap.m,
                  children: [
                    Text(line.name, style: context.text.titleMedium),
                    Text(amount, style: context.text.bodySmall),
                  ],
                ),
                Unfold(
                  alignment: Alignment.topLeft,
                  child: switch ((isThere, isNew)) {
                    (false, _) => _Mark('Not on the paper', tone: Tone.bad),
                    (_, true) => _Mark('New on this paper', tone: Tone.warn),
                    _ => null,
                  },
                ),
              ],
            ),
          ),
          if (onMark != null) ...[
            const SizedBox(width: Gap.m),
            TickRing(isThere, size: 30, crossed: true),
          ],
        ],
      ),
    );
    return switch (onMark) {
      null => MergeSemantics(child: row),
      final onMark => Pressable(
        onTap: onMark,
        depth: 0.985,
        selected: isThere,
        label: [
          line.name,
          amount,
          if (isNew) 'New on this paper',
          isThere ? 'On the paper' : 'Not on the paper',
        ].join(', '),
        child: row,
      ),
    };
  }
}

/// A word about a line of the order.
class _Mark extends StatelessWidget {
  _Mark(this.words, {required this.tone}) : super(key: ValueKey(words));

  final String words;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 2),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Tag(words, tone: tone),
    ),
  );
}

/// The two answers, always in the same place. The good one is where the thumb is. Until they
/// are [awake] they are pale, and a tap does nothing.
class _Verdict extends StatelessWidget {
  const _Verdict({
    required this.awake,
    required this.plain,
    required this.yes,
    required this.no,
    required this.onApprove,
    required this.onRefuse,
  });

  final bool awake;

  /// Whether there is nothing to it but a yes or a no. Then both buttons are equally wide.
  final bool plain;
  final String yes, no;

  /// Null when there is nothing on the paper to say yes to.
  final VoidCallback? onApprove;
  final VoidCallback onRefuse;

  @override
  Widget build(BuildContext context) {
    final approve = CapsuleButton(
      label: yes,
      icon: plain ? Icons.check_rounded : null,
      onPressed: onApprove,
    );
    final refuse = CapsuleButton(label: no, tone: ButtonTone.soft, onPressed: onRefuse);
    // The good answer stays on one line, also on a narrow phone.
    final (small, large) = switch (MediaQuery.sizeOf(context).width) {
      _ when plain => (1, 1),
      >= 380 when no.length > 6 => (3, 5),
      _ => (1, 2),
    };
    return Springy(
      target: awake ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, child) => Opacity(
        opacity: 0.45 + 0.55 * t.clamp(0, 1),
        child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
      ),
      child: AbsorbPointer(
        absorbing: !awake,
        child: isLargeText(context)
            ? Column(mainAxisSize: MainAxisSize.min, spacing: 10, children: [approve, refuse])
            : Row(
                spacing: 10,
                children: [
                  Expanded(flex: small, child: refuse),
                  Expanded(flex: large, child: approve),
                ],
              ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.words);

  final String words;

  @override
  Widget build(BuildContext context) =>
      Text(words, style: context.text.bodyMedium!.copyWith(color: context.pal.muted));
}

typedef _Fact = ({IconData icon, String words, bool loud});

/// What the customer's record says about the patient and the family, and what the customer
/// wrote with it.
class _AboutPatient extends StatelessWidget {
  const _AboutPatient(this.facts);

  final List<_Fact> facts;

  static List<_Fact> of(Prescription rx, AppUser? customer) {
    final patient = patientOf(rx, customer);
    final self = patient?.isSelf ?? false;
    return [
      if (patient != null && (!self || patient.birthYear != null))
        (
          icon: Icons.person_outline_rounded,
          words: [
            if (!self) '${patient.relation} of ${customer!.firstName}',
            if (patient.birthYear case final year?) 'born $year',
          ].join(', ').replaceFirst('born', self ? 'Born' : 'born'),
          loud: false,
        ),
      if (patient != null && patient.conditions.isNotEmpty)
        (icon: Icons.monitor_heart_outlined, words: joinWords(patient.conditions), loud: false),
      if (patient != null && patient.allergies.isNotEmpty)
        (
          icon: Icons.warning_amber_rounded,
          words: 'Allergic to ${joinWords([for (final a in patient.allergies) a.toLowerCase()])}',
          loud: true,
        ),
      if (familyAllergies(
            (customer?.patients ?? const <Patient>[]).where((p) => p.id != patient?.id),
          )
          case final others when others.isNotEmpty)
        (
          icon: Icons.health_and_safety_outlined,
          words: 'Allergies in the family\n$others',
          loud: false,
        ),
      if (rx.note.isNotEmpty) (icon: Icons.sticky_note_2_outlined, words: rx.note, loud: false),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      child: Column(
        children: [
          for (final (:icon, :words, :loud) in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 22, color: loud ? pal.warn : pal.muted),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      words,
                      style: loud
                          ? context.text.titleMedium!.copyWith(color: pal.warn)
                          : context.text.bodyMedium,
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

class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Prescription',
    children: [
      EmptyState(
        art: const Spot(SpotKind.search),
        title: 'This prescription is no longer here',
        body: 'The customer may have taken it back.',
        action: 'See all prescriptions',
        onAction: () => context.go(Paths.shopPrescriptions),
      ),
    ],
  );
}
