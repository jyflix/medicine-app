import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../rides.dart';

// The few words that describe a job, the same on every page of a rider.

/// An icon and a few words, large enough to read at arm's length.
class JobFact extends StatelessWidget {
  const JobFact(this.icon, this.words, {super.key, this.ink});

  final IconData icon;
  final String words;

  /// Of the words and the icon. Null for something that is only good to know.
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, style = context.text.titleMedium!;
    return Row(
      children: [
        Icon(icon, size: 22, color: ink ?? pal.primaryText),
        const SizedBox(width: Gap.s),
        Expanded(
          child: Text(words, style: style.copyWith(color: ink ?? pal.ink)),
        ),
      ],
    );
  }
}

/// For a bag with something in it that belongs in the fridge.
class KeepCool extends StatelessWidget {
  const KeepCool({super.key});

  @override
  Widget build(BuildContext context) =>
      const PanelRow(icon: Icons.ac_unit_rounded, title: 'Keep cool');
}

/// What to take from the till for a customer who pays with a large note.
class TakeChange extends StatelessWidget {
  const TakeChange(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.payments_rounded,
    title: 'Take ${order.changeToBring} change',
    subtitle: 'They pay with ${order.payWith}',
  );
}

/// How a rider talks about a job.
extension JobWords on Order {
  /// Whether something in the bag belongs in the fridge.
  bool get isCold => lines.any((l) => l.cold);

  /// "7 items": how much there is to carry.
  String get load => count(units, 'item');

  /// The neighbourhood. The city is the same for every order, so it says nothing.
  String get areaName => switch (address) {
    null => 'Customer',
    final a when a.line2.trim().isNotEmpty => a.line2.trim(),
    final a => a.areaOnly.isEmpty ? 'Customer' : a.areaOnly,
  };

  String get moneyAtDoor => dueAtDoor.isZero
      ? 'Prepaid'
      : payMethod == PayMethod.cash
      ? 'Collect $dueAtDoor in cash'
      : 'Collect $dueAtDoor by ${payMethod == PayMethod.card ? 'card' : 'UPI'}';

  /// The same where there is less room: "Cash ₹341".
  String get shortMoneyAtDoor => dueAtDoor.isZero
      ? 'Prepaid'
      : switch (payMethod) {
          PayMethod.cash => 'Cash $dueAtDoor',
          PayMethod.card => 'Card $dueAtDoor',
          _ => 'UPI $dueAtDoor',
        };

  String get customerFirstName => customer.name.trim().split(RegExp(r'\s+')).first;

  /// Whoever opens the door, who may not be the one who ordered.
  String get doorPhone => switch (address?.phone) {
    final phone? when phone.isNotEmpty => phone,
    _ => customer.phone,
  };
}
