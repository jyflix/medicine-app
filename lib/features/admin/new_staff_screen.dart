import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/account_rules.dart';
import '../common/button_row.dart';
import '../common/leave_guard.dart';
import '../staff/people_views.dart';
import 'widgets/joining.dart';
import 'widgets/new_password.dart';
import 'widgets/role_words.dart';

/// What somebody new needs to sign in for the first time.
typedef _Welcome = ({String name, Role role, String phone, String password});

/// Opens an account for somebody who works here. Once it is made, the form turns into a card
/// that can be handed over.
class NewStaffScreen extends ConsumerStatefulWidget {
  const NewStaffScreen({super.key});

  @override
  ConsumerState<NewStaffScreen> createState() => _NewStaffScreenState();
}

class _NewStaffScreenState extends ConsumerState<NewStaffScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _phone = TextEditingController();
  final _refusals = Refusals();
  late Role _role = switch (ref.read(peopleViewProvider)) {
    PeopleView.staff => Role.shopkeeper,
    _ => Role.rider,
  };
  _Welcome? _made;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final made = (
      name: _name.text.trim(),
      role: _role,
      phone: _phone.text,
      password: suggestPassword(),
    );
    try {
      await ref
          .read(apiProvider)
          .createStaff(
            name: made.name,
            phone: made.phone,
            role: made.role,
            password: made.password,
          );
    } on AppFault catch (fault) {
      if (!mounted) return;
      _refusals.show(
        context,
        fault,
        form: _form,
        fields: {AccountField.name: _name, AccountField.phone: _phone},
      );
      return;
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    Haptics.success();
    setState(() => _made = made);
  }

  void _another() => setState(() {
    _made = null;
    _name.clear();
    _phone.clear();
  });

  /// What to send to them.
  String _words(_Welcome made) => [
    'Welcome to ${ref.read(shopProvider).name}, ${made.name}.',
    ?ref.read(wayInProvider),
    'You can sign in as ${made.role.label.toLowerCase()} now.\n'
        'Mobile number: ${phoneLabel(made.phone)}\n'
        'Password: ${made.password}',
    'Change the password in your account after that.',
  ].join('\n\n');

  void _share(_Welcome made) => Share.text(
    context,
    _words(made),
    subject: 'Your account at ${ref.read(shopProvider).name}',
  ).ignore();

  Future<void> _copy(_Welcome made) async {
    await Clipboard.setData(ClipboardData(text: _words(made)));
    if (mounted) Toast.show(context, 'Copied', icon: Icons.copy_rounded);
  }

  @override
  Widget build(BuildContext context) {
    if (_made case final made?) return _done(made);
    return LeaveGuard(
      fields: [_name, _phone],
      dirty: () => _name.text.trim().isNotEmpty || _phone.text.trim().isNotEmpty,
      child: AppPage(
        title: 'Add staff',
        bottom: CapsuleButton(
          label: 'Create account',
          onPressed: () => checkForm(_form) ? _create() : null,
        ),
        children: [
          Form(
            key: _form,
            // In one piece, so that every field is there when the form is checked.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Roles(value: _role, onChanged: (role) => setState(() => _role = role)),
                const SizedBox(height: Gap.xl),
                AppField(
                  label: 'Full name',
                  icon: Icons.person_rounded,
                  controller: _name,
                  maxLength: AccountRules.longestName,
                  capitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (typed) =>
                      _refusals.check(AccountField.name, typed, AccountRules.name),
                ),
                const SizedBox(height: Gap.m),
                PhoneField(
                  controller: _phone,
                  textInputAction: TextInputAction.done,
                  validator: (typed) =>
                      _refusals.check(AccountField.phone, typed, PhoneField.check),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _done(_Welcome made) => AppPage(
    title: 'Account created',
    bottom: ButtonRow(
      least: 220,
      buttons: [
        (
          1,
          CapsuleButton(
            label: 'Copy',
            icon: Icons.copy_rounded,
            tone: ButtonTone.soft,
            celebrate: false,
            onPressed: () => _copy(made),
          ),
        ),
        (
          1,
          CapsuleButton(
            label: 'Share',
            icon: Icons.ios_share_rounded,
            onPressed: () => _share(made),
          ),
        ),
      ],
    ),
    children: [
      _Badge(made),
      PanelGroup(
        children: [
          if (_accountOf(made.phone) case final account?)
            PanelRow(
              leading: Avatar(name: account.name, tint: account.tint),
              title: 'View profile',
              onTap: () => context.pushReplacement(Paths.adminPerson(account.id)),
            ),
          PanelRow(icon: Icons.person_add_alt_1_rounded, title: 'Add another', onTap: _another),
        ],
      ),
    ],
  );

  /// The pharmacy does not say which account it made, but no two have the same number.
  AppUser? _accountOf(String phone) {
    String digits(String s) => s.replaceAll(RegExp(r'\D'), '');
    final typed = digits(phone);
    return ref.rows(Col.users).where((u) => digits(u.phone).endsWith(typed)).firstOrNull;
  }
}

/// The roles as pictures, two beside each other, and a line about what the chosen one does.
class _Roles extends StatelessWidget {
  const _Roles({required this.value, required this.onChanged});

  final Role value;
  final ValueChanged<Role> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tile(Role role) => Expanded(
      child: _RoleTile(role, chosen: role == value, onTap: () => onChanged(role)),
    );
    return Column(
      children: [
        for (final (a, b) in const [(Role.rider, Role.shopkeeper), (Role.support, Role.admin)]) ...[
          Row(spacing: Gap.m, children: [tile(a), tile(b)]),
          const SizedBox(height: Gap.m),
        ],
        Swap(
          child: Text(
            workOf(value),
            key: ValueKey(value),
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// One role: its emblem, which comes alive when it is chosen, and its name.
class _RoleTile extends StatefulWidget {
  const _RoleTile(this.role, {required this.chosen, required this.onTap});

  final Role role;
  final bool chosen;
  final VoidCallback onTap;

  @override
  State<_RoleTile> createState() => _RoleTileState();
}

class _RoleTileState extends State<_RoleTile> with SingleTickerProviderStateMixin {
  late final _scene = AnimationController(vsync: this, duration: Motion.scene);

  @override
  void didUpdateWidget(_RoleTile old) {
    super.didUpdateWidget(old);
    if (widget.chosen && !old.chosen && !Motion.reduced(context)) _scene.forward(from: 0);
  }

  @override
  void dispose() {
    _scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, role = widget.role, chosen = widget.chosen;
    return Pressable(
      onTap: widget.onTap,
      depth: 0.96,
      selected: chosen,
      label: '${role.label}. ${workOf(role)}',
      shape: const RoundedRectangleBorder(borderRadius: Corner.large),
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
        decoration: BoxDecoration(
          color: chosen ? pal.soft : pal.surface,
          borderRadius: Corner.large,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: Corner.large,
          border: Border.all(
            color: chosen ? pal.primary : pal.primary.withValues(alpha: 0),
            width: 2.5,
          ),
        ),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Column(
              spacing: Gap.s,
              children: [
                AnimatedBuilder(
                  animation: _scene,
                  builder: (context, _) => RoleEmblem(role, size: 76, t: _scene.value),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    role.label,
                    style: context.text.titleMedium!.copyWith(color: chosen ? pal.onSoft : null),
                  ),
                ),
              ],
            ),
            Positioned(
              top: 0,
              right: 6,
              child: Springy(
                target: chosen ? 1 : 0,
                spring: Motion.bouncy,
                builder: (context, t, child) =>
                    Transform.scale(scale: math.max(0, t), child: child),
                child: Icon(Icons.check_circle_rounded, color: pal.primaryText, size: 26),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card to hand over, in the colours of the new role. It drops onto the page.
class _Badge extends StatelessWidget {
  const _Badge(this.made);

  final _Welcome made;

  @override
  Widget build(BuildContext context) {
    final own = Pal.of(made.role, context.pal.brightness);
    final quiet = context.text.bodySmall!.copyWith(color: own.onPrimary);
    return Springy(
      from: 0,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, -60 * (1 - t)),
        child: Transform.rotate(
          angle: -0.09 * (1 - t),
          child: Opacity(opacity: t.clamp(0, 1), child: child),
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.pal.surface,
          borderRadius: BorderRadius.circular(Corner.sheet),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: own.primary,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.sheet)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            made.name,
                            style: context.text.headlineSmall!.copyWith(color: own.onPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(made.role.label, style: quiet),
                        ],
                      ),
                    ),
                    const SizedBox(width: Gap.m),
                    RoleEmblem(made.role, size: 84),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Mobile number', style: context.text.bodySmall),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            phoneLabel(made.phone),
                            style: numberStyle(28, color: context.pal.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gap.l),
                  Text('Starting password', style: context.text.bodySmall),
                  const SizedBox(height: 6),
                  PasswordWords(made.password),
                  const SizedBox(height: Gap.m),
                  // The pharmacy keeps no copy that anybody could read.
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tag(
                      'Shown only once',
                      tone: Tone.warn,
                      icon: Icons.visibility_off_rounded,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
