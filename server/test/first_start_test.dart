import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';
import 'package:test/test.dart';

import 'support.dart';

/// A server that was started with nothing but its settings, like the real one.
final class _Started extends AnyServer {
  _Started(this._server) {
    addTearDown(stop);
  }

  final PharmacyServer _server;
  late final Future<void> _stopped = _server.stop();

  /// Stops it, now or at the end of the test.
  Future<void> stop() => _stopped;

  @override
  int get port => _server.port;
  @override
  DateTime get time => DateTime.now();
}

Matcher _refuses(String because) =>
    throwsA(isA<StartProblem>().having((p) => p.message, 'message', contains(because)));

void main() {
  group('settings', () {
    test('are sensible when none are given', () {
      final config = Config.read({}, []);
      expect((config.data, config.host, config.port), ('data', '0.0.0.0', 8080));
      expect((config.adminPhone, config.adminPassword, config.shopName), ('', '', 'My pharmacy'));
      expect((config.webOrigin, config.isBehindProxy, config.isDemo), (null, false, false));
      expect(config.demoPassword, '');
    });

    test('come from the environment', () {
      final config = Config.read(
        {
          'PORT': ' 9000 ',
          'HOST': '127.0.0.1',
          'DATA_DIR': '/data',
          'PHARMACY_ADMIN_PHONE': '98765 43210',
          'PHARMACY_ADMIN_PASSWORD': ' two  spaces ',
          'PHARMACY_SHOP_NAME': 'Green Cross',
          'PHARMACY_WEB_ORIGIN': 'https://app.example.com',
          'PHARMACY_BEHIND_PROXY': '1',
          'PHARMACY_DEMO_PASSWORD': 'only for reviewers',
        },
        ['--demo'],
      );
      expect((config.data, config.host, config.port), ('/data', '127.0.0.1', 9000));
      expect((config.adminPhone, config.adminPassword), ('98765 43210', ' two  spaces '));
      expect((config.shopName, config.webOrigin), ('Green Cross', 'https://app.example.com'));
      expect((config.isBehindProxy, config.isDemo), (true, true));
      expect(config.demoPassword, 'only for reviewers');
      for (final off in ['', '0', 'false', 'No', 'off']) {
        expect(Config.read({'PHARMACY_BEHIND_PROXY': off}, []).isBehindProxy, isFalse);
      }
      for (final on in ['1', 'true', 'Yes', 'on']) {
        expect(Config.read({'PHARMACY_BEHIND_PROXY': on}, []).isBehindProxy, isTrue);
      }
    });

    test('that make no sense are refused', () {
      for (final port in ['x', '-1', '65536', '80.5']) {
        expect(() => Config.read({'PORT': port}, []), _refuses('PORT must be a number'));
      }
      for (final origin in ['*', 'example.com', 'https://example.com/', 'https://*.example.com']) {
        expect(
          () => Config.read({'PHARMACY_WEB_ORIGIN': origin}, []),
          _refuses('PHARMACY_WEB_ORIGIN must be'),
        );
      }
      for (final unclear in ['n', 'none', 'fasle']) {
        expect(
          () => Config.read({'PHARMACY_BEHIND_PROXY': unclear}, []),
          _refuses('PHARMACY_BEHIND_PROXY must be 1 or 0'),
        );
      }
      expect(() => Config.read({}, ['--dmeo']), _refuses('Unknown option --dmeo'));
    });
  });

  group('the first start', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('pharmacy_first_'));
    tearDown(() => folder.deleteSync(recursive: true));

    // A new one for each test, because the server of the last one may still say something.
    late List<String> said;
    setUp(() => said = []);

    Future<_Started> start(
      Map<String, String> settings, {
      List<String> arguments = const [],
    }) async {
      final environment = {'DATA_DIR': folder.path, 'HOST': '127.0.0.1', 'PORT': '0', ...settings};
      final server = await PharmacyServer.start(
        Config.read(environment, arguments),
        say: said.add,
        hasher: Hasher(strong: cheap),
      );
      return _Started(server);
    }

    const phone = '98765 43210', password = 'blue kite';
    const settings = {'PHARMACY_ADMIN_PHONE': phone, 'PHARMACY_ADMIN_PASSWORD': password};

    test('makes up a password for the admin and tells it once', () async {
      final server = await start({'PHARMACY_ADMIN_PHONE': phone});
      final made = RegExp(r'\s([a-z2-9]{4}-[a-z2-9]{4}-[a-z2-9]{4})\s')
          .firstMatch(said.single)![1]!;
      final boss = await server.signIn(phone, made);
      expect(boss.session.role, Role.admin);
      expect((await server.signInAs(phone, password: password)).outcome, '409 bad-login');

      await server.stop();
      final again = await start({});
      expect(said, hasLength(1));
      expect((await again.signInAs(phone, password: made)).status, 200);
    });

    test('takes the password it is given and does not repeat it', () async {
      final server = await start(settings);
      expect(said, isEmpty);
      await server.signIn(phone, password);
    });

    test('makes nothing when there cannot be an admin', () async {
      for (final (changed, because) in [
        ({'PHARMACY_ADMIN_PHONE': ''}, 'Set PHARMACY_ADMIN_PHONE to the phone number'),
        ({'PHARMACY_ADMIN_PHONE': '12'}, 'The admin account could not be created'),
        ({'PHARMACY_ADMIN_PASSWORD': '123456'}, 'The admin account could not be created'),
      ]) {
        await expectLater(start({...settings, ...changed}), _refuses(because));
      }
      expect([for (final f in folder.listSync()) f.uri.pathSegments.last], ['lock']);
      await (await start(settings)).signIn(phone, password);
    });

    test('leaves the shop closed until the admin has set it up', () async {
      final server = await start({...settings, 'PHARMACY_SHOP_NAME': 'Green Cross'});
      final hello = await server.send('GET', '/v1/hello');
      expect(hello.json, {
        'app': 'medicine-app',
        'protocol': 1,
        'name': 'Green Cross',
        'open': false,
      });

      final boss = await server.signIn(phone, password);
      final live = await boss.live();
      await live.reach(0);
      final shop = live.db.shop;
      expect(live.db.all(Col.categories), isNotEmpty);
      expect(live.db.all(Col.products), isEmpty);
      expect(live.db.all(Col.users).map((u) => u.name), ['Admin']);
      expect(live.db.all(Col.audit), isEmpty);

      await boss.saveSettings(
        shop.copyWith(
          addressLine: '1 Main Road',
          at: const GeoPoint(12.97, 77.64),
          opensAt: 0,
          closesAt: 24 * 60,
        ),
      );
      await boss.setShopOpen(true);
      expect((await server.send('GET', '/v1/hello')).json['open'], isTrue);
    });

    test('does not take a folder with photos only for a new shop', () async {
      Directory('${folder.path}/photos').createSync();
      await expectLater(start(settings), _refuses('the shop itself is missing'));
      expect(folder.listSync().whereType<File>().map((f) => f.lengthSync()), [0]);
    });

    test('of the demo lets everybody in, beside the real shop', () async {
      await (await start(settings)).stop();
      final before = [for (final f in folder.listSync()) f.path];

      final demo = await start({}, arguments: ['--demo']);
      for (final MapEntry(key: role, value: phone) in demoLogins.entries) {
        final someone = await demo.signIn(phone, demoPassword);
        expect(someone.session.role, role);
      }
      expect((await demo.signInAs(phone, password: password)).outcome, '409 bad-login');
      final after = [for (final f in folder.listSync()) f.path];
      expect(after.toSet().difference(before.toSet()), {'${folder.path}/demo'});
    });

    test('of the demo can have a password that not everybody knows', () async {
      const own = 'only for reviewers';
      await expectLater(
        start({'PHARMACY_DEMO_PASSWORD': 'short'}, arguments: ['--demo']),
        _refuses('PHARMACY_DEMO_PASSWORD must have from 6'),
      );
      final demo = await start({'PHARMACY_DEMO_PASSWORD': own}, arguments: ['--demo']);
      for (final phone in demoLogins.values) {
        expect((await demo.signInAs(phone, password: demoPassword)).outcome, '409 bad-login');
        expect((await demo.signInAs(phone, password: own)).status, 200);
      }
    });

    test('of the demo keeps the accounts that everybody uses', () async {
      final demo = await start({}, arguments: ['--demo']);
      Future<Phone> enter(Role role) => demo.signIn(demoLogins[role]!, demoPassword);
      final customer = await enter(Role.customer), owner = await enter(Role.admin);
      final rider = demoIds[Role.rider]!;
      const next = 'blue kite';
      for (final (who, method, args) in [
        (customer, 'deleteAccount', {'password': demoPassword}),
        (customer, 'changePassword', {'current': demoPassword, 'next': next}),
        (customer, 'updateProfile', {'phone': '55500 12345'}),
        (owner, 'setUserStatus', {'id': rider, 'status': UserStatus.blocked.name}),
        (owner, 'resetPassword', {'id': rider, 'next': next}),
      ]) {
        final answer = await who.tryCall(method, args);
        expect(answer.outcome, '409 shared', reason: method);
        expect('${answer.json}', contains('55500'));
      }
      await customer.call('updateProfile', {
        'name': 'Somebody',
        'phone': demoLogins[Role.customer],
      });
      for (final role in Role.values) {
        await enter(role);
      }

      // What somebody creates is theirs.
      const mine = '55500 12345';
      final form = SignUp(name: 'Reviewer', phone: mine, password: next, acceptsTerms: true);
      expect((await demo.send('POST', '/v1/signup', body: form.toJson())).status, 200);
      final own = await demo.signIn(mine, next);
      final staff = await owner.tryCall('createStaff', {
        'name': 'New Helper',
        'phone': '55500 54321',
        'role': Role.support.name,
        'password': next,
      });
      expect(staff.outcome, '200');
      await own.call('deleteAccount', {'password': next});
      expect((await demo.signInAs(mine, password: next)).outcome, '409 bad-login');
    });
  });
}
