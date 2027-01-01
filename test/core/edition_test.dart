import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';

/// What the app is told when it is built, and how it opens because of that.
void main() {
  final own = Edition(server: 'https://shop.example.com', serverName: 'Asha Medicals');

  group('the settings of a build', () {
    test('are empty unless the build is told something', () {
      // These tests are built without any.
      for (final edition in [Edition(), Edition.built]) {
        expect(edition.forStore, isFalse);
        expect([
          edition.server,
          edition.serverName,
          edition.reviewServer,
          edition.privacyPolicy,
          edition.termsOfUse,
          edition.supportPage,
        ], everyElement(''));
      }
    });

    test('take https addresses the way people write them', () {
      final edition = Edition(
        server: ' https://shop.example.com/pharmacy/ ',
        serverName: ' Asha Medicals ',
        privacyPolicy: 'example.com/privacy',
        termsOfUse: 'https://example.com/terms?of=use',
        supportPage: 'https://example.com/',
      );
      expect(edition.server, 'https://shop.example.com/pharmacy');
      expect(edition.serverName, 'Asha Medicals');
      expect(edition.privacyPolicy, 'https://example.com/privacy');
      expect(edition.termsOfUse, 'https://example.com/terms?of=use');
      expect(edition.supportPage, 'https://example.com/');
    });

    test('do without an address that is not https, or none at all', () {
      for (final address in ['http://example.com', 'ftp://example.com', 'to do', 'privacy']) {
        final edition = Edition(
          server: address,
          serverName: 'Asha Medicals',
          privacyPolicy: address,
          termsOfUse: address,
          supportPage: address,
        );
        expect(
          [
            edition.server,
            // Without a server there is no pharmacy to name.
            edition.serverName,
            edition.privacyPolicy,
            edition.termsOfUse,
            edition.supportPage,
          ],
          everyElement(''),
          reason: address,
        );
      }
    });

    test('let an app try a server on this computer or in the same building', () {
      for (final address in [
        'http://localhost:8080',
        'http://127.0.0.1:8080',
        'http://10.0.2.2:8080',
        'http://172.20.10.3',
        'http://192.168.1.10:8080/pharmacy',
        'http://Counter-Mac.local:8080',
      ]) {
        expect(Edition(server: '$address/').server, address);
        expect(Edition(forStore: true, server: address).server, isEmpty, reason: address);
      }
      // These only look near.
      for (final address in [
        'http://172.32.10.3',
        'http://10.example.com',
        'http://192.168.1.10.example.com',
        'http://localhost.example.com',
        'http://192.168.1.10@example.com',
      ]) {
        expect(Edition(server: address).server, isEmpty, reason: address);
      }
    });

    test('know a server for the reviewers only beside that of a pharmacy', () {
      const pharmacy = 'https://shop.example.com', review = 'https://try.example.com';
      expect(Edition(server: pharmacy, reviewServer: '$review/').reviewServer, review);
      expect(Edition(reviewServer: review).reviewServer, isEmpty);
      const near = 'http://192.168.1.10:8080';
      expect(Edition(server: pharmacy, reviewServer: near).reviewServer, near);
      expect(Edition(forStore: true, server: pharmacy, reviewServer: near).reviewServer, isEmpty);
    });

    test('call a pharmacy without a name by its address', () {
      expect(Edition(server: 'https://shop.example.com:8443').serverName, 'shop.example.com');
      expect(Edition(server: 'https://shop.example.com', serverName: '  ').serverName, isNotEmpty);
    });
  });

  group('the first start', () {
    test('is in the demo when the app belongs to no pharmacy', () {
      for (final edition in [Edition(), Edition(forStore: true)]) {
        expect(AppSettings.read(MemoryStore(), edition).server, isEmpty);
      }
    });

    test('is at the pharmacy that the app belongs to, right after the tour', () {
      final settings = AppSettings.read(MemoryStore(), own);
      expect(settings.server, 'https://shop.example.com');
      expect(settings.serverName, 'Asha Medicals');
      expect(settings.welcomed, isFalse);
    });

    test('is there too when what was saved cannot be read', () {
      final store = MemoryStore()..write('settings', '{"server":');
      expect(AppSettings.read(store, own).server, 'https://shop.example.com');
    });
  });

  group('a phone with settings of its own', () {
    AppSettings after(String saved, Edition edition) =>
        AppSettings.read(MemoryStore()..write('settings', saved), edition);

    const other =
        '{"server": "https://other.example.com", "serverName": "Corner", "welcomed": true}';
    final store = Edition(
      forStore: true,
      server: own.server,
      serverName: own.serverName,
      reviewServer: 'https://try.example.com',
    );

    test('keeps them', () {
      for (final edition in [own, store]) {
        final demo = after('{"server": "", "serverName": "", "welcomed": true}', edition);
        expect(demo.server, isEmpty);
        expect(demo.welcomed, isTrue);
      }
      final there = after(other, own);
      expect((there.server, there.serverName), ('https://other.example.com', 'Corner'));
    });

    test('goes to the address and the name that an update from a store brings', () {
      final there = after(other, store);
      expect((there.server, there.serverName), (own.server, own.serverName));
      expect(there.welcomed, isTrue, reason: 'the rest stays as it was');
      final renamed = after('{"server": "${own.server}", "serverName": "Old name"}', store);
      expect((renamed.server, renamed.serverName), (own.server, own.serverName));
    });

    test('stays at the pharmacy for the reviewers through an update', () {
      final there = after('{"server": "${store.reviewServer}", "serverName": "Asha"}', store);
      expect(there.server, store.reviewServer);
    });

    const plain = '{"server": "http://192.168.1.10:8080", "serverName": "Shop", "welcomed": true}';

    test('stays connected inside the shop, unless the app comes from a store', () {
      expect(after(plain, own).server, 'http://192.168.1.10:8080');
      expect(after(plain, Edition()).server, 'http://192.168.1.10:8080');

      final demo = after(plain, Edition(forStore: true));
      expect((demo.server, demo.serverName), ('', ''));
      expect(demo.welcomed, isTrue, reason: 'the rest stays as it was');
      final there = after(plain, Edition(forStore: true, server: own.server, serverName: 'Asha'));
      expect((there.server, there.serverName), (own.server, 'Asha'));
    });
  });
}
