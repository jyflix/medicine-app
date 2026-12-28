import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Deletes the copies that stay behind when a photo comes into the app, or when a file goes out.
///
/// The camera, the gallery, the share menu and the print screen all pass files on through the
/// folders for what is temporary, and clear nothing up afterwards. One of these files can be the
/// photo of somebody's prescription, so it must not wait until the phone runs out of room.
Future<void> clearLeftovers() async {
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
  // The same folder on Android. An iPhone has two, and both are used.
  for (final path in {Directory.systemTemp.path, (await getTemporaryDirectory()).path}) {
    await clearLeftoversIn(Directory(path));
  }
}

/// The part of [clearLeftovers] that works anywhere. Street maps and whatever the system keeps in
/// [folder] to be quicker stay.
@visibleForTesting
Future<void> clearLeftoversIn(Directory folder) async {
  try {
    for (final entry in await folder.list(followLinks: false).toList()) {
      if (!_leftover.hasMatch(entry.path.split(Platform.pathSeparator).last)) continue;
      try {
        await entry.delete(recursive: true);
      } on FileSystemException {
        // Still in use, or gone already. The next time gets it.
      }
    }
  } on FileSystemException {
    // The folder is not there, so nothing is in it.
  }
}

/// How the names of such files and folders begin or end. Most are the random identifiers that
/// image_picker and share_plus make up, the others are an invoice that was shared, a photo that was
/// made smaller, and the folders of share_plus and printing.
final _leftover = RegExp(
  r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|^image_picker|^scaled_|^share(_plus)?$|\.pdf$',
  caseSensitive: false,
);
