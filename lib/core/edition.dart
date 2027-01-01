import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show webAddress;

/// What is settled when the app is built, and nobody can change on a phone: whether it goes into a
/// store, which pharmacy it belongs to, and which web pages of its publisher it shows.
///
/// Nothing has to change here for that, the build is told:
///
/// ```sh
/// flutter build appbundle --dart-define=STORE=true \
///   --dart-define=PHARMACY_SERVER=https://shop.example.com \
///   --dart-define=PHARMACY_NAME='Asha Medicals'
/// ```
///
/// Without any of it the app is the demo. See docs/make-it-yours.md.
@immutable
final class Edition {
  /// An address that is not https, or not an address at all, counts as not given. Only a server may
  /// do without https while it is [_near], unless the app goes into a store.
  factory Edition({
    bool forStore = false,
    String server = '',
    String serverName = '',
    String reviewServer = '',
    String privacyPolicy = '',
    String termsOfUse = '',
    String supportPage = '',
  }) {
    // In a browser there is only the demo.
    final shop = kIsWeb ? '' : _shopAddress(server, onlySecure: forStore);
    final name = serverName.trim();
    return Edition._(
      forStore: forStore,
      server: shop,
      serverName: shop.isEmpty || name.isEmpty ? Uri.parse(shop).host : name,
      reviewServer: shop.isEmpty ? '' : _shopAddress(reviewServer, onlySecure: forStore),
      privacyPolicy: webAddress(privacyPolicy) ?? '',
      termsOfUse: webAddress(termsOfUse) ?? '',
      supportPage: webAddress(supportPage) ?? '',
    );
  }

  static String _shopAddress(String given, {required bool onlySecure}) {
    final text = given.trim();
    final address = !onlySecure && _near.hasMatch(text) ? text : webAddress(text) ?? '';
    return address.replaceFirst(RegExp(r'/+$'), '');
  }

  /// Plain addresses of this computer, and of others in the same building. A certificate is hard to
  /// come by there, and what is sent does not cross the internet.
  static final _near = RegExp(
    r'^http://(localhost|[a-z0-9-]+\.local|(127|10)(\.\d+){3}|192\.168(\.\d+){2}|'
    r'172\.(1[6-9]|2\d|3[01])(\.\d+){2})(:\d+)?(/\S*)?$',
    caseSensitive: false,
  );

  const Edition._({
    required this.forStore,
    required this.server,
    required this.serverName,
    required this.reviewServer,
    required this.privacyPolicy,
    required this.termsOfUse,
    required this.supportPage,
  });

  /// This app, the way it was built.
  static final built = Edition(
    forStore: const bool.fromEnvironment('STORE'),
    server: const String.fromEnvironment('PHARMACY_SERVER'),
    serverName: const String.fromEnvironment('PHARMACY_NAME'),
    reviewServer: const String.fromEnvironment('REVIEW_SERVER'),
    privacyPolicy: const String.fromEnvironment('PRIVACY_POLICY'),
    termsOfUse: const String.fromEnvironment('TERMS_OF_USE'),
    supportPage: const String.fromEnvironment('SUPPORT_PAGE'),
  );

  /// `STORE`: the app goes into a store. Then it connects to https addresses only, also inside a
  /// shop, and leaves any other pharmacy than [server] that an earlier build was connected to.
  final bool forStore;

  /// `PHARMACY_SERVER`: the server of the pharmacy that the app belongs to. A new phone opens there
  /// and not in the demo. Empty when the app belongs to no pharmacy, and then there is only the
  /// demo.
  final String server;

  /// `PHARMACY_NAME`: what that pharmacy is called, for before anyone has signed in. Without one
  /// it goes by its address.
  final String serverName;

  /// `REVIEW_SERVER`: a second server with nobody real on it, for the people who check the app for a
  /// store. They sign in with the phone numbers of the demo, see `Backends.signIn`. Empty when there
  /// is none, or no [server].
  final String reviewServer;

  /// `PRIVACY_POLICY`: the page about privacy of whoever publishes the app. A pharmacy with a page
  /// of its own shows that instead. When both are missing, the app has one.
  final String privacyPolicy;

  /// `TERMS_OF_USE`: the publisher's terms. When they are missing, the app has some.
  final String termsOfUse;

  /// `SUPPORT_PAGE`: where the publisher answers questions about the app. When it is missing, the
  /// app does not mention one.
  final String supportPage;
}

/// The settings that the app was built with. Tests put others in their place.
final editionProvider = Provider<Edition>((ref) => Edition.built);
