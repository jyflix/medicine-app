import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/account_rules.dart';
import '../common/leave_guard.dart';
import '../common/vehicle_fields.dart';

/// Your name and how to reach you, and for riders what they ride.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    // Nobody is here any more while the doors close on signing out.
    return me == null ? const AppPage(title: 'Profile') : _ProfileForm(me);
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm(this.me);

  final AppUser me;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.me.name);
  late final _phone = TextEditingController(text: phoneLabel(widget.me.phone));
  late final _email = TextEditingController(text: widget.me.email);
  late final _plate = TextEditingController(text: widget.me.rider?.plate);
  late final _licence = TextEditingController(text: widget.me.rider?.licenceNo);
  late final ValueNotifier<VehicleType?> _vehicle = ValueNotifier(widget.me.rider?.vehicle);
  late final _fields = [_name, _phone, _email, _plate, _licence, _vehicle];
  late final _typed = Listenable.merge(_fields);
  final _refused = Refusals();

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  bool get _personChanged {
    final me = widget.me;
    return _name.text.trim() != me.name ||
        phoneKey(_phone.text) != phoneKey(me.phone) ||
        _email.text.trim() != (me.email ?? '');
  }

  bool get _vehicleChanged {
    final now = widget.me.rider;
    return now != null &&
        (_vehicle.value != now.vehicle ||
            _plate.text.trim() != now.plate ||
            _licence.text.trim() != now.licenceNo);
  }

  bool get _changed => _personChanged || _vehicleChanged;

  Future<void> _save() async {
    if (!checkForm(_form)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final api = ref.read(apiProvider);
    try {
      if (_personChanged) {
        await api.updateProfile(
          name: _name.text.trim(),
          phone: _phone.text.trim(),
          email: _email.text.trim(),
        );
      }
      if (_vehicleChanged) {
        await api.updateVehicle(
          _vehicle.value!,
          plate: _plate.text.trim(),
          licenceNo: _licence.text.trim(),
        );
      }
    } on Object catch (error) {
      if (!mounted) return;
      _refused.show(
        context,
        error,
        form: _form,
        fields: {AccountField.name: _name, AccountField.phone: _phone, AccountField.email: _email},
      );
      return;
    }
    if (!mounted) return;
    Haptics.success();
    Toast.show(context, 'Saved', tone: Tone.good);
    popIfOnTop(context);
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    return LeaveGuard(
      fields: _fields,
      dirty: () => _changed,
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: AppPage(
            title: 'Profile',
            bottom: ListenableBuilder(
              listenable: _typed,
              builder: (context, _) => CapsuleButton(
                label: 'Save',
                celebrate: false,
                onPressed: _changed ? _save : null,
              ),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.s),
                child: Center(
                  child: ListenableBuilder(
                    listenable: _name,
                    builder: (context, _) => Avatar(name: _name.text, tint: me.tint, size: 112),
                  ),
                ),
              ),
              // In one piece: a page only builds what is in sight, and a form only checks fields
              // that are there.
              Column(
                children: [
                  AppField(
                    label: 'Full name',
                    icon: Icons.person_rounded,
                    controller: _name,
                    capitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    maxLength: AccountRules.longestName,
                    validator: (typed) =>
                        _refused.check(AccountField.name, typed, AccountRules.name),
                  ),
                  const SizedBox(height: Gap.m),
                  ListenableBuilder(
                    listenable: _phone,
                    builder: (context, _) => PhoneField(
                      controller: _phone,
                      // Only news for whoever is about to change it.
                      helper: phoneKey(_phone.text) == phoneKey(me.phone)
                          ? null
                          : 'You will sign in with this number',
                      textInputAction: TextInputAction.next,
                      validator: (typed) =>
                          _refused.check(AccountField.phone, typed, PhoneField.check),
                    ),
                  ),
                  const SizedBox(height: Gap.m),
                  AppField(
                    label: 'Email (optional)',
                    icon: Icons.alternate_email_rounded,
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.email],
                    maxLength: AccountRules.longestEmail,
                    validator: (typed) =>
                        _refused.check(AccountField.email, typed, AccountRules.email),
                  ),
                  if (me.role == Role.rider) ...[
                    const SizedBox(height: Gap.xl),
                    ValueListenableBuilder(
                      valueListenable: _vehicle,
                      builder: (context, vehicle, _) => VehicleFields(
                        vehicle: vehicle ?? VehicleType.scooter,
                        onVehicle: (vehicle) => _vehicle.value = vehicle,
                        plate: _plate,
                        licence: _licence,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
