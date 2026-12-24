import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'account_rules.dart';

/// What a rider comes on, as part of a form. A bicycle needs no plate and no licence, so for
/// that the two fields fold away.
class VehicleFields extends StatelessWidget {
  const VehicleFields({
    super.key,
    required this.vehicle,
    required this.onVehicle,
    required this.plate,
    required this.licence,
    this.onChanged,
  });

  final VehicleType vehicle;
  final ValueChanged<VehicleType> onVehicle;
  final TextEditingController plate;
  final TextEditingController licence;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('What do you ride?', style: context.text.titleMedium),
      const SizedBox(height: Gap.xs),
      ChoiceChips(
        wraps: true,
        options: [for (final type in VehicleType.values) Choice(type, type.label)],
        value: vehicle,
        onChanged: onVehicle,
      ),
      Unfold(
        child: vehicle == VehicleType.bicycle
            ? null
            : Column(
                key: const ValueKey('papers'),
                children: [
                  const SizedBox(height: Gap.m),
                  AppField(
                    label: 'Number plate',
                    helper: 'Customers look for it at their door',
                    icon: Icons.pin_rounded,
                    controller: plate,
                    keyboardType: TextInputType.visiblePassword,
                    capitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      const _Capitals(),
                      LengthLimitingTextInputFormatter(AccountRules.longestPlate),
                    ],
                    onChanged: onChanged,
                    validator: (plate) =>
                        plate!.trim().isEmpty ? 'Please enter the number plate.' : null,
                  ),
                  const SizedBox(height: Gap.m),
                  AppField(
                    label: 'Driving licence number',
                    helper: 'Only the pharmacy sees this',
                    icon: Icons.badge_rounded,
                    controller: licence,
                    keyboardType: TextInputType.visiblePassword,
                    capitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      const _Capitals(),
                      LengthLimitingTextInputFormatter(AccountRules.longestLicence),
                    ],
                    onChanged: onChanged,
                    validator: (licence) =>
                        licence!.trim().isEmpty ? 'Please enter your licence number.' : null,
                  ),
                ],
              ),
      ),
    ],
  );
}

/// Plates and licences are written in capitals, whatever the keyboard does.
class _Capitals extends TextInputFormatter {
  const _Capitals();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) =>
      now.copyWith(text: now.text.toUpperCase());
}
