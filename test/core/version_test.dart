import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/version.dart';

void main() {
  test('the About screen shows the real version', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, appVersion);
  });
}
