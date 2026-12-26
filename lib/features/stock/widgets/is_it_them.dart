import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart' show ContactRow;
import '../../staff/order_steps.dart' show firstNameOf;

/// Anybody can sign up with the number of a neighbour, and would then see what that person buys
/// and where they live. So whoever is the first to pick an account is asked whether it is really
/// them. That their phone rings is not enough: the account may still be of somebody else. True
/// when it is them, false to go on with only the name and the number, and null when the question
/// was put away.
Future<bool?> askWhetherItIsThem(
  BuildContext context,
  AppUser person, {
  bool onThePhone = false,
}) async => person.isConfirmed
    ? true
    : await showAppSheet<bool>(
        context,
        title: 'Is it really ${firstNameOf(person.name)}?',
        builder: (_) => _IsItThem(person, onThePhone: onThePhone),
      );

class _IsItThem extends ConsumerWidget {
  const _IsItThem(this.person, {required this.onThePhone});

  final AppUser person;
  final bool onThePhone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // They may be changing the number at this moment.
    final who = ref.row(Col.users, person.id) ?? person;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          onThePhone
              ? 'Nobody has checked this account yet, and whoever uses it will see what they '
                    'order. Ask whether they signed up in the app themselves, and whether they '
                    'are calling from this number. If you cannot tell, call it back.'
              : 'Nobody has checked this account yet, and whoever uses it will see what they '
                    'buy. Ask whether they signed up in the app themselves. Then call the number '
                    'and see whether their phone rings.',
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.s),
        ContactRow(
          contact: Contact(id: who.id, name: who.name, phone: who.phone),
          what: phoneLabel(who.phone),
        ),
        const SizedBox(height: Gap.l),
        CapsuleButton(
          label: 'Yes, it is them',
          celebrate: false,
          onPressed: () async {
            final api = ref.read(apiProvider);
            final isDone = await attempt(context, () => api.confirmNumber(who.id, who.phone));
            if (isDone && context.mounted) popIfOnTop(context, true);
          },
        ),
        const SizedBox(height: 10),
        CapsuleButton(
          label: 'Go on without the account',
          tone: ButtonTone.soft,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    );
  }
}
