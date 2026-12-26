import 'dart:collection';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/secrets.dart';

/// A keychain that lost its keys, as can happen when a phone is restored from a backup.
final class BrokenKeychain extends MapBase<String, String> {
  Never _fail() => throw PlatformException(code: 'broken');

  @override
  String? operator [](Object? key) => _fail();
  @override
  void operator []=(String key, String value) => _fail();
  @override
  Iterable<String> get keys => _fail();
  @override
  void clear() => _fail();
  @override
  String? remove(Object? key) => _fail();
}

void main() {
  test('secrets are kept until they are removed', () async {
    FlutterSecureStorage.setMockInitialValues({});
    for (final secrets in <Secrets>[const DeviceSecrets(), MemorySecrets()]) {
      expect(await secrets.read('key'), isNull);
      await secrets.write('key', 'one');
      await secrets.write('other', 'two');
      expect(await secrets.read('key'), 'one');
      await secrets.write('key', null);
      expect(await secrets.read('key'), isNull);
      expect(await secrets.read('other'), 'two');
    }
  });

  test('a broken keychain counts as an empty one', () async {
    FlutterSecureStorage.setMockInitialValues(BrokenKeychain());
    await const DeviceSecrets().write('key', 'one');
    await const DeviceSecrets().write('key', null);
    expect(await const DeviceSecrets().read('key'), isNull);
  });
}
