import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

/// How a saved address is shown on the account pages.
extension AddressWords on Address {
  String get title => label.isEmpty ? line1 : label;

  IconData get icon => iconOfPlace(label);
}

/// The sign for a place called [label]: a house for home, a briefcase for work, a pin for the rest.
IconData iconOfPlace(String label) => switch (label.trim().toLowerCase()) {
  'home' => Icons.home_rounded,
  'work' || 'office' => Icons.work_rounded,
  _ => Icons.place_rounded,
};

/// Where the shop is and how far it delivers, in words.
extension ShopPlace on ShopSettings {
  /// "Bengaluru", from "214, 100 Feet Road, Indiranagar, Bengaluru 560038".
  String get city => addressLine.split(',').last.replaceAll(RegExp(r'\d'), '').trim();

  /// "8 km", as far as the riders go.
  String get reach => '${radiusKm.toStringAsFixed(radiusKm % 1 == 0 ? 0 : 1)} km';
}
