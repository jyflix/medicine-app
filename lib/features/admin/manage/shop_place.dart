import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import 'pin_map.dart';
import 'places.dart';
import 'settings_draft.dart' show SettingsRules;

/// Asks where the shop stands. The ground moves under its pin, and the delivery area comes
/// along. Completes with null when nothing was chosen.
Future<GeoPoint?> pickShopPlace(BuildContext context, ShopSettings shop) => showAppSheet<GeoPoint>(
  context,
  title: 'Where is the shop?',
  tall: true,
  builder: (_) => _ShopPlace(start: shop.onTheMap ? shop.at : null, radiusKm: shop.radiusKm),
);

/// Asks for the address in words, once the place is known. Completes with null when there is
/// no answer.
Future<String?> askShopAddress(BuildContext context) =>
    showAppSheet<String>(context, title: 'And the address?', builder: (_) => const _ShopAddress());

class _ShopAddress extends StatefulWidget {
  const _ShopAddress();

  @override
  State<_ShopAddress> createState() => _ShopAddressState();
}

class _ShopAddressState extends State<_ShopAddress> {
  final _form = GlobalKey<FormState>(), _address = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _done() {
    if (checkForm(_form)) Navigator.pop(context, _address.text.trim());
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.l,
      children: [
        AppField(
          label: 'Address',
          hint: 'House, street, area and town',
          helper: 'It stands on every bill.',
          icon: Icons.place_rounded,
          controller: _address,
          autofocus: true,
          capitalization: TextCapitalization.words,
          maxLines: 3,
          maxLength: 200,
          validator: SettingsRules.address,
        ),
        CapsuleButton(label: 'Save', celebrate: false, onPressed: _done),
      ],
    ),
  );
}

class _ShopPlace extends StatefulWidget {
  const _ShopPlace({required this.start, required this.radiusKm});

  final GeoPoint? start;
  final double radiusKm;

  @override
  State<_ShopPlace> createState() => _ShopPlaceState();
}

class _ShopPlaceState extends State<_ShopPlace> {
  final _map = GlobalKey<PinMapState>(), _form = GlobalKey<FormState>();

  /// Where the pin stands, or is going to. Null as long as nobody knows where to begin.
  late GeoPoint? _spot = widget.start;
  bool _finding = false;

  /// Somebody who is not at the shop takes its place from another map.
  bool _copying = false;

  /// What stood in the field before the last change.
  String _before = '';

  void _goTo(GeoPoint place) {
    setState(() => _spot = place);
    _map.currentState?.flyTo(place);
  }

  Future<void> _findMe() async {
    if (_finding) return;
    setState(() => _finding = true);
    final here = await whereAmI(
      context,
      spot: 'the shop',
      instead: 'take the place from another map',
    );
    if (!mounted) return;
    setState(() => _finding = false);
    if (here != null) _goTo(here.at);
  }

  void _onTyped(String text) {
    // Several letters at once were pasted, so nothing more is coming.
    final whole = _newLetters(_before, text) > 3, place = placeIn(text);
    _before = text;
    if (place != null) _goTo(place);
    if (!whole) return;
    place == null ? checkForm(_form) : FocusManager.instance.primaryFocus?.unfocus();
  }

  /// How many letters came in between what is the same at both ends.
  static int _newLetters(String before, String after) {
    final most = math.min(before.length, after.length);
    var head = 0, tail = 0;
    while (head < most && before[head] == after[head]) {
      head++;
    }
    while (tail < most - head &&
        before[before.length - 1 - tail] == after[after.length - 1 - tail]) {
      tail++;
    }
    return after.length - head - tail;
  }

  static String? _check(String? text) => placeIn(text!) != null
      ? null
      : text.contains('://')
      ? 'This link does not say where. Copy the coordinates, like 12.9716, 77.5946.'
      : 'Two numbers say where it is, like 12.9716, 77.5946.';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final words = MediaQuery.textScalerOf(context).scale(10) / 10;
      // The map gets the room that is left, so the first line only stands where there is
      // plenty. On a small phone the keyboard does not even leave enough for the map.
      final tight = box.maxHeight < 270 + 160 * words;
      final typing = tight && _copying, hidden = typing && box.maxHeight < 320;
      return MediaQuery.withClampedTextScaling(
        maxScaleFactor: tight ? 1.3 : double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!tight)
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.m),
                child: Text(
                  _spot == null
                      ? 'Stand in the shop, and let the phone find it.'
                      : 'Move the map until the pin stands at the door. Riders start from here.',
                  style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                ),
              ),
            if (!hidden)
              Expanded(
                key: const ValueKey('map'),
                child: ClipRRect(
                  borderRadius: Corner.medium,
                  child: PinMap(
                    key: _map,
                    start: _spot,
                    radiusKm: widget.radiusKm,
                    onMoved: (spot) => _spot = spot,
                    button: typing
                        ? null
                        : MapPill(
                            icon: Icons.my_location_rounded,
                            label: 'Use my location',
                            busy: _finding,
                            onTap: _findMe,
                          ),
                  ),
                ),
              ),
            Flexible(
              key: const ValueKey('below'),
              flex: hidden ? 1 : 0,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Unfold(child: _copying ? _coordinates() : null),
                    _copying ? const SizedBox(height: Gap.m) : _otherMap(context),
                  ],
                ),
              ),
            ),
            _button(),
          ],
        ),
      );
    },
  );

  Widget _button() => _spot == null
      ? CapsuleButton(
          key: const ValueKey('find'),
          label: 'Use my location',
          icon: Icons.my_location_rounded,
          celebrate: false,
          onPressed: _findMe,
        )
      : CapsuleButton(
          key: const ValueKey('here'),
          label: 'The shop is here',
          onPressed: () => Navigator.pop(context, _spot),
        );

  Widget _otherMap(BuildContext context) => Pressable(
    onTap: () => setState(() => _copying = true),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, Gap.m, 0, Gap.m),
        child: Text(
          'Not there? Take it from another map',
          textAlign: TextAlign.center,
          style: context.text.labelMedium!.copyWith(color: context.pal.primaryText),
        ),
      ),
    ),
  );

  Widget _coordinates() => Padding(
    padding: const EdgeInsets.only(top: Gap.m),
    child: Form(
      key: _form,
      child: AppField(
        label: 'Coordinates',
        hint: '12.9716, 77.5946',
        helper: 'Copy them from another map app.',
        icon: Icons.content_paste_rounded,
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        validator: _check,
        onChanged: _onTyped,
        onSubmitted: (_) => checkForm(_form),
      ),
    ),
  );
}
