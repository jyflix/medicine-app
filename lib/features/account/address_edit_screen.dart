import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/address_words.dart';
import '../common/leave_guard.dart';
import '../common/pin_place.dart';

/// Adds an address, or changes one: the map to put the pin on the door, and below it what
/// the rider needs to find it.
class AddressEditScreen extends ConsumerWidget {
  const AddressEditScreen({super.key, this.id});

  /// Null for a new address.
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final shop = ref.row(Col.settings, 'shop');
    if (me == null || shop == null) return const AppPage(title: 'Address');
    if (id == null) return _Editor(me: me, shop: shop);
    final address = ref.row(Col.addresses, id);
    if (address == null) return const _Gone();
    return _Editor(me: me, shop: shop, address: address);
  }
}

class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Address',
    children: [
      EmptyState(
        art: const Spot(SpotKind.map),
        title: 'This address is gone',
        body: 'It was deleted. Your other addresses are where you left them.',
        action: 'See your addresses',
        onAction: () => context.canPop() ? context.pop() : context.go(Paths.addresses),
      ),
    ],
  );
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.me, required this.shop, this.address});

  final AppUser me;
  final ShopSettings shop;

  /// Null when adding one.
  final Address? address;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _hint = GlobalKey<ShakerState>();

  late final Address? _before = widget.address;
  late final _first = _firstLabel();

  /// 'Home', 'Work', or empty for a name of their own.
  late String _label = _first;
  late final _name = TextEditingController(text: _first.isEmpty ? _before?.label ?? '' : '');
  late final _line1 = TextEditingController(text: _before?.line1);
  late final _line2 = TextEditingController(text: _before?.line2);
  late final _landmark = TextEditingController(text: _before?.landmark);
  late final _city = TextEditingController(text: _before?.city ?? _likelyCity());
  late final _pincode = TextEditingController(text: _before?.pincode);
  late final _recipient = TextEditingController(text: _before?.recipient ?? widget.me.name);
  late final _phone = TextEditingController(text: phoneLabel(_before?.phone ?? widget.me.phone));
  late final _fields = [_name, _line1, _line2, _landmark, _city, _pincode, _recipient, _phone];
  late final _started = [for (final f in _fields) f.text];

  /// Where the map opens. For a new address that is next to the pharmacy, so both pins show.
  late final GeoPoint _start =
      _before?.at ?? GeoPoint(widget.shop.at.lat + 0.0012, widget.shop.at.lng - 0.0006);

  /// Where the pin stands. Null until somebody has put it down.
  late GeoPoint? _at = _before?.at;

  /// Asked to save without a place.
  bool _missing = false;

  /// The map is being pushed about, so the form makes room for it.
  bool _moving = false;
  Offset? _finger;

  String _firstLabel() {
    if (_before case final old?) {
      return switch (old.label.trim().toLowerCase()) {
        'home' => 'Home',
        'work' => 'Work',
        _ => '',
      };
    }
    final taken = {for (final a in ref.read(addressesProvider)) a.label.toLowerCase()};
    return taken.contains('home') ? (taken.contains('work') ? '' : 'Work') : 'Home';
  }

  String _likelyCity() => ref.read(addressesProvider).firstOrNull?.city ?? widget.shop.city;

  bool get _dirty =>
      _label != _first ||
      _at != _before?.at ||
      [for (final f in _fields) f.text].indexed.any((f) => f.$2 != _started[f.$1]);

  @override
  void dispose() {
    _scroll.dispose();
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  void _follow(PointerEvent e) {
    final from = _finger;
    if (from == null || _moving || (e.position - from).distance < kTouchSlop) return;
    setState(() => _moving = true);
  }

  void _letGo(PointerEvent _) {
    _finger = null;
    if (_moving) setState(() => _moving = false);
  }

  void _landed(GeoPoint at) => setState(() {
    _at = at;
    _missing = false;
  });

  /// A place left at the pharmacy would send every order there.
  void _askForPlace() {
    Haptics.error();
    setState(() => _missing = true);
    _scroll.animateTo(0, duration: Motion.slow, curve: Motion.out).ignore();
    _hint.currentState?.play();
  }

  Future<void>? _save() {
    final at = _at;
    final complete = checkForm(_form);
    if (at == null) {
      _askForPlace();
      return null;
    }
    return complete ? _send(at) : null;
  }

  Future<void> _send(GeoPoint at) async {
    final saved = await ref
        .read(apiProvider)
        .saveAddress(
          Address(
            id: _before?.id ?? '',
            userId: widget.me.id,
            label: _label.isEmpty ? _name.text.trim() : _label,
            recipient: _recipient.text.trim(),
            phone: _phone.text.trim(),
            line1: _line1.text.trim(),
            line2: _line2.text.trim(),
            landmark: _landmark.text.trim(),
            city: _city.text.trim(),
            pincode: _pincode.text.trim(),
            at: at,
            isDefault: _before?.isDefault ?? false,
          ),
        );
    if (!mounted) return;
    // Someone who adds an address on the way to paying wants this order to go there.
    if (_before == null && !_openedFromList) {
      ref.read(cartProvider.notifier).change((c) => c.copyWith(addressId: () => saved.id));
    }
    if (!isOnTop(context)) return;
    context.canPop() ? context.pop(saved) : context.go(Paths.addresses);
  }

  /// Whether the page underneath is the list of addresses.
  bool get _openedFromList {
    final pages = GoRouter.of(context).routerDelegate.currentConfiguration.matches;
    return pages.length < 2 || pages[pages.length - 2].matchedLocation == Paths.addresses;
  }

  @override
  Widget build(BuildContext context) {
    final tall = (MediaQuery.sizeOf(context).height * 0.42).clamp(230.0, 440.0);
    return LeaveGuard(
      fields: _fields,
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: AppPage(
          title: _before == null ? 'New address' : 'Edit address',
          controller: _scroll,
          bottom: CapsuleButton(label: 'Save address', celebrate: false, onPressed: _save),
          hero: Springy(
            target: _moving ? 1 : 0,
            builder: (context, grown, map) => SizedBox(height: tall + 56 * grown, child: map),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    onPointerDown: (e) => _finger = e.position,
                    onPointerMove: _follow,
                    onPointerUp: _letGo,
                    onPointerCancel: _letGo,
                    child: PlacePicker(
                      start: _start,
                      shop: widget.shop.at,
                      radiusKm: widget.shop.radiusKm,
                      onChanged: _landed,
                      padding: const EdgeInsets.only(bottom: _lip),
                    ),
                  ),
                ),
                const Positioned(left: 0, right: 0, bottom: -1, height: _lip + 1, child: _Lip()),
              ],
            ),
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _UsedOnce(),
                const SizedBox(height: Gap.l),
                Shaker(
                  key: _hint,
                  child: PinPlace(at: _at, shop: widget.shop, missing: _missing),
                ),
                const SizedBox(height: Gap.xl),
                ..._place(context),
                const SizedBox(height: Gap.xl),
                ..._person(context),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// How far the page reaches up over the foot of the map.
  static const _lip = 26.0;

  List<Widget> _place(BuildContext context) {
    final city = AppField(
      label: 'City',
      controller: _city,
      maxLength: 60,
      capitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.addressCity],
      validator: (city) => city!.trim().isEmpty ? 'Add the city.' : null,
    );
    final pincode = AppField(
      label: 'PIN code',
      controller: _pincode,
      style: numberStyle(17, weight: FontWeight.w500),
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.postalCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      validator: _checkPincode,
    );
    // Two in a row would break long words at large text.
    final side = MediaQuery.textScalerOf(context).scale(16) < 21;
    return [
      ChoiceChips(
        value: _label,
        wraps: true,
        onChanged: (label) => setState(() => _label = label),
        options: [
          for (final label in const ['Home', 'Work', ''])
            Choice(label, label.isEmpty ? 'Other' : label, icon: iconOfPlace(label)),
        ],
      ),
      Unfold(
        child: _label.isNotEmpty
            ? null
            : Padding(
                key: const ValueKey('name'),
                padding: const EdgeInsets.only(top: Gap.m),
                child: AppField(
                  label: 'Name of this place',
                  hint: 'Amma, gym, second home',
                  icon: Icons.label_rounded,
                  controller: _name,
                  maxLength: 30,
                  capitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (name) =>
                      _label.isEmpty && name!.trim().isEmpty ? 'Give this place a name.' : null,
                ),
              ),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Flat, floor and building',
        icon: Icons.apartment_rounded,
        controller: _line1,
        maxLength: 120,
        keyboardType: TextInputType.streetAddress,
        capitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.streetAddressLine1],
        validator: (line) =>
            line!.trim().isEmpty ? 'Add a house or flat number and the building.' : null,
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Street and area',
        icon: Icons.signpost_rounded,
        controller: _line2,
        maxLength: 120,
        keyboardType: TextInputType.streetAddress,
        capitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.streetAddressLine2],
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Landmark, if there is one',
        hint: 'Opposite the playground',
        icon: Icons.park_rounded,
        controller: _landmark,
        maxLength: 120,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
      ),
      const SizedBox(height: Gap.m),
      if (side)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: city),
            const SizedBox(width: Gap.m),
            Expanded(flex: 5, child: pincode),
          ],
        )
      else ...[
        city,
        const SizedBox(height: Gap.m),
        pincode,
      ],
    ];
  }

  List<Widget> _person(BuildContext context) => [
    const SectionTitle('Who opens the door'),
    const SizedBox(height: Gap.m),
    AppField(
      label: 'Name',
      icon: Icons.person_rounded,
      controller: _recipient,
      maxLength: 60,
      capitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.name],
      validator: (name) => name!.trim().isEmpty ? 'Tell the rider whom to ask for.' : null,
    ),
    const SizedBox(height: Gap.m),
    PhoneField(
      label: 'Phone number for the rider',
      controller: _phone,
      textInputAction: TextInputAction.done,
    ),
  ];
}

/// A PIN code, the postal code of India, has six digits and never starts with a 0.
String? _checkPincode(String? pincode) => RegExp(r'^[1-9]\d{5}$').hasMatch(pincode ?? '')
    ? null
    : pincode!.length < 6
    ? 'A PIN code has 6 digits.'
    : 'Check this PIN code.';

/// What "Use my location" does. It stands right below that button, so everybody can read it before
/// the phone asks its own question.
class _UsedOnce extends StatelessWidget {
  const _UsedOnce();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (context.roomy) ...[
        // In line with the picture and the words of the place below.
        SizedBox(
          width: 46,
          child: Icon(Icons.my_location_rounded, size: 20, color: context.pal.primaryText),
        ),
        const SizedBox(width: 14),
      ],
      Expanded(
        child: Text(
          'Your location is used once, to put the pin at your door.',
          style: context.text.bodySmall,
        ),
      ),
    ],
  );
}

/// The top edge of the page, lying over the map like a sheet of paper.
class _Lip extends StatelessWidget {
  const _Lip();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.pal.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.sheet)),
      ),
    ),
  );
}
