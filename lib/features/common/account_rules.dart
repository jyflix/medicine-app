// What an account form checks by itself, and how it says what the pharmacy refused.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';

/// Something typed on an account form that the pharmacy may refuse. [password] is the one somebody
/// has, [newPassword] the one they are choosing, and [invite] the code a friend gave them.
enum AccountField { name, phone, email, password, newPassword, invite }

/// What can be said about an account form before anyone asks the pharmacy, in the words that the
/// pharmacy would use.
abstract final class AccountRules {
  /// The most characters each of them may have.
  static const longestName = 60, longestEmail = 254, longestPlate = 20, longestLicence = 30;

  static const passwordAdvice = 'At least ${Passwords.minLength} characters';

  static String? name(String? typed) =>
      (typed ?? '').trim().length < 2 ? 'Enter a full name' : null;

  /// Nobody has to have one.
  static String? email(String? typed) {
    final email = (typed ?? '').trim();
    return email.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
        ? null
        : 'Enter a valid email address';
  }

  static String? newPassword(String? typed) => switch (typed ?? '') {
    final p when p.length < Passwords.minLength => 'Use at least ${Passwords.minLength} characters',
    final p when p.length > Passwords.maxLength => 'This password is too long',
    final p when Passwords.isEasyToGuess(p) => 'This password is too easy to guess',
    _ => null,
  };
}

/// Remembers what the pharmacy refused, so the field it is about can say so until the person
/// types something else.
final class Refusals {
  final _said = <AccountField, ({String typed, String why})>{};

  /// Checks [typed] with [rule] first, then against what was refused before.
  String? check(AccountField field, String? typed, [FormFieldValidator<String>? rule]) {
    if (rule?.call(typed) case final problem?) return problem;
    final said = _said[field];
    return said != null && said.typed == typed ? said.why : null;
  }

  /// Puts [error] under the field it is about and shakes that field. What belongs to no field
  /// is shown as a message on top.
  void show(
    BuildContext context,
    Object error, {
    required GlobalKey<FormState> form,
    required Map<AccountField, TextEditingController> fields,
  }) {
    if (error is AppFault) {
      final field = _about(error);
      if (fields[field]?.text case final typed?) {
        _said[field!] = (typed: typed, why: error.message.replaceFirst(_onlyStop, ''));
        checkForm(form);
        return;
      }
    }
    showFault(context, error);
  }

  /// The full stop of a message with one sentence. Under a field it looks better without.
  static final _onlyStop = RegExp(r'(?<=^[^.]+)\.$');

  void clear() => _said.clear();

  bool get isEmpty => _said.isEmpty;

  /// The field that [fault] is about, by the words in its message: the pharmacy does not name one.
  static AccountField? _about(AppFault fault) {
    if (fault.code == 'bad-login') return AccountField.password;
    if (fault.code != 'taken' && fault.code != 'bad-input') return null;
    const words = {
      'invite code': AccountField.invite,
      'number': AccountField.phone,
      'email': AccountField.email,
      'password': AccountField.newPassword,
      'characters': AccountField.newPassword,
      'name': AccountField.name,
    };
    return words.entries.where((w) => fault.message.contains(w.key)).firstOrNull?.value;
  }
}
