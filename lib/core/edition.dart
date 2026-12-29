import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show webAddress;

/// What is settled when the app is built, and nobody can change on a phone: whether it goes into a
/// store, and which pharmacy it belongs to.
///
/// Nothing has to change here for that, the build is told:
///
/// ```sh
/// flutter build appbundle --dart-define=STORE=true \
///   --dart-define=PHARMACY_SERVER=https://shop.example.com \
///   --dart-define=PHARMACY_NAME='Asha Medicals'
/// ```
///
/// Without any of it the app opens as the demo, and people type in where their pharmacy is. See
/// docs/make-it-yours.md.
@immutable
final class Edition {
  /// An address that is not https, or not an address at all, counts as not given.
  factory Edition({bool forStore = false, String server = '', String serverName = ''}) {
    // In a browser there is only the demo.
    final shop = kIsWeb ? '' : (webAddress(server) ?? '').replaceFirst(RegExp(r'/+$'), '');
    final name = serverName.trim();
    return Edition._(
      forStore: forStore,
      server: shop,
      serverName: shop.isEmpty || name.isEmpty ? Uri.parse(shop).host : name,
    );
  }

  const Edition._({required this.forStore, required this.server, required this.serverName});

  /// This app, the way it was built.
  static final built = Edition(
    forStore: const bool.fromEnvironment('STORE'),
    server: const String.fromEnvironment('PHARMACY_SERVER'),
    serverName: const String.fromEnvironment('PHARMACY_NAME'),
  );

  /// `STORE`: the app goes into a store. Then it connects to https addresses only, also inside a
  /// shop. When it belongs to no pharmacy, connecting to one is the first thing it offers.
  final bool forStore;

  /// `PHARMACY_SERVER`: the server of the pharmacy that the app belongs to. A new phone opens there
  /// and not in the demo. Empty when the app belongs to no pharmacy.
  final String server;

  /// `PHARMACY_NAME`: what that pharmacy is called, for before anyone has signed in. Without one
  /// it goes by its address.
  final String serverName;
}

/// The settings that the app was built with. Tests put others in their place.
final editionProvider = Provider<Edition>((ref) => Edition.built);
