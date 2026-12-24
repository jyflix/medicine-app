import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../app/backends.dart';
import '../../app/reveal.dart';
import '../../core/backend/local_backend.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import 'connect_sheet.dart';
import 'widgets/account_rules.dart';
import 'widgets/demo_restart.dart';
import 'widgets/keep_in_view.dart';
import 'widgets/opening_shop.dart';
import 'widgets/role_door.dart';

/// The way in. In the demo you look around: pick a role and its capsule becomes the doors to
/// that role's home. Connected to a real pharmacy it is a form.
class SignInScreen extends ConsumerWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(backendProvider).isDemo ? const _LookAround() : const _AtThePharmacy();
}

// ── The demo ────────────────────────────────────────────────────────────────

const _roles = {
  Role.customer: ('Customer', 'Order medicines and follow them home'),
  Role.shopkeeper: ('Shopkeeper', 'Check prescriptions and pack orders'),
  Role.rider: ('Rider', 'Pick up and deliver'),
  Role.admin: ('Admin', 'Run the whole pharmacy'),
  Role.support: ('Support', 'Help customers'),
};

class _LookAround extends ConsumerStatefulWidget {
  const _LookAround();

  @override
  ConsumerState<_LookAround> createState() => _LookAroundState();
}

class _LookAroundState extends ConsumerState<_LookAround> {
  /// The one that was tapped, from waking up until its doors have opened.
  Role? _chosen;
  bool _melting = false;
  bool _typing = false;

  Future<void> _enter(Role role, BuildContext capsule) async {
    if (_chosen != null) return;
    if (_whyNot(role) case final fault?) return _explain(role, fault);
    setState(() => _chosen = role);
    if (!Motion.reduced(context)) {
      await Future<void>.delayed(RoleDoor.waking);
      if (!mounted) return;
      setState(() => _melting = true);
      await Future<void>.delayed(RoleDoor.melts);
    }
    if (!mounted || !capsule.mounted) return;
    final pal = Pal.of(role, context.pal.brightness);
    // Not enterRole: its doors have the colours the other way round, and this capsule must
    // not seem to swap sides while it grows.
    await attempt(
      context,
      () => RevealHost.of(context).doors(
        from: globalRect(capsule),
        a: pal.accent,
        b: pal.primary,
        work: () => ref.read(backendProvider).signIn(demoLogins[role]!, demoPassword),
      ),
    );
    if (!mounted) return;
    setState(() {
      _chosen = null;
      _melting = false;
    });
  }

  /// People change things in the demo, and then a capsule no longer opens its account.
  AppFault? _whyNot(Role role) {
    final demo = ref.read(backendProvider);
    if (demo is! LocalBackend) return null;
    try {
      demo.engine.signIn(demoLogins[role]!, demoPassword);
      return null;
    } on AppFault catch (fault) {
      return fault;
    }
  }

  Future<void> _explain(Role role, AppFault fault) async {
    final who = 'the demo ${_roles[role]!.$1.toLowerCase()}';
    if (fault.code == 'blocked' && role != Role.admin) {
      Haptics.error();
      Toast.show(
        context,
        'An admin blocked $who. Step in as the admin to let them back in.',
        tone: Tone.warn,
        icon: Icons.lock_rounded,
        stay: const Duration(seconds: 5),
      );
      return;
    }
    await restartDemo(
      context,
      ref,
      title: 'This account has changed',
      body:
          'Somebody changed the phone number or password of $who, or closed the account. Sign in '
          'with the new details below, or start the demo again from its first day.',
    );
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Look around',
    children: [
      Text(
        'One demo pharmacy, five people in it. Step in as any of them.',
        style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
      ),
      for (final (i, MapEntry(key: role, value: (title, does))) in _roles.entries.indexed)
        Arrive(
          index: i,
          child: _SteppingBack(
            back: _chosen != null && _chosen != role,
            child: RoleDoor(
              role: role,
              title: title,
              subtitle: does,
              melting: _melting && _chosen == role,
              onTap: (capsule) => unawaited(_enter(role, capsule)),
            ),
          ),
        ),
      _SteppingBack(
        back: _chosen != null,
        child: Padding(
          padding: const EdgeInsets.only(top: Gap.s),
          child: PanelGroup(
            children: [
              KeepInView(
                child: Column(
                  children: [
                    PanelRow(
                      title: 'Sign in with a phone\u00A0number',
                      icon: Icons.phone_rounded,
                      onTap: () => setState(() => _typing = !_typing),
                      trailing: Springy(
                        target: _typing ? 0.5 : 0,
                        builder: (context, turn, child) =>
                            Transform.rotate(angle: turn * math.pi * 2, child: child),
                        child: Icon(Icons.expand_more_rounded, color: context.pal.muted),
                      ),
                    ),
                    Unfold(
                      child: _typing
                          ? const Padding(
                              key: ValueKey('form'),
                              padding: EdgeInsets.fromLTRB(18, Gap.xs, 18, 18),
                              child: _SignInForm(help: 'People who came with the demo use demo123'),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
              PanelRow(
                title: 'Create an account',
                icon: Icons.person_add_rounded,
                onTap: () => context.push(Paths.signUp),
              ),
              if (Backends.canConnect)
                PanelRow(
                  title: 'Connect to your pharmacy',
                  icon: Icons.storefront_rounded,
                  onTap: () => openConnectSheet(context, ref),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// What was not chosen makes room for what was.
class _SteppingBack extends StatelessWidget {
  const _SteppingBack({required this.back, required this.child});

  final bool back;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: back,
    child: Springy(
      target: back ? 1 : 0,
      builder: (context, away, child) => Opacity(
        opacity: (1 - 0.72 * away).clamp(0, 1),
        child: Transform.scale(scale: 1 - 0.06 * away, child: child),
      ),
      child: child,
    ),
  );
}

// ── A real pharmacy ─────────────────────────────────────────────────────────

class _AtThePharmacy extends ConsumerWidget {
  const _AtThePharmacy();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(settingsProvider.select((s) => s.serverName));
    // On a small phone, or with large words, the form needs the room.
    final roomy =
        MediaQuery.sizeOf(context).height > 700 && MediaQuery.textScalerOf(context).scale(1) < 1.4;
    return AppPage(
      title: 'Sign in',
      hero: roomy
          ? Padding(
              padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.l),
              child: Center(child: OpeningShop(name: name)),
            )
          : null,
      children: [
        const _SignInForm(help: 'Forgotten it? The pharmacy can set a new one.'),
        Padding(
          padding: const EdgeInsets.only(top: Gap.s),
          child: PanelGroup(
            children: [
              PanelRow(
                title: 'Create an account',
                subtitle: 'As a customer, shop staff or rider',
                icon: Icons.person_add_rounded,
                onTap: () => context.push(Paths.signUp),
              ),
              if (Backends.canConnect)
                PanelRow(
                  title: name,
                  subtitle: 'Change the pharmacy, or go back to the demo',
                  icon: Icons.storefront_rounded,
                  onTap: () => openConnectSheet(context, ref),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── The form ────────────────────────────────────────────────────────────────

class _SignInForm extends ConsumerStatefulWidget {
  const _SignInForm({required this.help});

  /// What to do without the password.
  final String help;

  @override
  ConsumerState<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends ConsumerState<_SignInForm> {
  final _form = GlobalKey<FormState>();
  final _button = GlobalKey();
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _refused = Refusals();

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  static String? _checkLogin(String? typed) => switch (typed!.trim()) {
    '' => 'Type your phone number or email.',
    final t when t.contains('@') => AccountRules.email(t),
    final t => PhoneField.check(t),
  };

  /// A refusal is about both fields together, so it no longer counts once either changes.
  void _loginChanged(String _) {
    if (_refused.isEmpty) return;
    _refused.clear();
    _form.currentState!.validate();
  }

  Future<void> _signIn() async {
    final host = RevealHost.of(context);
    if (host.busy || !checkForm(_form)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final pal = context.pal;
    final backend = ref.read(backendProvider);
    try {
      await host.doors(
        from: globalRect(_button.currentContext!),
        a: pal.primary,
        b: pal.accent,
        work: () => backend.signIn(_login.text.trim(), _password.text),
      );
      TextInput.finishAutofillContext();
    } on Object catch (error) {
      if (!mounted) return;
      // The next key press replaces what did not work.
      _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
      _refused.show(context, error, form: _form, fields: {AccountField.password: _password});
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: AutofillGroup(
      child: Column(
        children: [
          AppField(
            label: 'Phone number or email',
            icon: Icons.person_rounded,
            controller: _login,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username, AutofillHints.telephoneNumber],
            onChanged: _loginChanged,
            validator: _checkLogin,
          ),
          const SizedBox(height: Gap.m),
          PasswordField(
            controller: _password,
            helper: widget.help,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(_signIn()),
            validator: (typed) => _refused.check(
              AccountField.password,
              typed,
              (typed) => typed!.isEmpty ? 'Type your password.' : null,
            ),
          ),
          const SizedBox(height: Gap.l),
          CapsuleButton(key: _button, label: 'Sign in', celebrate: false, onPressed: _signIn),
        ],
      ),
    ),
  );
}
