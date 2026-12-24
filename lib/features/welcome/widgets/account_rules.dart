import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';

/// Something typed on an account form that the pharmacy may refuse. [password] is the one
/// somebody has, [newPassword] the one they are choosing.
enum AccountField { name, phone, email, password, newPassword, invite }

/// What can be said about an account form before anyone asks the pharmacy, in the same words
/// the pharmacy would use.
abstract final class AccountRules {
  static const longestName = 60, longestEmail = 254, longestPlate = 20, longestLicence = 30;

  static const passwordAdvice =
      'At least ${Passwords.minLength} characters. Three words in a row are easy to remember '
      'and hard to guess.';

  static String? name(String? typed) =>
      (typed ?? '').trim().length < 2 ? 'Please enter a full name.' : null;

  /// Nobody has to have one.
  static String? email(String? typed) {
    final email = (typed ?? '').trim();
    return email.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
        ? null
        : 'Please enter a valid email address.';
  }

  static String? newPassword(String? typed) => switch (typed ?? '') {
    final p when p.length < Passwords.minLength =>
      'Use at least ${Passwords.minLength} characters.',
    final p when p.length > Passwords.maxLength => 'That password is too long.',
    final p when Passwords.isEasyToGuess(p) =>
      'That password is too easy to guess. Try a few words together.',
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
        _said[field!] = (typed: typed, why: error.message);
        checkForm(form);
        return;
      }
    }
    showFault(context, error);
  }

  void clear() => _said.clear();

  bool get isEmpty => _said.isEmpty;

  /// A refusal does not say which field it means, only in words.
  static AccountField? _about(AppFault fault) {
    if (fault.code == 'bad-login') return AccountField.password;
    if (fault.code != 'taken' && fault.code != 'bad-input') return null;
    const words = {
      'invite code': AccountField.invite,
      'phone number': AccountField.phone,
      'email': AccountField.email,
      'password': AccountField.newPassword,
      'characters': AccountField.newPassword,
      'name': AccountField.name,
    };
    return words.entries.where((w) => fault.message.contains(w.key)).firstOrNull?.value;
  }
}
