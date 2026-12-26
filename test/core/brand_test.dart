import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/brand.dart';

void main() {
  test('the About screen shows the real version', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, appVersion);
  });

  test('the phone shows the same name as the app', () {
    final android = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(android, contains('android:label="$appName"'));
    final ios = File('ios/Runner/Info.plist').readAsStringSync();
    expect(ios, matches('<key>CFBundleDisplayName</key>\\s*<string>$appName</string>'));
    expect(ios, matches('<key>CFBundleName</key>\\s*<string>$appName</string>'));
    expect(File('README.md').readAsLinesSync().first, '# $appName');
  });
}
