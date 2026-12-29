import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/account_rules.dart';
import '../common/vehicle_fields.dart';
import 'widgets/accept_terms.dart';

/// Making an account. One page for everybody: the tab decides whose colours it wears, and
/// what else it has to ask.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _button = GlobalKey();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _invite = TextEditingController();
  final _plate = TextEditingController();
  final _licence = TextEditingController();
  final _refused = Refusals();
  Role _role = Role.customer;
  VehicleType _vehicle = VehicleType.scooter;
  bool _acceptsTerms = false;

  @override
  void dispose() {
    for (final text in [_name, _phone, _email, _password, _invite, _plate, _licence]) {
      text.dispose();
    }
    super.dispose();
  }

  Future<void> _signUp() async {
    final host = RevealHost.of(context);
    if (host.busy || !checkForm(_form)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final pal = Pal.of(_role, Theme.of(context).brightness);
    final backend = ref.read(backendProvider);
    final rides = _role == Role.rider && _vehicle != VehicleType.bicycle;
    final form = SignUp(
      name: _name.text,
      phone: _phone.text,
      email: _email.text,
      password: _password.text,
      role: _role,
      vehicle: _vehicle,
      plate: rides ? _plate.text : '',
      licenceNo: rides ? _licence.text : '',
      referralCode: _role == Role.customer ? _invite.text : '',
      acceptsTerms: _acceptsTerms,
    );
    try {
      await host.doors(
        from: globalRect(_button.currentContext!),
        a: pal.primary,
        b: pal.accent,
        work: () => backend.signUp(form),
      );
      TextInput.finishAutofillContext();
    } on Object catch (error) {
      if (!mounted) return;
      _refused.show(
        context,
        error,
        form: _form,
        fields: {
          AccountField.name: _name,
          AccountField.phone: _phone,
          AccountField.email: _email,
          AccountField.newPassword: _password,
          if (_role == Role.customer) AccountField.invite: _invite,
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedTheme(
    data: buildTheme(_role, Theme.of(context).brightness),
    duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
    curve: Motion.out,
    child: Form(
      key: _form,
      child: AutofillGroup(
        child: AppPage(
          title: 'New account',
          bottom: CapsuleButton(
            key: _button,
            label: switch (_role) {
              Role.shopkeeper => 'Apply as shop staff',
              Role.rider => 'Apply as a rider',
              _ => 'Create account',
            },
            celebrate: false,
            onPressed: _signUp,
          ),
          children: [
            CapsuleTabs(
              options: const [
                Choice(Role.customer, 'Customer'),
                Choice(Role.shopkeeper, 'Shop staff'),
                Choice(Role.rider, 'Rider'),
              ],
              value: _role,
              onChanged: (role) => setState(() => _role = role),
            ),
            _About(_role),
            // In one piece: a page only builds what is in sight, and a form only checks fields that
            // are there.
            _fields(),
          ],
        ),
      ),
    ),
  );

  Widget _fields() => Column(
    children: [
      AppField(
        label: 'Full name',
        icon: Icons.person_rounded,
        controller: _name,
        capitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        maxLength: AccountRules.longestName,
        validator: (typed) => _refused.check(AccountField.name, typed, AccountRules.name),
      ),
      const SizedBox(height: Gap.m),
      PhoneField(
        controller: _phone,
        helper: 'You sign in with this number',
        textInputAction: TextInputAction.next,
        validator: (typed) => _refused.check(AccountField.phone, typed, PhoneField.check),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Email, if you like',
        icon: Icons.alternate_email_rounded,
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.email],
        maxLength: AccountRules.longestEmail,
        validator: (typed) => _refused.check(AccountField.email, typed, AccountRules.email),
      ),
      const SizedBox(height: Gap.m),
      PasswordField(
        controller: _password,
        label: 'Choose a password',
        helper: AccountRules.passwordAdvice,
        isNew: true,
        textInputAction: _role == Role.shopkeeper ? TextInputAction.done : TextInputAction.next,
        validator: (typed) =>
            _refused.check(AccountField.newPassword, typed, AccountRules.newPassword),
      ),
      Unfold(
        child: switch (_role) {
          Role.customer => Padding(
            key: const ValueKey(Role.customer),
            padding: const EdgeInsets.only(top: Gap.m),
            child: AppField(
              label: 'Invite code, if you have one',
              icon: Icons.card_giftcard_rounded,
              controller: _invite,
              keyboardType: TextInputType.visiblePassword,
              capitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              validator: (typed) => _refused.check(AccountField.invite, typed),
            ),
          ),
          Role.rider => Padding(
            key: const ValueKey(Role.rider),
            padding: const EdgeInsets.only(top: Gap.xl),
            child: VehicleFields(
              vehicle: _vehicle,
              onVehicle: (vehicle) => setState(() => _vehicle = vehicle),
              plate: _plate,
              licence: _licence,
            ),
          ),
          _ => null,
        },
      ),
      const SizedBox(height: Gap.xl),
      AcceptTerms(onChanged: (accepts) => _acceptsTerms = accepts),
    ],
  );
}

/// What this kind of account is for, and what happens after signing up.
class _About extends StatefulWidget {
  const _About(this.role);

  final Role role;

  @override
  State<_About> createState() => _AboutState();
}

class _AboutState extends State<_About> with SingleTickerProviderStateMixin {
  late final _scene = AnimationController(vsync: this, duration: Motion.scene);

  @override
  void didUpdateWidget(_About old) {
    super.didUpdateWidget(old);
    if (old.role != widget.role && !Motion.reduced(context)) unawaited(_scene.forward(from: 0));
  }

  @override
  void dispose() {
    _scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (does, then) = switch (widget.role) {
      Role.shopkeeper => (
        'Check prescriptions and pack orders',
        'You can start once an admin of the pharmacy has approved you.',
      ),
      Role.rider => (
        'Pick up and deliver orders',
        'You can start once an admin of the pharmacy has approved you.',
      ),
      _ => ('Order medicines and follow them home', 'You can start right away.'),
    };
    return Row(
      children: [
        // Very large words need the room more than the picture does.
        if (context.roomy) ...[
          AnimatedBuilder(
            animation: _scene,
            builder: (context, _) => Swap(
              child: RoleEmblem(key: ValueKey(widget.role), widget.role, size: 84, t: _scene.value),
            ),
          ),
          const SizedBox(width: Gap.l),
        ],
        Expanded(
          child: Swap(
            alignment: Alignment.centerLeft,
            child: Column(
              key: ValueKey(widget.role),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(does, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(then, style: context.text.bodySmall),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
