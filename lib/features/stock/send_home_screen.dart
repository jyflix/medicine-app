import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/address_words.dart';
import '../common/layout.dart';
import '../common/leave_guard.dart';
import '../common/living_list.dart';
import '../common/order_parts.dart';
import '../common/pin_place.dart';
import '../common/tick_mark.dart';
import '../common/when_picker.dart';
import '../staff/cautions.dart';
import '../staff/leads.dart' show FaultNote;
import '../staff/order_steps.dart' show firstNameOf;
import 'bill.dart';
import 'home_order.dart';
import 'regulars.dart';
import 'widgets/is_it_them.dart';
import 'widgets/landing.dart';
import 'widgets/sent_home.dart';

/// Opens the page that has the bill at the counter brought home: for somebody who rang up, or
/// who is here and does not want to carry it.
void openSendHome(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => const SendHomeScreen())).ignore();

/// The places that a customer has saved, the usual one first.
final doorsOfProvider = FutureProvider.autoDispose.family<List<Address>, String>(
  (ref, customerId) => ref.watch(apiProvider).addressesOf(customerId),
);

/// Takes an order for somebody who is on the phone: who, where to, when and how they pay, from
/// the top down. What most people say is chosen already, so that one hand is enough.
class SendHomeScreen extends ConsumerStatefulWidget {
  const SendHomeScreen({super.key});

  @override
  ConsumerState<SendHomeScreen> createState() => _SendHomeScreenState();
}

/// What is on the bill, and for whom.
typedef _Seen = ({BillView view, AppUser? person});

class _SendHomeScreenState extends ConsumerState<SendHomeScreen> {
  final _form = GlobalKey<FormState>();
  final _places = GlobalKey<ShakerState>(), _paper = GlobalKey<ShakerState>();

  late final TextEditingController _name, _phone, _doctor, _city;
  final _street = TextEditingController(), _landmark = TextEditingController();

  /// The part of a name or a number that was typed last. Regulars are looked up by it.
  String _typed = '';

  /// The saved place it goes to: null for the usual one, and empty for one that is not saved.
  String? _door;

  /// Where the pin stands. Null until somebody has put it down.
  GeoPoint? _at;
  bool _pinMissing = false, _paperMissing = false;

  /// Null for as soon as possible.
  DeliverySlot? _slot;
  PayMethod _method = PayMethod.cash;
  Money? _payWith;
  String _note = '';
  bool _packed = false;

  /// What was on the bill and for whom, once it is on its way. The bill is empty by then, but
  /// this page is still in sight while the next one comes in.
  _Seen? _gone;

  @override
  void initState() {
    super.initState();
    // What was said at the till already does not have to be asked again.
    final bill = ref.read(counterBillProvider), isKnown = bill.customerId.isNotEmpty;
    _name = TextEditingController(text: isKnown ? '' : bill.customer);
    _phone = TextEditingController(text: isKnown ? '' : phoneLabel(bill.phone));
    _doctor = TextEditingController(text: bill.doctor);
    final sent = _sender.of(bill)?.order;
    _city = TextEditingController(text: sent?.address?.city ?? ref.read(shopProvider).city);
    if (sent != null) _writeAgain(sent);
    // The answer may have got lost on an earlier visit, while the order went through.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isHere) _lookForIt(ref.read(ordersProvider));
    });
  }

  /// What went out without an answer is here again as it was.
  void _writeAgain(HomeOrder sent) {
    _door = sent.addressId;
    _slot = sent.slot.kind == SlotKind.express ? null : sent.slot;
    _method = sent.method;
    _payWith = sent.payWith;
    _note = sent.note;
    _packed = sent.packed;
    if (sent.address case final place?) {
      _street.text = place.line1;
      _landmark.text = place.landmark;
      _at = place.at;
    }
  }

  @override
  void dispose() {
    for (final field in [_name, _phone, _doctor, _street, _landmark, _city]) {
      field.dispose();
    }
    super.dispose();
  }

  CounterBillKeeper get _bill => ref.read(counterBillProvider.notifier);
  HomeSender get _sender => ref.read(sentHomeProvider.notifier);

  /// Whatever is changed makes it another order.
  void _change(VoidCallback edit) {
    _sender.forget();
    setState(edit);
  }

  // ── Who ───────────────────────────────────────────────────────────────────

  void _type(String typed) {
    _bill.noteCustomer(name: _name.text, phone: _phone.text);
    _change(() => _typed = typed);
  }

  Future<void> _choose(AppUser person) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final isThem = await askWhetherItIsThem(context, person, onThePhone: true);
    if (isThem == null || !mounted) return;
    if (!isThem) {
      _name.text = person.name;
      _phone.text = phoneLabel(person.phone);
      return _type('');
    }
    Haptics.snap();
    _bill.chooseCustomer(person);
    // Their face goes up from the list to where the name was typed.
    Landing.travel(
      context,
      from: _listed(person),
      to: _chosen,
      draw: (_) => FittedBox(
        child: Avatar(name: person.name, tint: person.tint, size: 42),
      ),
    );
    _name.clear();
    _phone.clear();
    _change(() {
      _typed = '';
      _door = null;
    });
  }

  /// The places of a face: among those found, and once it is chosen.
  static String _listed(AppUser person) => 'home/${person.id}';
  static const _chosen = 'home/chosen';

  void _somebodyElse() {
    _bill.noteCustomer(name: '', phone: '');
    _change(() => _door = null);
  }

  // ── Where ─────────────────────────────────────────────────────────────────

  /// What was typed and pinned, for a place that is not saved. [person] is null for somebody
  /// without an account.
  Address _newPlace(AppUser? person) => Address(
    id: '',
    userId: '',
    label: person == null ? 'Home' : 'Another place',
    recipient: person?.name ?? _name.text.trim(),
    phone: person?.phone ?? _phone.text.trim(),
    line1: _street.text.trim(),
    landmark: _landmark.text.trim(),
    city: _city.text.trim(),
    pincode: '',
    at: _at ?? ref.read(shopProvider).at,
  );

  // ── Sending ───────────────────────────────────────────────────────────────

  /// Shows what is still missing, from the top down.
  bool _isComplete(BillView view, {required bool isNewPlace}) {
    final written = checkForm(_form);
    final pinned = !isNewPlace || _at != null;
    final seen = !view.needsRx || ref.read(counterBillProvider).rxSeen;
    if (written && pinned && seen) return true;
    Haptics.error();
    setState(() {
      _pinMissing = !pinned;
      _paperMissing = !seen;
    });
    // The first field without words has taken the page there already.
    if (!written) return false;
    final first = (pinned ? _paper : _places)..currentState?.play();
    if (first.currentContext case final place?) {
      Scrollable.ensureVisible(
        place,
        alignment: 0.2,
        duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
        curve: Motion.out,
      ).ignore();
    }
    return false;
  }

  HomeOrder _write(BillView view, AppUser? person, Address? saved) {
    final bill = ref.read(counterBillProvider), now = ref.read(clockProvider)();
    final patient = person?.patients.where((p) => p.id == bill.patientId).firstOrNull;
    return (
      items: [for (final l in view.lines.reversed) CartItem(productId: l.product.id, qty: l.qty)],
      customerId: person?.id ?? '',
      addressId: saved?.id ?? '',
      address: saved == null ? _newPlace(person) : null,
      slot: _slot ?? DeliverySlot(kind: SlotKind.express, start: now, end: now),
      method: _method,
      payWith: _payWith,
      rxSeen: view.needsRx && bill.rxSeen,
      patient: patient?.name ?? '',
      doctor: view.needsRx ? _doctor.text.trim() : '',
      note: _note,
      packed: _packed,
    );
  }

  Future<void>? _send(BillView view, AppUser? person, Address? saved, Money? payWith) {
    _payWith = payWith;
    final sent = _sender.of(ref.read(counterBillProvider));
    if (sent == null && !_isComplete(view, isNewPlace: saved == null)) return null;
    return _hand(sent?.order ?? _write(view, person, saved));
  }

  _Seen get _seen => (view: ref.read(billViewProvider), person: ref.read(billCustomerProvider));

  /// Whether somebody still looks at this page. It is not while it is on its way out.
  bool get _isHere => mounted && (ModalRoute.of(context)?.isActive ?? false);

  Future<void> _hand(HomeOrder order) async {
    final app = Navigator.of(context, rootNavigator: true), seen = _seen;
    FocusManager.instance.primaryFocus?.unfocus();
    final Order placed;
    try {
      placed = await _sender.send(order);
    } on Object {
      if (_isHere) {
        // It may have turned up by itself while we waited for the answer.
        if (_lookForIt(ref.read(ordersProvider))) return;
        rethrow;
      }
      Haptics.error();
      final name = seen.person?.name ?? order.address?.recipient ?? '';
      return _tellElsewhere(
        app,
        'The order for ${firstNameOf(name)} needs another look',
        icon: Icons.priority_high_rounded,
        action: 'Check it',
        onAction: () => openSendHome(app.context),
      );
    }
    if (_isHere) return _sayTheCode(placed, seen);
    _tellElsewhere(
      app,
      '${placed.number} for ${firstNameOf(placed.customer.name)} went through',
      icon: Icons.check_rounded,
      action: 'See the code',
      onAction: () =>
          app.push<void>(MaterialPageRoute(builder: (_) => SentHomeScreen(placed))).ignore(),
    );
  }

  /// For somebody who went on while the shop was still answering.
  static void _tellElsewhere(
    NavigatorState app,
    String words, {
    required IconData icon,
    required String action,
    required VoidCallback onAction,
  }) {
    if (!app.mounted) return;
    Toast.show(app.context, words, on: app.overlay, icon: icon, action: action, onAction: onAction);
  }

  /// After a lost answer the order may turn up by itself, once the connection is back.
  bool _lookForIt(List<Order> orders) {
    if (!_isHere) return false;
    final seen = _seen, order = _sender.foundIn(orders);
    if (order != null) _sayTheCode(order, seen);
    return order != null;
  }

  void _sayTheCode(Order order, _Seen seen) {
    _gone = seen;
    // Nothing may be left on top of this page, or that would be replaced.
    final here = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((route) => route == here)
      ..pushReplacement<void, void>(MaterialPageRoute(builder: (_) => SentHomeScreen(order)))
          .ignore();
  }

  Future<void> _askNote() async {
    final words = await askText(
      context,
      title: 'A note for the rider',
      hint: 'Which bell to ring, for example',
      confirm: 'Save the note',
      initial: _note,
      required: false,
      maxLength: 300,
      suggestions: const ['Call before you ring', 'Leave it with the guard'],
    );
    if (words != null && mounted) _change(() => _note = words);
  }

  // ── The page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(ordersProvider, (_, orders) => _lookForIt(orders))
      ..listen(counterBillProvider.select((b) => b.doctor), (_, doctor) {
        // They go with the prescription, when that was for somebody else.
        if (doctor.isEmpty) _doctor.clear();
      })
      ..watch(sentHomeProvider);
    final BillView view = _gone?.view ?? ref.watch(billViewProvider);
    if (view.isEmpty) {
      return AppPage(
        title: 'Send it home',
        children: [
          EmptyState(
            art: const Spot(SpotKind.basket),
            title: 'Nothing on the bill',
            body: 'Put what they want on the bill first, as for a sale over the counter.',
            action: 'Back to the bill',
            onAction: () => Navigator.pop(context),
          ),
        ],
      );
    }
    final shop = ref.watch(shopProvider), now = ref.watch(clockProvider)();
    final person = _gone == null ? ref.watch(billCustomerProvider) : _gone!.person;
    final cautions = _gone == null ? ref.watch(billCautionsProvider) : const <Caution>[];
    final family = person?.patients ?? const <Patient>[];
    final doors = person == null ? null : ref.watch(doorsOfProvider(person.id));
    final saved = doors?.value ?? const <Address>[];
    final door = _door == ''
        ? null
        : saved.where((a) => a.id == _door).firstOrNull ?? saved.firstOrNull;
    final bill = quote(
      shop: shop,
      items: [for (final l in view.lines) (product: l.product, qty: l.qty)],
      now: now,
      slot: _slot?.kind ?? SlotKind.express,
    ).bill;
    final notes = _method == PayMethod.cash ? notesFor(bill.payable) : const <Money>[];
    final payWith = notes.contains(_payWith) ? _payWith : null;
    final stays = [
      for (final l in view.lines)
        if (l.product.schedule.counterOnly) l.product,
    ];
    final short = view.short.toList();
    final sent = _sender.of(ref.watch(counterBillProvider));
    final isGoing = _gone != null || sent != null && !sent.isLost;
    // With the last packs it may be the order itself that took them.
    final fix = sent != null
        ? null
        : stays.isNotEmpty
        ? ('Take ${stays.first.name} off', () => _bill.setQty(stays.first, 0))
        : short.isNotEmpty
        ? (
            'Go on with what is there',
            () {
              for (final l in short) {
                _bill.setQty(l.product, l.stock);
              }
            },
          )
        : null;
    var turn = 0;
    return LeaveGuard(
      fields: [_street, _landmark],
      dirty: () =>
          sent == null && (_street.text.trim().isNotEmpty || _landmark.text.trim().isNotEmpty),
      child: Form(
        key: _form,
        child: AppPage(
          title: 'Send it home',
          subtitle: '${packs(view.units)} from the bill',
          bottom: fix == null
              ? CapsuleButton(
                  label: 'Send it',
                  trailing: '${bill.total}',
                  celebrate: false,
                  onPressed: () => _send(view, person, door, payWith),
                )
              : CapsuleButton(label: fix.$1, celebrate: false, onPressed: fix.$2),
          children: [
            AbsorbPointer(
              absorbing: isGoing,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Part(
                    fix == null
                        ? null
                        : NoticePanel(
                            icon: Icons.front_hand_rounded,
                            title: stays.isNotEmpty
                                ? '${joinWords([for (final p in stays) p.name])} stays in the shop'
                                : 'Not enough on the shelf',
                            text: stays.isNotEmpty
                                ? 'It may only be handed over here, not at a door.'
                                : [
                                    for (final l in short)
                                      l.stock == 0
                                          ? '${l.product.name} just sold out.'
                                          : 'Only ${l.stock} of ${l.product.name} left.',
                                  ].join(' '),
                          ),
                  ),
                  Part(
                    sent == null || isGoing
                        ? null
                        : const NoticePanel(
                            icon: Icons.wifi_off_rounded,
                            title: 'No answer yet',
                            text:
                                'It may have gone through. Send it again: it is never sent twice.',
                          ),
                  ),
                  Arrive(index: turn++, child: _who(person, now)),
                  const SizedBox(height: Gap.l),
                  Part(
                    cautions.isEmpty && familyAllergies(family).isEmpty
                        ? null
                        : CautionList(cautions: cautions, family: family),
                  ),
                  const SizedBox(height: Gap.s),
                  Arrive(index: turn++, child: _where(person, doors, door, shop)),
                  const SizedBox(height: Gap.xl),
                  Arrive(index: turn++, child: _when(shop, now, door)),
                  const SizedBox(height: Gap.xl),
                  Arrive(index: turn++, child: _pay(notes, payWith, bill)),
                  const SizedBox(height: Gap.xl),
                  Part(view.needsRx ? _prescription(view) : null, gap: Gap.xl),
                  Arrive(
                    index: turn++,
                    child: PanelGroup(
                      children: [
                        SwitchRow(
                          icon: Icons.shopping_bag_outlined,
                          title: 'Already packed',
                          subtitle: _packed
                              ? 'Riders hear of it as soon as you send it'
                              : 'It goes to the orders to pack',
                          value: _packed,
                          onChanged: (on) => _change(() => _packed = on),
                        ),
                        PanelRow(
                          icon: Icons.edit_note_rounded,
                          title: _note.isEmpty ? 'Add a note for the rider' : 'For the rider',
                          subtitle: _note.isEmpty ? null : _note,
                          onTap: _askNote,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gap.l),
                  Arrive(
                    index: turn++,
                    child: BillPanel(bill: bill, live: true, brief: true),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _who(AppUser? person, DateTime now) {
    final lastHere = ref.watch(lastHereProvider);
    final found = person != null
        ? const <AppUser>[]
        : findRegulars(ref.watch(regularsProvider), _typed, lastHere: lastHere, most: 3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Who is it for?'),
        const SizedBox(height: Gap.m),
        Unfold(
          child: person != null
              ? Panel(
                  key: ValueKey(person.id),
                  padding: EdgeInsets.zero,
                  child: PanelRow(
                    leading: Landing(
                      _chosen,
                      child: ExcludeSemantics(
                        child: Avatar(name: person.name, tint: person.tint, size: 42),
                      ),
                    ),
                    title: person.name,
                    subtitle: phoneLabel(person.phone),
                    trailing: RoundButton(
                      icon: Icons.close_rounded,
                      label: 'Not for ${firstNameOf(person.name)}',
                      onTap: _somebodyElse,
                    ),
                  ),
                )
              : Column(
                  key: const ValueKey('typed'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppField(
                      controller: _name,
                      label: 'Name',
                      icon: Icons.person_rounded,
                      autofocus: _name.text.isEmpty,
                      capitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      maxLength: 60,
                      validator: (name) => name!.trim().isEmpty ? 'Ask for their name.' : null,
                      onChanged: _type,
                    ),
                    const SizedBox(height: Gap.m),
                    PhoneField(
                      controller: _phone,
                      label: 'Phone number',
                      textInputAction: TextInputAction.next,
                      onChanged: _type,
                    ),
                    LivingList(
                      items: found,
                      idOf: (person) => person.id,
                      gap: 0,
                      builder: (context, person) => PanelRow(
                        leading: Landing(
                          _listed(person),
                          child: ExcludeSemantics(
                            child: Avatar(name: person.name, tint: person.tint, size: 42),
                          ),
                        ),
                        title: person.name,
                        subtitle: [
                          phoneLabel(person.phone),
                          if (lastHere[person.id] case final at?)
                            'last here ${midSentence(dayLabel(at, now))}',
                        ].join(', '),
                        onTap: () => _choose(person),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _where(
    AppUser? person,
    AsyncValue<List<Address>>? doors,
    Address? door,
    ShopSettings shop,
  ) {
    final saved = doors?.value ?? const <Address>[];
    final looking = doors != null && doors.isLoading && !doors.hasValue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Where does it go?'),
        const SizedBox(height: Gap.m),
        Part(
          looking
              ? const SkeletonList(1)
              : doors != null && doors.hasError && saved.isEmpty
              ? NoticePanel(
                  icon: Icons.wifi_off_rounded,
                  title: 'Their saved places did not load',
                  text: 'Try again, or write down where it goes.',
                  action: 'Try again',
                  onAction: () => ref.invalidate(doorsOfProvider(person!.id)),
                )
              : saved.isEmpty
              ? null
              : PanelGroup(
                  children: [
                    for (final a in saved)
                      _choice(
                        a.icon,
                        a.title,
                        on: a.id == door?.id,
                        subtitle: '${a.oneLine}\n${_farWords(a, shop)}',
                        onTap: () => _door = a.id,
                      ),
                    _choice(
                      Icons.add_location_alt_outlined,
                      'Somewhere else',
                      on: door == null,
                      onTap: () => _door = '',
                    ),
                  ],
                ),
          gap: door == null && !looking ? Gap.m : 0,
        ),
        Unfold(child: door != null || looking ? null : _place(shop)),
      ],
    );
  }

  /// One of the places it can go to.
  Widget _choice(
    IconData icon,
    String title, {
    required bool on,
    required VoidCallback onTap,
    String? subtitle,
  }) => MergeSemantics(
    child: Semantics(
      selected: on,
      child: PanelRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        trailing: TickMark(on, size: 28),
        onTap: () => _change(onTap),
      ),
    ),
  );

  static String _farWords(Address a, ShopSettings shop) {
    final far = distanceLabel(shop.at.kmTo(a.at));
    return shop.delivers(a.at) ? '$far away' : '$far away, further than riders go';
  }

  /// A place that nobody has saved: what the rider needs to find it, and the pin on the map.
  Widget _place(ShopSettings shop) => Column(
    key: const ValueKey('place'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        controller: _street,
        label: 'House and street',
        icon: Icons.signpost_rounded,
        keyboardType: TextInputType.streetAddress,
        capitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        maxLength: 120,
        validator: (line) => line!.trim().isEmpty ? 'Ask for the house and the street.' : null,
        onChanged: (_) => _sender.forget(),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        controller: _landmark,
        label: 'Landmark, if there is one',
        hint: 'Opposite the playground',
        icon: Icons.park_rounded,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        maxLength: 120,
        onChanged: (_) => _sender.forget(),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        controller: _city,
        label: 'City',
        icon: Icons.location_city_rounded,
        capitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        maxLength: 60,
        validator: (city) => city!.trim().isEmpty ? 'Add the city.' : null,
        onChanged: (_) => _sender.forget(),
      ),
      const SizedBox(height: Gap.l),
      Shaker(
        key: _places,
        child: PinPlace(at: _at, shop: shop, missing: _pinMissing, isTheirs: true),
      ),
      const SizedBox(height: Gap.m),
      ClipRRect(
        borderRadius: Corner.large,
        child: SizedBox(
          height: 240,
          child: PlacePicker(
            // Next to the pharmacy, so that both can be seen.
            start: _at ?? GeoPoint(shop.at.lat + 0.0012, shop.at.lng - 0.0006),
            shop: shop.at,
            radiusKm: shop.radiusKm,
            findsMe: false,
            onChanged: (at) => _change(() {
              _at = at;
              _pinMissing = false;
            }),
          ),
        ),
      ),
    ],
  );

  Widget _when(ShopSettings shop, DateTime now, Address? door) {
    final to = door?.at ?? _at;
    // As the shop works it out for an order that is accepted at once, to five minutes. Roads
    // are about a third longer than a straight line.
    final minutes = to == null ? 0 : (etaMinutes(shop.at.kmTo(to) * 1.35) / 5).round() * 5;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('When?'),
        const SizedBox(height: Gap.m),
        Panel(
          padding: const EdgeInsets.only(top: Gap.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WhenPicker(
                shop: shop,
                now: now,
                slot: _slot,
                anytime: true,
                onChanged: (slot) => _change(() => _slot = slot),
              ),
              Unfold(
                child: _slot != null || to == null || !shop.delivers(to)
                    ? null
                    : Padding(
                        key: ValueKey(to),
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                        child: Text(
                          'About $minutes minutes, around '
                          '${clockLabel(now.add(Duration(minutes: minutes)))}',
                          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pay(List<Money> notes, Money? payWith, Bill bill) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('How do they pay?'),
      const SizedBox(height: Gap.m),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceChips<PayMethod>(
              wraps: true,
              options: [
                for (final m in const [PayMethod.cash, PayMethod.upi, PayMethod.card])
                  Choice(m, m.label, icon: m.icon),
              ],
              value: _method,
              onChanged: (m) => _change(() => _method = m),
            ),
            Unfold(
              child: notes.isEmpty
                  ? null
                  : Padding(
                      key: const ValueKey('notes'),
                      padding: const EdgeInsets.only(top: Gap.l),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: Gap.s,
                        children: [
                          Text('What will they pay with?', style: context.text.titleSmall),
                          ChoiceChips<Money?>(
                            wraps: true,
                            options: [
                              const Choice(null, 'The exact amount'),
                              for (final note in notes) Choice(note, '$note'),
                            ],
                            value: payWith,
                            onChanged: (note) => _change(() => _payWith = note),
                          ),
                          Unfold(
                            child: payWith == null
                                ? null
                                : Text(
                                    'The rider brings ${payWith - bill.payable} change.',
                                    key: ValueKey(payWith),
                                    style: context.text.bodySmall,
                                  ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _prescription(BillView view) {
    final seen = ref.watch(counterBillProvider.select((b) => b.rxSeen));
    final known = ref.watch(knownDoctorsProvider).keys.take(6);
    final names = [
      for (final l in view.lines)
        if (l.product.needsRx) l.product.name,
    ];
    void note({required bool seen}) {
      _bill.noteRx(
        seen: seen,
        doctor: _doctor.text,
        doctorAddress: ref.read(counterBillProvider).doctorAddress,
      );
      _change(() => _paperMissing = false);
    }

    return Shaker(
      key: _paper,
      child: Panel(
        padding: EdgeInsets.zero,
        color: _paperMissing ? context.pal.badSoft : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchRow(
              icon: Icons.description_outlined,
              title: 'I have seen the prescription',
              subtitle: '${joinWords(names)} may only be sold with one',
              value: seen,
              onChanged: (on) => note(seen: on),
            ),
            Unfold(
              child: !_paperMissing
                  ? null
                  : const Padding(
                      key: ValueKey('missing'),
                      padding: EdgeInsets.fromLTRB(18, 0, 18, 16),
                      child: FaultNote('Look at the prescription, then turn this on.'),
                    ),
            ),
            Unfold(
              child: !seen
                  ? null
                  : Padding(
                      key: const ValueKey('doctor'),
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: Gap.s,
                        children: [
                          AppField(
                            controller: _doctor,
                            label: 'Doctor',
                            icon: Icons.medical_information_outlined,
                            helper: 'It goes into the prescription register.',
                            capitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.done,
                            maxLength: 60,
                            onChanged: (_) => note(seen: true),
                          ),
                          if (known.isNotEmpty)
                            ChoiceChips<String>(
                              wraps: true,
                              value: _doctor.text.trim(),
                              onChanged: (name) {
                                _doctor.text = name;
                                note(seen: true);
                              },
                              options: [for (final name in known) Choice(name, name)],
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
