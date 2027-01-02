import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/backends.dart';
import 'app/boot.dart';
import 'core/backend/files.dart';
import 'core/backend/secrets.dart';
import 'core/edition.dart';
import 'core/services/haptics.dart';
import 'core/state/reads.dart';
import 'core/state/settings.dart';
import 'core/state/store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Behind the buttons of the phone too, as an iPhone and Android 15 have it anyway.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge).ignore();
  LicenseRegistry.addLicense(_fontLicences);
  runApp(const Boot(start: _start));
}

/// Opens what the app needs before its first page: the settings, the files, and either the demo or
/// the pharmacy's server. [Boot] shows the opening in the meantime.
Future<Widget> _start() async {
  // A browser gives the app no folder, so everything there lasts until the page is closed.
  final files = kIsWeb ? MemoryFiles() : DiskFiles((await getApplicationSupportDirectory()).path);
  final store = await FileStore.open(files);
  final settings = AppSettings.read(store, Edition.built);
  // The opening runs before the app is there to follow its settings.
  Boot.calm = settings.lessMotion;
  Haptics.enabled = settings.haptics;
  const secrets = DeviceSecrets();
  final backend = await openFirst(settings, store, files, secrets);
  return ProviderScope(
    overrides: [
      storeProvider.overrideWithValue(store),
      filesProvider.overrideWithValue(files),
      secretsProvider.overrideWithValue(secrets),
      firstBackendProvider.overrideWithValue(backend),
    ],
    child: const PharmacyApp(),
  );
}

/// The licences of the fonts, for the page that lists the licences of everything in the app.
Stream<LicenseEntry> _fontLicences() async* {
  for (final (font, file) in [
    ('Lexend', 'lexend'),
    ('Atkinson Hyperlegible Next', 'atkinson'),
    ('Outfit', 'outfit'),
  ]) {
    yield LicenseEntryWithLineBreaks([
      font,
    ], await rootBundle.loadString('assets/licenses/${file}_ofl.txt'));
  }
}
