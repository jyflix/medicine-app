import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the App Store reads in the iPhone app. No build finds a mistake in these files. It only
/// shows after the upload, so they are read here the way an iPhone and Xcode read them.
void main() {
  final info = _propertyList('ios/Runner/Info.plist');
  final privacy = _propertyList('ios/Runner/PrivacyInfo.xcprivacy');

  test('an iPhone says in one whole sentence why it asks', () {
    final reasons = {
      for (final MapEntry(:key, :value) in info.entries)
        if (key.endsWith('UsageDescription')) key: value,
    };
    expect(reasons, hasLength(5));
    for (final MapEntry(key: question, value: reason) in reasons.entries) {
      expect(reason, matches(r'^[A-Z][^.!?]+\.$'), reason: question);
    }
    // The page of a rider relies on this: whoever has said yes to it is not told once more.
    expect(reasons['NSLocationWhenInUseUsageDescription'], contains('if you are a rider'));
  });

  test('the App Store need not ask about encryption', () {
    // HTTPS and what the phone itself offers are exempt, and the app uses nothing else.
    expect(info['ITSAppUsesNonExemptEncryption'], isFalse);
  });

  test('the privacy file names all that reaches the pharmacy', () {
    // In Apple's own spelling, which has an odd letter here and there:
    // https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacycollecteddatatypes
    const types = [
      'Name',
      'EmailAddress',
      'PhoneNumber',
      'PhysicalAddress',
      'Health',
      'PaymentInfo',
      'OtherFinancialInfo',
      'PreciseLocation',
      'SensitiveInfo',
      'EmailsOrTextMessages',
      'PhotosorVideos',
      'CustomerSupport',
      'OtherUserContent',
      'UserID',
      'PurchaseHistory',
      'ProductInteraction',
      'OtherDataTypes',
    ];
    const morePurposes = {
      'UserID': ['DeveloperAdvertising'],
      'PurchaseHistory': ['ProductPersonalization', 'Analytics'],
    };
    // One entry that Apple does not know, or a list of reasons without any, makes the file invalid.
    expect(privacy, {
      'NSPrivacyTracking': false,
      'NSPrivacyCollectedDataTypes': unorderedEquals([
        for (final type in types)
          {
            'NSPrivacyCollectedDataType': 'NSPrivacyCollectedDataType$type',
            'NSPrivacyCollectedDataTypeLinked': true,
            'NSPrivacyCollectedDataTypeTracking': false,
            'NSPrivacyCollectedDataTypePurposes': [
              for (final purpose in ['AppFunctionality', ...?morePurposes[type]])
                'NSPrivacyCollectedDataTypePurpose$purpose',
            ],
          },
      ]),
      'NSPrivacyAccessedAPITypes': [
        {
          'NSPrivacyAccessedAPIType': 'NSPrivacyAccessedAPICategoryFileTimestamp',
          'NSPrivacyAccessedAPITypeReasons': ['C617.1'],
        },
      ],
    });
  });

  test('the privacy file is copied into the app', () {
    final project = _xcodeProject('ios/Runner.xcodeproj/project.pbxproj');
    final objects = (project['objects']! as Map<String, Object>)
        .cast<String, Map<String, Object>>();
    expect(objects.keys, everyElement(matches(r'^[0-9A-F]{24}$')));

    final file = objects.entries.singleWhere((o) => o.value['path'] == 'PrivacyInfo.xcprivacy').key;
    final app = objects.values.singleWhere(
      (o) => o['productType'] == 'com.apple.product-type.application',
    );
    final copied = [
      for (final phase in app['buildPhases']! as List<Object>)
        if (objects[phase]!['isa'] == 'PBXResourcesBuildPhase')
          for (final entry in objects[phase]!['files']! as List<Object>) objects[entry]!['fileRef'],
    ];
    expect(copied.where((id) => id == file), hasLength(1));

    // Xcode looks for the file in the folder of its group.
    final group = objects.values.singleWhere(
      (o) => o['isa'] == 'PBXGroup' && (o['children']! as List<Object>).contains(file),
    );
    expect(group['path'], 'Runner');
    expect(objects[file]!['sourceTree'], '<group>');
  });
}

/// Reads a property list: a dictionary becomes a map, and an array a list.
Map<String, Object> _propertyList(String path) {
  final comments = RegExp('<!--(.*?)-->', dotAll: true);
  final xml = File(path).readAsStringSync().replaceAllMapped(comments, (comment) {
    // XML allows no "--" in here. Xcode looks past it, but the App Store refuses the file.
    if (comment[1]!.contains('--')) fail('$path has "--" in a comment');
    return '';
  });
  final tags = RegExp('<([^>]+)>([^<]*)').allMatches(xml, xml.indexOf('<dict>')).iterator;

  /// The next value, or null when [end] comes instead.
  Object? next([String? end]) {
    if (!tags.moveNext()) fail('$path ends too early');
    final tag = tags.current[1]!, text = tags.current[2]!;
    switch (tag) {
      case _ when tag == end:
        return null;
      case 'true/' || 'false/':
        return tag == 'true/';
      case 'key' || 'string':
        if (!tags.moveNext() || tags.current[1] != '/$tag') fail('$path: "$text" has no end');
        return text;
      case 'array':
        return [for (var one = next('/array'); one != null; one = next('/array')) one];
      case 'dict':
        final map = <String, Object>{};
        for (var key = next('/dict'); key != null; key = next('/dict')) {
          if (map.containsKey(key)) fail('$path has two entries called $key');
          map[key as String] = next()!;
        }
        return map;
      default:
        fail('$path: <$tag> is out of place');
    }
  }

  final all = next()! as Map<String, Object>;
  if (next('/plist') != null) fail('$path goes on after its end');
  return all;
}

/// Reads the project file of Xcode, a property list in the old spelling: `{ name = value; }` is a
/// dictionary, and `( value, value, )` an array.
Map<String, Object> _xcodeProject(String path) {
  final words = RegExp(r'//[^\n]*|/\*.*?\*/|"(?:[^"\\]|\\.)*"|[{}()=;,]|[^\s{}()=;,"]+')
      .allMatches(File(path).readAsStringSync())
      .map((match) => match[0]!)
      .where((word) => !word.startsWith(RegExp(r'/[/*]')))
      .iterator;

  String word() => words.moveNext() ? words.current : fail('$path ends too early');

  void take(String expected) {
    final found = word();
    if (found != expected) fail('$path has "$found" where "$expected" belongs');
  }

  Object value() {
    final first = word();
    if (first == '{') {
      final map = <String, Object>{};
      for (var name = word(); name != '}'; name = word()) {
        if (map.containsKey(name)) fail('$path has two entries called $name');
        take('=');
        map[name] = value();
        take(';');
      }
      return map;
    }
    if (first == '(') {
      final list = <Object>[];
      for (var one = value(); one != ')'; one = value()) {
        list.add(one);
        take(',');
      }
      return list;
    }
    return first.startsWith('"') ? first.substring(1, first.length - 1) : first;
  }

  return value() as Map<String, Object>;
}
