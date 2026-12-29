import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/account_rules.dart';

/// Swapping one password for another. There is no box for typing the new one twice: the eye
/// shows what was typed.
class PasswordScreen extends ConsumerStatefulWidget {
  const PasswordScreen({super.key});

  @override
  ConsumerState<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends ConsumerState<PasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _refused = Refusals();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    if (!checkForm(_form)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await ref.read(apiProvider).changePassword(current: _current.text, next: _next.text);
    } on Object catch (error) {
      if (!mounted) return;
      _refused.show(
        context,
        error,
        form: _form,
        fields: {AccountField.password: _current, AccountField.newPassword: _next},
      );
      return;
    }
    TextInput.finishAutofillContext();
    if (!mounted) return;
    Haptics.success();
    Toast.show(context, 'Password changed', tone: Tone.good);
    popIfOnTop(context);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: AutofillGroup(
      child: AppPage(
        title: 'Change password',
        bottom: CapsuleButton(label: 'Save', celebrate: false, onPressed: _change),
        children: [
          Column(
            children: [
              PasswordField(
                controller: _current,
                label: 'Current password',
                helper: 'Forgot it? Ask the pharmacy',
                textInputAction: TextInputAction.next,
                validator: (typed) => _refused.check(
                  AccountField.password,
                  typed,
                  (typed) => typed!.isEmpty ? 'Enter your password.' : null,
                ),
              ),
              const SizedBox(height: Gap.m),
              PasswordField(
                controller: _next,
                label: 'New password',
                helper: 'At least ${Passwords.minLength} characters',
                isNew: true,
                textInputAction: TextInputAction.done,
                validator: (typed) =>
                    _refused.check(AccountField.newPassword, typed, AccountRules.newPassword),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
