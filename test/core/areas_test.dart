import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every area of the app stands on its own. What two of them need lives in `common`, or in
/// `staff` when customers never see it, so that a change in one area cannot break another.
void main() {
  const staff = {'admin', 'counter', 'ride', 'stock', 'support'};

  test('areas use only what is shared', () {
    final line = RegExp(r"^(?:import|export) '([^':]+\.dart)'", multiLine: true);
    final wrong = <String>[];
    var links = 0;
    for (final file in Directory('lib/features').listSync(recursive: true).whereType<File>()) {
      final area = file.uri.pathSegments[2];
      for (final match in line.allMatches(file.readAsStringSync())) {
        final to = file.uri.resolve(match[1]!).pathSegments;
        if (to.length < 4 || to[1] != 'features') continue;
        links++;
        final allowed = switch (to[2]) {
          'common' => true,
          'staff' => area == 'staff' || staff.contains(area),
          final other => other == area,
        };
        if (!allowed) wrong.add('${file.path} uses ${to.join('/')}');
      }
    }
    expect(links, greaterThan(500));
    expect(wrong, isEmpty);
  });
}
