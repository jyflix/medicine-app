import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint, isDemoPhone;
import 'package:url_launcher/url_launcher.dart';

import '../backend/local_backend.dart';
import '../state/reads.dart';
import '../widgets/toast.dart';
import 'haptics.dart';

/// Opens other apps: the dialler, WhatsApp, email, maps, the browser.
///
/// Each call says whether something opened. When nothing did, a toast says so and offers
/// to copy the number, address or link, so callers can ignore the answer. The made-up
/// people of the demo cannot be called: their numbers open nothing, and a toast says why.
///
/// ```dart
/// onTap: () => Launch.call(context, order.customer.phone)
/// ```
abstract final class Launch {
  /// Replace it in tests to see what would have opened.
  @visibleForTesting
  static Future<bool> Function(Uri uri, LaunchMode mode) opener = _open;

  /// Fills in the number in the dialler. The person still has to press call.
  static Future<bool> call(BuildContext context, String phone) =>
      _reach(context, phone, 'tel:${_dialled(phone)}', sorry: 'This phone cannot make calls.');

  /// Opens a WhatsApp chat, with [text] already typed. Without WhatsApp on the phone a web
  /// page offers it.
  static Future<bool> whatsapp(BuildContext context, String phone, {String text = ''}) => _reach(
    context,
    phone,
    'https://wa.me/${_international(phone)}'
    '${text.isEmpty ? '' : '?text=${Uri.encodeComponent(text)}'}',
    sorry: 'WhatsApp did not open.',
  );

  /// Starts an email with the [subject] and [body] filled in.
  static Future<bool> email(
    BuildContext context,
    String to, {
    String subject = '',
    String body = '',
  }) {
    final fields = [
      if (subject.isNotEmpty) 'subject=${Uri.encodeComponent(subject)}',
      if (body.isNotEmpty) 'body=${Uri.encodeComponent(body)}',
    ].join('&');
    return _go(
      context,
      ['mailto:${to.trim()}${fields.isEmpty ? '' : '?$fields'}'],
      sorry: 'No email app is set up here. The address is $to.',
      copy: to,
    );
  }

  /// Starts the way there in Google Maps on Android and Apple Maps on iOS, or on the web
  /// when neither is there.
  ///
  /// Set [twoWheeler] for riders, so Google Maps plans for a scooter. [name] labels the
  /// pin, and [address] is what gets copied when no map opens.
  static Future<bool> directions(
    BuildContext context,
    GeoPoint to, {
    String name = '',
    String address = '',
    bool twoWheeler = false,
  }) {
    final at = '${to.lat},${to.lng}';
    final pin = name.isEmpty ? '' : '(${Uri.encodeComponent(name)})';
    return _go(
      context,
      [
        if (_on(TargetPlatform.android)) ...[
          'google.navigation:q=$at${twoWheeler ? '&mode=l' : ''}',
          'geo:$at?q=$at$pin',
        ] else if (_on(TargetPlatform.iOS))
          'https://maps.apple.com/?daddr=$at&dirflg=d',
        'https://www.google.com/maps/dir/?api=1&destination=$at'
            '&travelmode=${twoWheeler ? 'two-wheeler' : 'driving'}',
      ],
      sorry: 'No maps app opened.',
      copy: address.isEmpty ? at : address,
    );
  }

  /// Shows the street at [door] in Google Maps, for a rider who wants to know the building before
  /// they stand in front of it. Where nobody has taken pictures yet it shows the map there.
  static Future<bool> streetView(BuildContext context, GeoPoint door) => _go(context, [
    'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=${door.lat},${door.lng}',
  ], sorry: 'Street View did not open.');

  /// Opens a web page on top of the app, or [outside] of it in the browser of the phone.
  static Future<bool> web(BuildContext context, String url, {bool outside = false}) {
    final link = url.contains('://') ? url.trim() : 'https://${url.trim()}';
    return _go(
      context,
      [if (link.startsWith(RegExp('https?://'))) link],
      mode: outside ? LaunchMode.externalApplication : LaunchMode.platformDefault,
      sorry: 'That page did not open.',
      copy: link,
    );
  }

  /// Opens this app's page in the phone's settings, to change a permission.
  static Future<bool> settings(BuildContext context) async {
    var opened = false;
    try {
      opened = await Geolocator.openAppSettings();
    } on Exception catch (e) {
      debugPrint('Could not open the settings: $e');
    }
    if (!opened && context.mounted) {
      _sorry(context, 'Open your phone’s settings and look for this app there.');
    }
    return opened;
  }

  static Future<bool> _reach(
    BuildContext context,
    String phone,
    String link, {
    required String sorry,
  }) async {
    if (_isMadeUp(context, phone)) {
      Toast.show(context, 'Demo numbers cannot be called', icon: Icons.phone_disabled_rounded);
      return false;
    }
    return _digits(phone).isEmpty
        ? _go(context, const [], sorry: 'There is no phone number here.')
        : _go(context, [link], sorry: '$sorry The number is $phone.', copy: phone);
  }

  /// Whether [phone] is in the demo and leads to nobody who knows about it. People sign in there
  /// with any number they like, and somebody else may well have it.
  static bool _isMadeUp(BuildContext context, String phone) {
    final backend = ProviderScope.containerOf(context, listen: false).read(backendProvider);
    return isDemoPhone(phone) || backend is LocalBackend && backend.isSomebody(phone);
  }

  /// Tries [links] in order until one opens.
  static Future<bool> _go(
    BuildContext context,
    List<String> links, {
    required String sorry,
    String? copy,
    LaunchMode mode = LaunchMode.externalApplication,
  }) async {
    for (final uri in links.map(Uri.tryParse).nonNulls) {
      if (await opener(uri, mode)) return true;
    }
    if (context.mounted) _sorry(context, sorry, copy: copy);
    return false;
  }

  static void _sorry(BuildContext context, String words, {String? copy}) {
    Haptics.error();
    Toast.show(
      context,
      words,
      tone: Tone.warn,
      action: copy == null ? null : 'Copy',
      onAction: () => Clipboard.setData(ClipboardData(text: copy!)).ignore(),
      stay: const Duration(seconds: 5),
    );
  }

  static Future<bool> _open(Uri uri, LaunchMode mode) async {
    try {
      return await launchUrl(uri, mode: mode);
    } on Exception catch (e) {
      debugPrint('Could not open ${uri.scheme}: $e');
      return false;
    }
  }

  static bool _on(TargetPlatform platform) => !kIsWeb && defaultTargetPlatform == platform;

  static String _digits(String phone) => phone.replaceAll(RegExp(r'\D'), '');

  static String _dialled(String phone) =>
      '${phone.trim().startsWith('+') ? '+' : ''}${_digits(phone)}';

  /// WhatsApp needs the country code. A bare ten-digit number is taken as Indian.
  static String _international(String phone) {
    if (phone.trim().startsWith('+')) return _digits(phone);
    final digits = _digits(phone).replaceFirst(RegExp('^0+'), '');
    return digits.length == 10 ? '91$digits' : digits;
  }
}
