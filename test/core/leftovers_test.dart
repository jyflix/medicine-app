import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/services/leftovers.dart';

void main() {
  late Directory folder;
  setUp(() async => folder = await Directory.systemTemp.createTemp('leftovers'));
  tearDown(() => folder.delete(recursive: true));

  Future<void> put(List<String> names) async {
    for (final name in names) {
      final file = File('${folder.path}/$name');
      await file.parent.create(recursive: true);
      await file.writeAsString(name);
    }
  }

  Set<String> left() => {
    for (final file in folder.listSync(recursive: true).whereType<File>())
      file.path.substring(folder.path.length + 1),
  };

  test('copies of photos and shared files go, and what makes the app quicker stays', () async {
    const useful = {
      'fm_cache/3b0f1f3c-6f3a-5d7e-9d0c-2b8f0a1c7e55',
      'flutter_engine/f2a1/skia/shader',
      'flutter.impeller.vkcache',
      'com.apple.metal/functions.data',
      'WebKit/share',
    };
    await put([
      ...useful,
      // From the gallery and the camera of an Android phone, and smaller copies of both.
      '1c0a9b52-7f44-4f0e-8a51-0d1f6d5a7c11/prescription.jpg',
      '1c0a9b52-7f44-4f0e-8a51-0d1f6d5a7c118812730045.jpg',
      'scaled_prescription.jpg',
      // From an iPhone.
      'image_picker_2F1E6C1B-3C1D-4B7B-9C39-7C6A0C1F1D11-512-0000004.jpg',
      // Shared tables and invoices.
      '7d5e2c90-11aa-4c3e-b0de-9a4f7c2b6e10/Sales.csv',
      'share_plus/Sales.csv',
      'share/Copperpod-Pharmacy-P-1042.pdf',
      'Copperpod-Pharmacy-P-1042.pdf',
    ]);
    await clearLeftoversIn(folder);
    expect(left(), useful);
    expect(folder.listSync().map((e) => e.path.split('/').last), hasLength(5), reason: '$folder');
  });

  test('a folder that is not there is fine', () async {
    await clearLeftoversIn(Directory('${folder.path}/nowhere'));
    await clearLeftovers();
    expect(left(), isEmpty);
  });
}
