import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'figure_row.dart';

/// What the rider comes on, with the number plate customers look for at their door.
class VehicleCard extends StatelessWidget {
  const VehicleCard(this.info, {super.key, required this.onTap});

  final RiderInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final quiet = context.text.bodyMedium!.copyWith(color: context.pal.muted);
    final pedals = info.vehicle == VehicleType.bicycle;
    final licence = info.licenceNo.trim(), plate = info.plate.trim();
    return Panel(
      onTap: onTap,
      label: [
        info.vehicle.label,
        if (!pedals) plate.isEmpty ? 'no number plate yet' : 'number plate $plate',
        if (!pedals) licence.isEmpty ? 'no licence number yet' : 'licence $licence',
        'Change it',
      ].join(', '),
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(info.vehicle.label, style: context.text.titleLarge),
                const SizedBox(height: Gap.s),
                if (pedals)
                  Text('No plate and no licence needed', style: quiet)
                else ...[
                  plate.isEmpty ? Text('Add your number plate', style: quiet) : NumberPlate(plate),
                  const SizedBox(height: Gap.s),
                  Text(licence.isEmpty ? 'Add your licence' : 'Licence $licence', style: quiet),
                ],
              ],
            ),
          ),
          if (context.hasRoom) ...const [
            SizedBox(width: Gap.m),
            Scooter(size: 112, rider: false, stand: 1),
          ],
        ],
      ),
    );
  }
}

/// A number plate as it hangs on the scooter: black on white in the light and in the dark,
/// with the country on the left.
class NumberPlate extends StatelessWidget {
  const NumberPlate(this.number, {super.key});

  final String number;

  static const _ink = Color(0xFF14181A), _strip = Color(0xFF1F4FA3);

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Container(
      height: 42,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _ink, width: 2.5),
      ),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Container(
            width: 19,
            color: _strip,
            alignment: const Alignment(0, 0.6),
            child: Text(
              'IND',
              textScaler: TextScaler.noScaling,
              style: numberStyle(7.5, color: Colors.white),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 11, 0),
            child: Text(
              number.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: numberStyle(20, color: _ink).copyWith(letterSpacing: 1),
            ),
          ),
        ],
      ),
    ),
  );
}
