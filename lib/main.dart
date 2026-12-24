import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'core/backend/files.dart';
import 'core/backend/local_backend.dart';
import 'core/state/reads.dart';
import 'core/state/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final (font, file) in [('Lexend', 'lexend'), ('Atkinson Hyperlegible Next', 'atkinson')]) {
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/licenses/${file}_ofl.txt'));
    }
  });
  final store = await PrefsStore.open();
  final files = kIsWeb ? MemoryFiles() : DiskFiles((await getApplicationSupportDirectory()).path);
  final backend = LocalBackend(files);
  await backend.open();
  runApp(
    ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        firstBackendProvider.overrideWithValue(backend),
      ],
      child: const PillionApp(),
    ),
  );
}
