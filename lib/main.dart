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

Future<Widget> _start() async {
  final store = await PrefsStore.open();
  final settings = AppSettings.read(store);
  // The opening runs before the app is there to follow its settings.
  Boot.calm = settings.lessMotion;
  Haptics.enabled = settings.haptics;
  final files = kIsWeb ? MemoryFiles() : DiskFiles((await getApplicationSupportDirectory()).path);
  const secrets = DeviceSecrets();
  final backend = backendFor(settings.server, files, secrets);
  await backend.open();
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

Stream<LicenseEntry> _fontLicences() async* {
  for (final (font, file) in [('Lexend', 'lexend'), ('Atkinson Hyperlegible Next', 'atkinson')]) {
    yield LicenseEntryWithLineBreaks([
      font,
    ], await rootBundle.loadString('assets/licenses/${file}_ofl.txt'));
  }
}
