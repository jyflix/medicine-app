import 'dart:math' as math;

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
import '../staff/section.dart';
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
  String _password = suggestPassword();
  _Welcome? _made;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final made = (name: _name.text.trim(), role: _role, phone: _phone.text, password: _password);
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
    _password = suggestPassword();
  });

  void _share(_Welcome made) {
    final shop = ref.read(shopProvider).name;
    Share.text(
      context,
      [
        'Welcome to $shop, ${made.name}.',
        ?ref.read(wayInProvider),
        'You can sign in as ${made.role.label.toLowerCase()} now.\n'
            'Mobile number: ${phoneLabel(made.phone)}\n'
            'Password: ${made.password}',
        'Please choose a password of your own on your account page.',
      ].join('\n\n'),
      subject: 'Your account at $shop',
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final made = _made;
    if (made != null) {
      return AppPage(
        title: '${made.name.split(' ').first} can start',
        subtitle: 'Hand over what they need to sign in.',
        bottom: ButtonRow(
          least: 236,
          buttons: [
            (
              1,
              CapsuleButton(
                label: 'Done',
                tone: ButtonTone.soft,
                onPressed: () => Navigator.pop(context),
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
          Text(
            'The password is only shown here. If it gets lost, set a new one on their page.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall!.copyWith(color: context.pal.muted),
          ),
          PanelGroup(
            children: [
              if (_accountOf(made.phone) case final account?)
                PanelRow(
                  leading: Avatar(name: account.name, tint: account.tint),
                  title: 'Open their page',
                  onTap: () => context.pushReplacement(Paths.adminPerson(account.id)),
                ),
              PanelRow(
                icon: Icons.person_add_alt_1_rounded,
                title: 'Add somebody else',
                onTap: _another,
              ),
            ],
          ),
        ],
      );
    }
    return LeaveGuard(
      fields: [_name, _phone],
      dirty: () => _name.text.trim().isNotEmpty || _phone.text.trim().isNotEmpty,
      child: AppPage(
        title: 'Add a team member',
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
                  hint: 'As customers should see it',
                  controller: _name,
                  maxLength: AccountRules.longestName,
                  capitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (typed) =>
                      _refusals.check(AccountField.name, typed, AccountRules.name),
                ),
                const SizedBox(height: Gap.l),
                PhoneField(
                  controller: _phone,
                  helper: 'They sign in with this number.',
                  textInputAction: TextInputAction.done,
                  validator: (typed) =>
                      _refusals.check(AccountField.phone, typed, PhoneField.check),
                ),
                const SizedBox(height: Gap.xl),
                Section(
                  'Starting password',
                  child: PasswordWords(
                    _password,
                    onAnother: () => setState(() => _password = suggestPassword()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The pharmacy does not say which account it made, but no two have the same number.
  AppUser? _accountOf(String phone) {
    String digits(String s) => s.replaceAll(RegExp(r'\D'), '');
    final typed = digits(phone);
    return ref.rows(Col.users).where((u) => digits(u.phone).endsWith(typed)).firstOrNull;
  }
}

/// What somebody is going to do here, with a line about what that lets them see and do.
class _Roles extends StatelessWidget {
  const _Roles({required this.value, required this.onChanged});

  final Role value;
  final ValueChanged<Role> onChanged;

  static const _all = [Role.rider, Role.shopkeeper, Role.support, Role.admin];

  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    children: [
      for (final role in _all) _RoleCard(role, chosen: role == value, onTap: () => onChanged(role)),
    ],
  );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard(this.role, {required this.chosen, required this.onTap});

  final Role role;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: onTap,
      depth: 0.98,
      selected: chosen,
      label: '${role.label}. ${workOf(role)}',
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: chosen ? pal.soft : pal.surface,
          borderRadius: Corner.large,
          border: Border.all(color: chosen ? pal.primary : pal.surface, width: 2),
        ),
        child: Row(
          children: [
            RoleIcon(role),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(role.label, style: context.text.titleMedium),
                  Text(workOf(role), style: context.text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Springy(
              target: chosen ? 1 : 0,
              spring: Motion.bouncy,
              builder: (context, t, child) => Transform.scale(scale: math.max(0, t), child: child),
              child: Icon(Icons.check_circle_rounded, color: pal.primaryText, size: 26),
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
                        Text('Signs in with', style: context.text.bodySmall),
                        Text(
                          phoneLabel(made.phone),
                          style: numberStyle(22, weight: FontWeight.w600, color: context.pal.ink),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gap.m),
                  PasswordWords(made.password),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
