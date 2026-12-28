import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';
import 'package:pharmacy_server/src/limits.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  const next = 'blue kite';

  group('on the server', () {
    late TestServer server;
    late Phone cust;
    setUp(() async {
      server = await TestServer.start();
      cust = await server.phone('cust');
    });

    Future<int> statusOf(Phone phone) async => (await phone.tryCall('clearNotices')).status;

    test('a password is changed with the old one', () async {
      final tablet = await server.phone('cust');
      final wrong = await cust.tryCall('changePassword', {'current': 'wrong', 'next': next});
      expect(wrong.status, 409);
      expect(await statusOf(tablet), 200);

      await cust.changePassword(current: secret, next: next);
      expect((await server.signInAs(phoneOf['cust']!)).outcome, '409 bad-login');
      expect((await server.signInAs(phoneOf['cust']!, password: next)).status, 200);
      expect(await statusOf(cust), 200, reason: 'this is where it was done');
      expect(await statusOf(tablet), 401, reason: 'it may be in the wrong hands');
    });

    test('only one of two changes at the same moment can win', () async {
      final answers = await Future.wait([
        for (final password in [next, 'red kite'])
          cust.tryCall('changePassword', {'current': secret, 'next': password}),
      ]);
      expect(answers.map((a) => a.status).toSet(), {200, 409});
      final signIns = [
        for (final password in [next, 'red kite'])
          (await server.signInAs(phoneOf['cust']!, password: password)).status,
      ];
      expect(signIns, [for (final a in answers) a.status]);
    });

    test('an admin can set a new one for somebody else', () async {
      final boss = await server.phone('boss');
      await boss.resetPassword('cust', next);
      expect(await statusOf(cust), 401);
      expect((await server.signInAs(phoneOf['cust']!)).outcome, '409 bad-login');
      expect((await server.signInAs(phoneOf['cust']!, password: next)).status, 200);
      final other = await server.phone('other');
      final refused = await other.tryCall('resetPassword', {'id': 'boss', 'next': next});
      expect(refused.outcome, '403 denied');
      expect(await statusOf(boss), 200);
    });

    test('an admin can add people, who then sign in', () async {
      final boss = await server.phone('boss');
      await boss.createStaff(
        name: 'Second Rider',
        phone: '9333333333',
        role: Role.rider,
        password: next,
      );
      final answer = await server.signInAs('9333333333', password: next);
      expect(answer.json.str('role'), 'rider');
    });

    test('an account is deleted with its password', () async {
      final wrong = await cust.tryCall('deleteAccount', {'password': 'wrong'});
      expect(wrong.status, 409);
      expect(await statusOf(cust), 200);
      await cust.deleteAccount(secret);
      expect(await statusOf(cust), 401);
      expect((await server.signInAs(phoneOf['cust']!)).outcome, '409 bad-login');
      final books = (await server.onDisk()).books;
      expect(books.vault.keys, isNot(contains('cust')));
      expect(books.sessions, isEmpty);
    });

    test('something that is not a password is refused, not a mistake of the server', () async {
      for (final args in [
        {'next': next},
        {'current': secret},
        {'current': 7, 'next': next},
        {
          'current': secret,
          'next': ['x'],
        },
        {'current': secret, 'next': '123456'},
      ]) {
        final answer = await cust.tryCall('changePassword', args);
        expect(answer.status, inInclusiveRange(400, 409), reason: '$args');
      }
      expect(server.said, isEmpty);
      expect((await server.signInAs(phoneOf['cust']!)).status, 200);
    });

    test('they are kept as strong hashes only, wherever they came from', () async {
      final boss = await server.phone('boss');
      final newcomer = await server.applicant();
      await boss.createStaff(
        name: 'Helper',
        phone: '9333333333',
        role: Role.support,
        password: next,
      );
      await boss.resetPassword('other', next);
      await cust.changePassword(current: secret, next: next);
      final vault = (await server.onDisk()).books.vault;
      expect(vault, hasLength(phoneOf.length + 2));
      expect(vault.keys, contains(newcomer.id));
      // The engine itself would have made them with a single round.
      expect(vault.values, everyElement(startsWith('${cheap.rounds}:')));
      expect(vault.values.toSet(), hasLength(vault.length), reason: 'each has its own salt');
    });
  });

  group('the hasher', () {
    test('checks what it made, and takes nothing for an answer that is not there', () async {
      final hasher = Hasher(strong: cheap);
      final hash = await hasher.hash(secret);
      expect(await hasher.matches(secret, hash), isTrue);
      expect(await hasher.matches('wrong', hash), isFalse);
      expect(await hasher.matches(secret, null), isFalse);
      expect(await hasher.matches('', null), isFalse);
    });

    test('turns people away instead of letting them wait for ever', () async {
      final hasher = Hasher(strong: cheap, atOnce: 1);
      final all = await Future.wait([
        for (var i = 0; i < 50; i++)
          hasher
              .matches(secret, null)
              .then((_) => 'answered')
              .onError<SlowDown>((_, _) => 'turned away'),
      ]);
      expect(all.where((a) => a == 'answered'), hasLength(41));
      // Afterwards there is room again.
      expect(await hasher.matches(secret, null), isFalse);
    });

    test('is strong unless told otherwise', () {
      expect(Hasher().strong.rounds, greaterThanOrEqualTo(600000));
    });
  });
}
