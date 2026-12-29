import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/backends.dart';
import '../../app/reveal.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import '../common/account_rules.dart';
import '../common/layout.dart' show lineWidth, widestWord;
import '../common/opening_shop.dart';
import '../common/role_switch.dart';
import 'widgets/closed_account.dart';
import 'widgets/rest_of_page.dart';
import 'widgets/role_stage.dart';
import 'widgets/sign_in_frame.dart';

/// The way in. In the demo people pick one of its five roles. A real pharmacy knows who somebody is
/// by their number, so there it is a form.
class SignInScreen extends ConsumerWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(backendProvider).isDemo ? const _LoginAs() : const _AtThePharmacy();
}

// ── The demo ────────────────────────────────────────────────────────────────

/// What each of the five roles does. Where a line is too short for that, it breaks at the one place
/// that looks well.
const _does = {
  Role.customer: 'Order\u00A0medicines',
  Role.shopkeeper: 'Manage\u00A0orders and\u00A0stock',
  Role.rider: 'Deliver\u00A0orders',
  Role.admin: 'Manage\u00A0everything',
  Role.support: 'Help\u00A0customers',
};

/// The five roles, one capsule for each. They share the page among them, whatever its height.
class _LoginAs extends ConsumerWidget {
  const _LoginAs();

  static const _gap = 14.0;

  /// How wide the emblems may get. On the smallest phones the page scrolls instead of making them
  /// any smaller, and on a tablet the capsules stay capsules.
  static const _least = 76.0, _most = 168.0;

  /// An emblem of this size still fills its capsule.
  static const _fine = 96.0;

  /// The width of the emblems in capsules with room for [tall] ones. They leave all the words on one
  /// line, or where that would make them too small, all but the longest.
  static double _art(BuildContext context, double width, double tall) {
    final style = context.text.bodyMedium!, scaler = MediaQuery.textScalerOf(context);
    double beside(double Function(String words, TextStyle style, TextScaler scaler) wide) =>
        RoleCapsule.lineIn(width, art: 0) -
        _does.values.map((does) => wide(does, style, scaler)).reduce(math.max) -
        1;
    final onOneLine = beside(lineWidth);
    return math.min(tall, onOneLine < _fine ? beside(widestWord) : onOneLine).clamp(_least, _most);
  }

  Future<void> _choose(BuildContext context, WidgetRef ref, Role role) async {
    if (await mayEnter(context, ref, role) && context.mounted) context.go(Paths.signInAs(role));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(backendsProvider).own;
    return AppPage(
      title: 'Login as',
      bottom: own == null
          ? null
          : CapsuleButton(
              label: 'Back to ${own.name}',
              icon: Icons.storefront_rounded,
              tone: ButtonTone.soft,
              celebrate: false,
              onPressed: () => moveTo(context, ref, own).ignore(),
            ),
      slivers: [
        RestOfPage(
          builder: (context, room) {
            final share = (room.height + _gap) / _does.length - _gap;
            final art = _art(context, room.width, share - RoleCapsule.heightFor(0));
            return IntrinsicHeight(
              child: Column(
                spacing: _gap,
                children: [
                  for (final (i, MapEntry(key: role, value: does)) in _does.entries.indexed)
                    // All of them get as tall as the one with the most words.
                    Expanded(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: share.clamp(0, RoleCapsule.heightFor(_most)),
                        ),
                        child: Arrive(
                          index: i,
                          child: RoleFlight(
                            role: role,
                            child: RoleCapsule(
                              role: role,
                              title: role.label,
                              // Very large words have to break wherever they can.
                              subtitle: context.roomy ? does : does.replaceAll('\u00A0', ' '),
                              art: art,
                              onTap: () => unawaited(_choose(context, ref, role)),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

// ── A real pharmacy ─────────────────────────────────────────────────────────

/// The form of a real pharmacy. Its server wants a password, so there is one more field than in the
/// demo.
class _AtThePharmacy extends ConsumerStatefulWidget {
  const _AtThePharmacy();

  @override
  ConsumerState<_AtThePharmacy> createState() => _AtThePharmacyState();
}

class _AtThePharmacyState extends ConsumerState<_AtThePharmacy> {
  final _form = GlobalKey<FormState>();
  final _button = GlobalKey();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _refused = Refusals();

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  /// A refusal is about both fields together, so it ends as soon as either of them changes.
  void _phoneChanged(String _) {
    if (_refused.isEmpty) return;
    _refused.clear();
    _form.currentState!.validate();
  }

  Future<void> _signIn() async {
    final host = RevealHost.of(context);
    if (host.busy || !checkForm(_form)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final pal = context.pal;
    final backends = ref.read(backendsProvider);
    try {
      await host.doors(
        from: globalRect(_button.currentContext!),
        a: pal.primary,
        b: pal.accent,
        work: () => backends.signIn(_phone.text, _password.text),
      );
      TextInput.finishAutofillContext();
    } on Object catch (error) {
      if (!mounted) return;
      // The next key press replaces what did not work.
      _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
      _refused.show(context, error, form: _form, fields: {AccountField.password: _password});
    }
  }

  /// Leads to the demo. Without a pharmacy of its own the app has no way back from there, so it asks
  /// first.
  Future<void> _tryDemo(String name) async {
    if (ref.read(backendsProvider).own == null) {
      final sure = await askFirst(
        context,
        title: 'Leave $name?',
        body: 'This app cannot connect to it again.',
        confirm: 'Try the demo',
        cancel: 'Stay',
        danger: true,
      );
      if (!sure || !mounted) return;
    }
    await moveTo(context, ref, null);
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(settingsProvider.select((s) => s.serverName));
    return Form(
      key: _form,
      child: AutofillGroup(
        child: SignInFrame(
          art: (context, room) => FittedBox(child: OpeningShop(name: name)),
          action: CapsuleButton(
            label: 'Try the demo',
            tone: ButtonTone.soft,
            small: true,
            expand: false,
            celebrate: false,
            onPressed: () => unawaited(_tryDemo(name)),
          ),
          children: [
            MobileField(
              controller: _phone,
              textInputAction: TextInputAction.next,
              onChanged: _phoneChanged,
            ),
            const SizedBox(height: Gap.m),
            PasswordField(
              controller: _password,
              helper: 'Forgot it? Ask the pharmacy',
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => unawaited(_signIn()),
              validator: (typed) => _refused.check(
                AccountField.password,
                typed,
                (typed) => typed!.isEmpty ? 'Enter your password' : null,
              ),
            ),
            const SizedBox(height: Gap.l),
            CapsuleButton(key: _button, label: 'Sign in', celebrate: false, onPressed: _signIn),
            const SizedBox(height: Gap.m),
            CapsuleButton(
              label: 'Create account',
              tone: ButtonTone.soft,
              celebrate: false,
              onPressed: () => context.push(Paths.signUp),
            ),
          ],
        ),
      ),
    );
  }
}
