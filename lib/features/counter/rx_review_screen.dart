import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../staff/cautions.dart';
import '../staff/every_minute.dart';
import '../staff/large_text.dart';
import '../staff/order_steps.dart';
import '../staff/prescriptions.dart';
import '../staff/rx_look.dart';
import '../staff/rx_register.dart';
import 'widgets/rx_paper.dart';
import 'widgets/suggested_basket.dart';

/// Checks one prescription after another: the paper first and as large as it gets, then
/// which doctor signed it and what the customer can order on it. A decision comes down as a
/// stamp, and the next one that waits slides in.
class RxReviewScreen extends ConsumerStatefulWidget {
  const RxReviewScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<RxReviewScreen> createState() => _RxReviewScreenState();
}

class _RxReviewScreenState extends ConsumerState<RxReviewScreen> {
  late String _id = widget.id;

  @override
  void didUpdateWidget(RxReviewScreen old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _id = widget.id;
  }

  void _next() {
    final back = cameFromOrder(context);
    final waiting = ref.read(rxWaitingProvider).where((rx) => rx.id != _id);
    if (!back && waiting.isNotEmpty) return setState(() => _id = waiting.first.id);
    if (!back) Toast.show(context, 'Every prescription is checked', tone: Tone.good);
    context.canPop() ? context.pop() : context.go(Paths.shopPrescriptions);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(roleProvider) == Role.admin) return const RxForShopkeepers();
    final current = ValueKey(_id);
    return AnimatedSwitcher(
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      switchInCurve: Motion.out,
      switchOutCurve: Motion.out.flipped,
      transitionBuilder: (page, animation) => SlideTransition(
        // Like a pile of papers: the one that is done goes to the left.
        position: Tween(
          begin: Offset(page.key == current ? 1.04 : -1.04, 0),
          end: Offset.zero,
        ).animate(animation),
        child: page,
      ),
      child: _RxPage(key: current, id: _id, onDone: _next),
    );
  }
}

/// One prescription, with everything the decision needs. When it was decided it only tells
/// how, until somebody wants to change that.
class _RxPage extends ConsumerStatefulWidget {
  const _RxPage({super.key, required this.id, required this.onDone});

  final String id;

  /// Called when one that was waiting is decided.
  final VoidCallback onDone;

  @override
  ConsumerState<_RxPage> createState() => _RxPageState();
}

class _RxPageState extends ConsumerState<_RxPage> {
  final _scroll = ScrollController();
  final _doctor = TextEditingController();
  List<CartItem> _items = const [];
  String _note = '';

  static const _choices = [30, 90, 180];
  int _days = 90;

  /// A decision that was made before is being changed.
  bool _again = false;

  /// The decision is on its way, so the page keeps its shape until the stamp is down.
  bool _sending = false;
  bool? _stamp;

  bool _filled = false;

  /// Starts the form from what is known: when the record is here, which can be later than the
  /// page, and when a decision is changed, because a colleague can have made it meanwhile.
  void _fill(Prescription rx) {
    _filled = true;
    _doctor.text = rx.doctorName;
    _items = rx.suggested;
    // Whoever changes one thing about an approval keeps the rest of it.
    _note = rx.status == RxStatus.approved ? rx.reviewNote : '';
    _days = switch ((rx.reviewedAt, rx.validUntil)) {
      (final from?, final until?) => _nearest(until.difference(from).inDays),
      _ => 90,
    };
  }

  static int _nearest(int days) =>
      _choices.reduce((a, b) => (days - a).abs() <= (days - b).abs() ? a : b);

  @override
  void dispose() {
    _scroll.dispose();
    _doctor.dispose();
    super.dispose();
  }

  Future<void> _decide(Prescription rx, {required bool approve, String note = ''}) async {
    final doctor = _doctor.text.trim();
    setState(() => _sending = true);
    try {
      await ref
          .read(apiProvider)
          .reviewPrescription(
            rx.id,
            approve: approve,
            note: note,
            doctorName: doctor.isEmpty || doctor == rx.doctorName ? null : doctor,
            suggested: approve ? _items : const [],
            validDays: _days,
          );
    } on Object {
      if (mounted) setState(() => _sending = false);
      rethrow;
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() => _stamp = approve);
    await Future<void>.delayed(RxStamp.stay);
    if (!mounted) return;
    if (!_again) return widget.onDone();
    setState(() {
      _again = _sending = false;
      _stamp = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _refuse(Prescription rx) async {
    final reason = await askText(
      context,
      title: 'What is wrong with it?',
      body: '${firstNameOf(rx.customerName)} reads this and can send another one.',
      hint: 'Reason',
      confirm: 'Do not accept',
      suggestions: const [
        'The photo is not sharp enough to read.',
        'The date is missing.',
        'The doctor’s stamp or signature is missing.',
        'The prescription is too old.',
        'The name is not the patient’s.',
      ],
      maxLength: 500,
    );
    if (reason == null || !mounted) return;
    await attempt(context, () => _decide(rx, approve: false, note: reason));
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

  @override
  Widget build(BuildContext context) {
    final rx = ref.row(Col.prescriptions, widget.id);
    if (rx == null) return const _Gone();
    if (!_filled) _fill(rx);
    final deciding = rx.status == RxStatus.pending || _again || _sending;
    final page = EveryMinute(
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
                onApprove: () => _decide(rx, approve: true, note: _note),
                onRefuse: () => _refuse(rx).ignore(),
              )
            : _nextOne(),
        children: [
          Arrive(child: RxPhotos(rx.photos)),
          ...deciding ? _form(rx, now) : _outcome(rx, now),
        ],
      ),
    );
    return Stack(
      children: [
        IgnorePointer(ignoring: _stamp != null, child: page),
        if (_stamp case final approved?)
          Positioned.fill(
            child: Center(child: RxStamp(approved: approved)),
          ),
      ],
    );
  }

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

  List<Widget> _form(Prescription rx, DateTime now) {
    final customer = ref.row(Col.users, rx.userId);
    final family = customer?.patients ?? const <Patient>[];
    final order = ref.watch(orderHeldUpByProvider(rx.id));
    final who = firstNameOf(rx.customerName);
    return [
      Arrive(
        index: 1,
        child: AppField(
          label: 'Doctor',
          helper: 'As written on the paper. It goes into the register.',
          icon: Icons.medical_information_outlined,
          controller: _doctor,
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          maxLength: 60,
        ),
      ),
      if (_AboutPatient.of(rx, customer) case final facts when facts.isNotEmpty)
        Arrive(index: 2, child: _AboutPatient(facts)),
      if (order != null) ...[
        SectionTitle(
          'Ordered on it',
          action: order.number,
          onAction: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
        ),
        _Hint('$who waits for this one. Compare the order with the paper.'),
        CautionList(cautions: _cautionsIn(order, rx, family)),
        OrderLinesPanel(lines: [...order.lines.where((l) => l.needsRx)]),
      ] else ...[
        const SectionTitle('Basket for the customer'),
        SuggestedBasket(
          items: _items,
          family: family,
          patient: rx.patientName,
          onChanged: (items) => setState(() => _items = items),
        ),
      ],
      const SectionTitle('Valid for'),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChoiceChips(
            options: [for (final days in _choices) Choice(days, '$days days')],
            value: _days,
            onChanged: (days) => setState(() => _days = days),
          ),
          const SizedBox(height: Gap.s),
          _Hint('$who can order on it until ${dateLabel(_until(now), now)}.'),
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

  DateTime _until(DateTime now) => DateTime(now.year, now.month, now.day + _days);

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
    return [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RxTag(rx, now),
            const SizedBox(height: Gap.m),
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
                subtitle: '$qty x ${product.pack}',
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

/// The two answers, always in the same place. The good one is where the thumb is.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.onApprove, required this.onRefuse});

  final Future<void> Function() onApprove;
  final VoidCallback onRefuse;

  @override
  Widget build(BuildContext context) {
    final approve = CapsuleButton(
      label: 'Approve',
      icon: Icons.check_rounded,
      // The stamp says that it worked.
      celebrate: false,
      onPressed: onApprove,
    );
    final refuse = CapsuleButton(label: 'Not accepted', tone: ButtonTone.soft, onPressed: onRefuse);
    return isLargeText(context)
        ? Column(mainAxisSize: MainAxisSize.min, spacing: 10, children: [approve, refuse])
        : Row(
            spacing: 10,
            children: [
              Expanded(flex: 5, child: refuse),
              Expanded(flex: 6, child: approve),
            ],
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
    final self = patient?.relation.toLowerCase() == 'self';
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
