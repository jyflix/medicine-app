import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/boot.dart';
import 'core/backend/files.dart';
import 'core/backend/local_backend.dart';
import 'core/state/reads.dart';
import 'core/state/store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicences);
  runApp(const Boot(start: _start));
}

Future<Widget> _start() async {
  final store = await PrefsStore.open();
  final files = kIsWeb ? MemoryFiles() : DiskFiles((await getApplicationSupportDirectory()).path);
  final backend = LocalBackend(files);
  await backend.open();
  return ProviderScope(
    overrides: [
      storeProvider.overrideWithValue(store),
      firstBackendProvider.overrideWithValue(backend),
    ],
    child: const PillionApp(),
  );
}

Stream<LicenseEntry> _fontLicences() async* {
  for (final (font, file) in [('Lexend', 'lexend'), ('Atkinson Hyperlegible Next', 'atkinson')]) {
    yield LicenseEntryWithLineBreaks([
      font,
    ], await rootBundle.loadString('assets/licenses/${file}_ofl.txt'));
  }
}
