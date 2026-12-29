import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'support.dart';

/// Finds a server in a made-up internet, where [answers] decides who is there.
Future<({Uri address, String name})> find(
  String typed,
  FutureOr<http.Response> Function(Uri address) answers, {
  bool onlySecure = false,
  Duration limit = const Duration(seconds: 6),
}) => RemoteBackend.checkServer(
  typed,
  onlySecure: onlySecure,
  client: MockClient((request) async {
    expect(
      request.headers.keys.map((name) => name.toLowerCase()),
      isNot(contains('authorization')),
    );
    return await answers(request.url);
  }),
  limit: limit,
);

http.Response hello([Json more = const {}]) => http.Response(
  jsonEncode({
    'app': 'medicine-app',
    'protocol': 1,
    'name': 'Asha Pharmacy',
    'open': true,
    ...more,
  }),
  200,
);

Never nobody() => throw const SocketException('Connection refused');

Matcher says(String code, Pattern words) =>
    throwsA(isFault(code).having((f) => f.message, 'message', contains(words)));

void main() {
  group('on this machine', () {
    test('finds a real server, however it is typed', () async {
      final server = await openShop();
      for (final typed in [
        '127.0.0.1:${server.port}',
        ' localhost:${server.port}/ ',
        'http://127.0.0.1:${server.port}',
        'http://127.0.0.1:${server.port}/v1/hello',
      ]) {
        final shop = await RemoteBackend.checkServer(typed);
        expect(shop.name, 'Test Pharmacy');
        expect(shop.address.scheme, 'http');
        expect(shop.address.port, server.port);
        expect(shop.address.path, '');
      }
      expect(server.requests.toSet(), {'GET /v1/hello'});
    });

    test('says when it is not secure, and when nobody is there', () async {
      final server = await openShop();
      final typed = 'https://127.0.0.1:${server.port}';
      await expectLater(RemoteBackend.checkServer(typed), says('not-secure', 'without https://'));
      await server.stop();
      await expectLater(
        RemoteBackend.checkServer('127.0.0.1:${server.port}'),
        says('not-found', 'same Wi-Fi'),
      );
    });
  });

  test('prefers the secure address', () async {
    final asked = <Uri>[];
    final shop = await find('shop.example.com', (address) {
      asked.add(address);
      return hello();
    });
    expect('${shop.address}', 'https://shop.example.com');
    expect(shop.name, 'Asha Pharmacy');
    expect(asked, contains(Uri.parse('https://shop.example.com/v1/hello')));
    expect('${(await find('192.168.1.10', (_) => hello())).address}', 'https://192.168.1.10');
  });

  test('understands what people type and paste', () async {
    Future<String> found(String typed) async =>
        '${(await find(typed, (a) => a.scheme == 'https' ? hello() : nobody())).address}';
    expect(await found('Shop.Example.COM'), 'https://shop.example.com');
    expect(await found('shop.example.com:8443'), 'https://shop.example.com:8443');
    expect(await found('https://example.com/pharmacy/'), 'https://example.com/pharmacy');
    expect(
      await found('https://example.com/pharmacy/v1/hello?x=1#y'),
      'https://example.com/pharmacy',
    );
    expect(await found('http://shop.example.com'), 'https://shop.example.com');
    expect(await found('[2001:db8::1]:8443'), 'https://[2001:db8::1]:8443');
  });

  test('says when it is not an address', () async {
    for (final typed in [
      '',
      '   ',
      'my pharmacy',
      'someone@example.com',
      'ftp://shop.example.com',
      'shop.example.com:99999',
      'shop.example.com:0',
      '/etc/hosts',
      'https://',
    ]) {
      await expectLater(find(typed, (_) => hello()), throwsFault('bad-input'), reason: typed);
    }
  });

  group('without a secure connection', () {
    FutureOr<http.Response> plainOnly(Uri address) => address.scheme == 'http' ? hello() : nobody();

    test('only the shop\'s own network will do', () async {
      for (final host in [
        'localhost',
        '127.0.0.1',
        '10.0.0.5',
        '172.16.0.1',
        '172.31.255.1',
        '192.168.1.10',
        '169.254.10.10',
        'shop-pc.local',
        '[::1]',
        '[fd12:3456::1]',
        '[fe80::1]',
      ]) {
        final shop = await find('$host:8080', plainOnly);
        expect('${shop.address}', 'http://$host:8080', reason: host);
      }
    });

    test('anywhere else it says why not', () async {
      for (final typed in [
        'shop.example.com',
        'http://shop.example.com',
        'shop.example.com:8080',
        '8.8.8.8',
        '172.15.0.1',
        '172.32.0.1',
        '192.169.1.1',
        '11.0.0.1',
        '100.64.0.1',
        '[2001:db8::1]',
        'notlocalhost',
        'localhost.example.com',
        '192.168.1.10.example.com',
      ]) {
        await expectLater(
          find(typed, plainOnly),
          says('not-secure', 'others could read what you send'),
          reason: typed,
        );
      }
    });
  });

  group('in an app from a store', () {
    test('a secure address will do anywhere', () async {
      for (final host in ['shop.example.com', '192.168.1.10:8443', 'shop-pc.local', '[::1]:8443']) {
        for (final typed in [host, 'https://$host', 'http://$host']) {
          final shop = await find(
            typed,
            (address) => address.scheme == 'https' ? hello() : nobody(),
            onlySecure: true,
          );
          expect('${shop.address}', 'https://$host', reason: typed);
          expect(shop.name, 'Asha Pharmacy');
        }
      }
    });

    test('another one will not, also inside the shop', () async {
      for (final host in ['shop.example.com', '192.168.1.10:8080', '127.0.0.1:8080', 'localhost']) {
        for (final typed in [host, 'http://$host']) {
          await expectLater(
            find(
              typed,
              (address) => address.scheme == 'http' ? hello() : nobody(),
              onlySecure: true,
            ),
            says(
              'not-secure',
              '$host does not offer a secure connection, so others could read what you send. To '
                  'keep you safe, the app did not connect.',
            ),
            reason: typed,
          );
        }
      }
    });

    test('says so at a real server that has no secure connection', () async {
      final server = await openShop();
      for (final typed in ['127.0.0.1:${server.port}', 'https://localhost:${server.port}']) {
        await expectLater(
          RemoteBackend.checkServer(typed, onlySecure: true),
          says('not-secure', 'Ask the pharmacy for an address that begins with https.'),
        );
      }
    });

    test('nobody is told to try numbers', () async {
      await expectLater(
        find('my pharmacy', (_) => hello(), onlySecure: true),
        says('bad-input', RegExp(r'Try something like shop\.example\.com\.$')),
      );
      await expectLater(
        find('my pharmacy', (_) => hello()),
        says('bad-input', 'shop.example.com or 192.168.1.10:8080.'),
      );
    });

    test('what is not there is still not there', () async {
      await expectLater(
        find('192.168.1.10:8080', (_) => nobody(), onlySecure: true),
        says('not-found', 'Nothing answered at 192.168.1.10:8080.'),
      );
    });
  });

  group('explains', () {
    test('that nobody is there', () async {
      await expectLater(
        find('shop.example.com', (_) => nobody()),
        says('not-found', 'Nothing answered at shop.example.com.'),
      );
    });

    test('that nobody answers in time', () async {
      final time = Stopwatch()..start();
      await expectLater(
        find(
          'shop.example.com',
          (_) => Completer<http.Response>().future,
          limit: const Duration(milliseconds: 100),
        ),
        throwsFault('not-found'),
      );
      expect(time.elapsedMilliseconds, lessThan(5000));
    });

    test('that something else is there', () async {
      for (final answer in [
        http.Response('<html>Welcome</html>', 200),
        http.Response('{"hello":"world"}', 200),
        http.Response('[]', 200),
        http.Response('{"app":"other","protocol":1,"name":"Shop"}', 200),
        http.Response('Not found', 404),
        http.Response('', 301, headers: {'location': 'https://elsewhere.example.com/'}),
      ]) {
        await expectLater(
          find('shop.example.com', (_) => answer),
          says('not-ours', 'there is no $appName shop there'),
        );
      }
    });

    test('that this app is too old', () async {
      await expectLater(
        find('shop.example.com', (_) => hello({'protocol': 2})),
        says('newer-server', 'Update the app'),
      );
    });

    test('that the server is down', () async {
      await expectLater(
        find('shop.example.com', (_) => http.Response('Bad gateway', 502)),
        throwsFault('server-down'),
      );
    });

    test('that the certificate is bad, even when plain http would work', () async {
      await expectLater(
        find(
          'shop.example.com',
          (address) => address.scheme == 'http'
              ? hello()
              : throw const HandshakeException('CERTIFICATE_VERIFY_FAILED: expired'),
        ),
        says('bad-certificate', 'The security certificate of shop.example.com is not valid'),
      );
    });

    test('what an iPhone needs to look around the shop', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await expectLater(
        find('192.168.1.10:8080', (_) => nobody()),
        says('not-found', 'may find devices on it'),
      );
    });
  });
}
