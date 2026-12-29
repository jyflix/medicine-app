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
import 'widgets/rx_medicines.dart';
import 'widgets/rx_paper.dart';
import 'widgets/rx_patient.dart';
import 'widgets/suggested_basket.dart';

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
      Toast.show(context, 'All reviewed', tone: Tone.good);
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

  static const _choices = [(30, '1 month'), (90, '3 months'), (180, '6 months')];

  /// Good for one order. Unless the doctor wrote something else, that is what a paper is for.
  bool _once = true;

  /// How long it is good from today. Null leaves that as it was: a second look for one more
  /// medicine makes no paper younger.
  int? _days;

  /// Stands for the last day that the paper has already.
  static const _asBefore = -1;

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
      title: 'Reject prescription',
      hint: 'Reason',
      confirm: 'Reject',
      danger: true,
      suggestions: [
        if (absent.isNotEmpty) '${joinWords(absent)} not found',
        'Photo is blurry',
        'Date missing',
        'No stamp or signature',
        'Expired',
        'Wrong patient',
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
      hint: 'Note',
      confirm: 'Save',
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
          rx.sender ?? 'Sent',
          midSentence(agoLabel(rx.createdAt, now)),
        ].join(rx.sender == null ? ' ' : ', '),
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
                yes: absent.isNotEmpty && absent.length < open.length
                    ? 'Approve ${open.length - absent.length} of ${open.length}'
                    : absent.isEmpty && !isSecondLook && _goesOn(order)
                    ? 'Approve order'
                    : 'Approve',
                no: isSecondLook ? 'Not found' : 'Reject',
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
            label: 'Review next',
            trailing: isLargeText(context) ? null : '${waiting.length} new',
            onPressed: widget.onDone,
          );
  }

  /// What to know before saying yes to what was ordered on the paper.
  List<Widget> _warnings(Prescription rx, Order? order, AppUser? customer) {
    if (order == null) return const [];
    final cautions = _cautionsIn(order, rx, customer?.patients ?? const []);
    return [if (cautions.isNotEmpty) Arrive(index: 1, child: CautionList(cautions: cautions))];
  }

  Widget _ordered(Prescription rx, Order order, {Set<String> isNew = const {}}) => OrderedOnIt(
    order,
    isNew: isNew,
    absent: _absent,
    onMark: (id, {required found}) =>
        setState(() => _absent = found ? _absent.difference({id}) : {..._absent, id}),
    howTo: (id) => _howTo(rx, id),
    onTold: _tell,
  );

  /// A paper that is good already only has to be searched for what is new.
  List<Widget> _secondLook(Prescription rx, Order order, Set<String> missing, DateTime now) {
    final customer = ref.row(Col.users, rx.userId);
    return [
      ..._warnings(rx, order, customer),
      if (RxPatient.tells(rx, customer)) Arrive(index: 1, child: RxPatient(rx, customer)),
      Arrive(index: 2, child: _ordered(rx, order, isNew: missing)),
      Arrive(index: 3, child: _Review(rx, now)),
    ];
  }

  List<Widget> _form(Prescription rx, Order? order, DateTime now) {
    final customer = ref.row(Col.users, rx.userId);
    return [
      ..._warnings(rx, order, customer),
      if (RxPatient.tells(rx, customer)) Arrive(index: 1, child: RxPatient(rx, customer)),
      Arrive(
        index: 2,
        child: order != null
            ? _ordered(rx, order)
            : SuggestedBasket(
                items: _items,
                family: customer?.patients ?? const [],
                patient: rx.patientName,
                onChanged: (items) => setState(() => _items = items),
                howTo: (id) => _howTo(rx, id),
                onTold: _tell,
              ),
      ),
      const SectionTitle('Doctor'),
      AppField(
        hint: 'Name',
        icon: Icons.medical_information_outlined,
        controller: _doctor,
        capitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        maxLength: 60,
      ),
      const SectionTitle('Valid for'),
      _validFor(rx, order, now),
      PanelGroup(
        children: [
          PanelRow(
            icon: Icons.sticky_note_2_outlined,
            title: _note.isEmpty ? 'Add note' : 'Note to ${firstNameOf(rx.customerName)}',
            subtitle: _note.isEmpty ? null : _note,
            onTap: () => _writeNote(rx).ignore(),
          ),
        ],
      ),
    ];
  }

  Widget _validFor(Prescription rx, Order? order, DateTime now) {
    final options = [
      Choice(0, order == null ? 'One order' : 'This order'),
      for (final (days, words) in _choices) Choice(days, words),
    ];
    void choose(int days) => setState(() {
      _once = days == 0;
      _days = _once || days == _asBefore ? null : days;
    });
    // One that has a last day already can keep it.
    final before = rx.status == RxStatus.approved && !rx.onceOnly && !rx.expiredOn(now)
        ? rx.validUntil
        : null;
    if (before != null) {
      return ChoiceChips<int>(
        wraps: true,
        options: [Choice(_asBefore, 'Till ${dateLabel(before, now)}'), ...options],
        value: _once ? 0 : _days ?? _asBefore,
        onChanged: choose,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CapsuleTabs<int>(options: options, value: _once ? 0 : _days ?? 90, onChanged: choose),
        Unfold(
          child: _once
              ? null
              : Padding(
                  key: const ValueKey('until'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: Text(
                    'Till ${dateLabel(_until(rx, now), now)}',
                    textAlign: TextAlign.center,
                    style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                  ),
                ),
        ),
      ],
    );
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
    final customer = ref.row(Col.users, rx.userId);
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
      if (rx.status == RxStatus.rejected && rx.reviewNote.isNotEmpty)
        NoticePanel(
          icon: Icons.block_rounded,
          tone: Tone.bad,
          title: 'Reason',
          text: rx.reviewNote,
        ),
      _Review(rx, now),
      if (RxPatient.tells(rx, customer)) RxPatient(rx, customer),
      if (suggested.isNotEmpty) ...[
        const SectionTitle('Suggested basket'),
        PanelGroup(
          children: [
            for (final (:product, :qty) in suggested)
              _Told(product, many: qty, words: capital(rx.directions[product.id]?.words ?? '')),
          ],
        ),
      ],
      if (told.isNotEmpty) ...[
        const SectionTitle('Directions'),
        PanelGroup(children: [for (final (:product, :words) in told) _Told(product, words: words)]),
      ],
      if (orders.isNotEmpty) ...[
        const SectionTitle('Orders'),
        for (final o in orders.take(5))
          OrderTile(
            key: ValueKey(o.id),
            order: o,
            now: now,
            onTap: () => context.push<void>(Paths.shopOrder(o.id)).ignore(),
          ),
      ],
      CapsuleButton(
        label: 'Change decision',
        icon: Icons.edit_outlined,
        tone: ButtonTone.soft,
        onPressed: () {
          setState(() {
            _fill(rx);
            _again = true;
          });
          if (_scroll.hasClients) _scroll.jumpTo(0);
        },
      ),
    ];
  }
}

/// How a paper was decided: the doctor, how long it is good for, who read it and what they wrote
/// to the customer.
class _Review extends StatelessWidget {
  const _Review(this.rx, this.now);

  final Prescription rx;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      spacing: Gap.m,
      children: [
        RxFact(
          Icons.medical_information_outlined,
          [rx.doctor, if (rx.doctorAddress.isNotEmpty) rx.doctorAddress].join(', '),
        ),
        if (rx.validity(now) case final words?) RxFact(rx.look(now).$2, words),
        if (rx.reviewedBy case final by? when by.isNotEmpty)
          RxFact(Icons.how_to_reg_outlined, 'Reviewed by ${givenNameOf(by)}'),
        if (rx.status == RxStatus.approved && rx.reviewNote.isNotEmpty)
          RxFact(Icons.sticky_note_2_outlined, rx.reviewNote),
      ],
    ),
  );
}

/// A medicine on a paper that was decided, and how it is taken.
class _Told extends StatelessWidget {
  const _Told(this.product, {this.many, required this.words});

  final Product product;
  final int? many;

  /// Empty when nobody wrote it down.
  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Gap.l),
    child: MedicineFace(
      art: MedicineArt.product(product, size: 50, onWell: true),
      many: many,
      name: product.name,
      pack: words.isEmpty ? product.pack : words,
    ),
  );
}

/// The two answers, always in the same place. The good one is where the thumb is. Until they
/// are [awake] they are pale, and a tap does nothing.
class _Verdict extends StatelessWidget {
  const _Verdict({
    required this.awake,
    required this.yes,
    required this.no,
    required this.onApprove,
    required this.onRefuse,
  });

  final bool awake;

  final String yes, no;

  /// Null when there is nothing on the paper to say yes to.
  final VoidCallback? onApprove;
  final VoidCallback onRefuse;

  @override
  Widget build(BuildContext context) {
    final approve = CapsuleButton(label: yes, onPressed: onApprove);
    final refuse = CapsuleButton(label: no, tone: ButtonTone.soft, onPressed: onRefuse);
    // Both stay on one line, also with large letters on a narrow phone.
    final (small, large) = no.length > 6 ? (1, 1) : (4, 7);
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

/// A link to a paper that the customer has deleted.
class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Prescription',
    children: [
      EmptyState(
        art: const Spot(SpotKind.search),
        title: 'Prescription not found',
        body: 'The customer may have deleted it',
        action: 'All prescriptions',
        onAction: () => context.go(Paths.shopPrescriptions),
      ),
    ],
  );
}
