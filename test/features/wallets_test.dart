import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/admin/admin_paths.dart';
import 'package:pharmacy/features/admin/manage/wallet_book.dart';
import 'package:pharmacy/features/staff/month_bar.dart';
import 'package:pharmacy/features/staff/staircase.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';

/// A moment in June 2026. The 18th, a Thursday, is today.
DateTime _june(int day, [int hour = 10]) => DateTime(2026, 6, day, hour);

var _made = 0;

LedgerEntry _entry(
  String userId,
  int amount,
  DateTime at, {
  LedgerKind kind = LedgerKind.wallet,
  String? order,
  String title = '',
  String? id,
}) => LedgerEntry(
  id: id ?? 'led_test_${_made++}',
  userId: userId,
  kind: kind,
  amount: amount,
  title: title,
  orderId: order,
  at: at,
);

extension on TestApp {
  /// The one large sum on the page.
  Money get total => tester.widget<RollingMoney>(find.byType(RollingMoney)).value;
  List<Stair> get stairs => tester.widget<Staircase>(find.byType(Staircase)).steps;

  Money get inWallets => Money(
    all
        .all(Col.ledger)
        .where((e) => e.kind == LedgerKind.wallet)
        .fold(0, (sum, e) => sum + e.amount),
  );

  Future<void> press(Finder what) async {
    for (var i = 0; i < 20 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -260));
      await settle(300);
    }
    Scrollable.ensureVisible(tester.element(what.first), alignment: 0.5).ignore();
    await settle(200);
    await tester.tap(what.first);
    await settle();
  }
}

Future<TestApp> _wallets(
  WidgetTester tester, {
  void Function(Db db)? prepare,
  Size size = phone,
  double text = 1,
}) async {
  final app = await startApp(
    tester,
    role: Role.admin,
    path: Paths.adminMore,
    size: size,
    text: text,
    prepare: prepare,
  );
  await app.push(AdminPaths.wallets);
  await app.settle();
  return app;
}

void main() {
  group('the book', () {
    test('tells what happened in a month, and who has what at its end', () {
      final book = WalletBook.of([
        _entry('a', 10000, DateTime(2026, 4, 3), title: 'Welcome reward'),
        _entry('a', -4000, DateTime(2026, 4, 9), order: 'o1'),
        _entry('b', 2500, DateTime(2026, 4, 30, 23), title: 'Sorry'),
        // The month itself.
        _entry('a', 1500, DateTime(2026, 5), order: 'o2'),
        _entry('c', 5000, DateTime(2026, 5, 10), title: 'Sorry'),
        _entry('a', -2000, DateTime(2026, 5, 20), order: 'o3'),
        _entry('b', -2500, DateTime(2026, 5, 31, 23), title: 'Account closed'),
        _entry('b', 40, DateTime(2026, 5, 12), kind: LedgerKind.points),
        // Not a wallet, and not in May.
        _entry('r', 99900, DateTime(2026, 5, 12), kind: LedgerKind.earning),
        _entry('c', 700, _june(1), title: 'Sorry'),
      ], DateTime(2026, 5));
      expect(book.before, const Money(8500));
      expect(book.back, const Money(1500));
      expect(book.credits, const Money(5000));
      expect(book.spent, const Money(2000));
      expect(book.closed, const Money(2500));
      expect(book.total, const Money(10500));
      expect(book.before + book.back + book.credits - book.spent - book.closed, book.total);
      expect(
        [for (final w in book.wallets) (w.userId, w.money.minor, w.points)],
        [('a', 5500, 0), ('c', 5000, 0), ('b', 0, 40)],
      );
      expect([for (final w in book.filled) w.userId], ['a', 'c']);
    });

    test('begins with the first month of which every entry is known', () {
      expect(WalletBook.firstMonth(const []), isNull);
      final lately = _entry('a', 100, DateTime(2026, 4, 20));
      expect(WalletBook.firstMonth([lately]), DateTime(2026, 4));
      final carried = _entry('b', 100, DateTime(2026, 3, 10), id: 'led_before_b_wallet');
      expect(WalletBook.firstMonth([lately, carried]), DateTime(2026, 4));
    });
  });

  group('the page', () {
    testWidgets('says what is owed, to whom, and how it came to that', (tester) async {
      final app = await _wallets(tester);
      final all = app.inWallets;
      expect(find.text('Total balance'), findsOneWidget);
      expect(app.total, all);
      expect(app.stairs.first.label, '1 Jun');
      expect(app.stairs.last, (label: 'Today', amount: all, sum: true));
      expect(Money.sum(app.stairs.sublist(0, app.stairs.length - 1).map((s) => s.amount)), all);

      final credit = app.stairs.where((s) => s.label == 'Credits').firstOrNull?.amount;
      app.as(app.me.id, 'creditWallet', {
        'userId': 'usr_harish',
        'amount': 5000,
        'reason': 'Sorry for the wait',
      });
      await app.settle();
      expect(app.total, all + const Money(5000));
      expect(
        app.stairs.singleWhere((s) => s.label == 'Credits').amount,
        (credit ?? Money.zero) + const Money(5000),
      );

      final owners = [for (final e in tester.widgetList<PanelRow>(find.byType(PanelRow))) e.title];
      expect(owners, isNotEmpty);
      final most = tester.widgetList<PanelRow>(find.byType(PanelRow)).first;
      await app.press(find.byType(PanelRow));
      expect(app.path, startsWith('/a/person/'));
      expect(find.textContaining(most.title), findsWidgets);
    });

    testWidgets('goes back month by month, and no further than it knows', (tester) async {
      final app = await _wallets(tester);
      final bar = tester.widget<MonthBar>(find.byType(MonthBar));
      expect(bar.latest, DateTime(2026, 6));
      expect(bar.earliest, isNotNull);
      while (find.bySemanticsLabel(RegExp(r'^\w+ 2026$')).evaluate().isNotEmpty) {
        final month = tester.widget<MonthBar>(find.byType(MonthBar)).month;
        if (month == bar.earliest) break;
        await tester.tap(find.byIcon(Icons.chevron_left_rounded).first);
        await app.settle();
        final end = DateTime(month.year, month.month);
        final then = app.all
            .all(Col.ledger)
            .where((e) => e.kind == LedgerKind.wallet && e.at.isBefore(end))
            .fold(0, (sum, e) => sum + e.amount);
        expect(app.total, Money(then));
      }
      expect(tester.widget<MonthBar>(find.byType(MonthBar)).month, bar.earliest);
      expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
      final last = dateLabel(DateTime(2026, bar.earliest!.month + 1, 0), _june(18));
      expect(find.text('On $last'), findsOne);
      expect(app.stairs.last.label, last);
    });

    testWidgets('hands over a table with names, in the state of that day', (tester) async {
      final sent = <ShareParams>[], before = Share.sender;
      Share.sender = (params) async {
        sent.add(params);
        return const ShareResult('', ShareResultStatus.success);
      };
      addTearDown(() => Share.sender = before);
      final app = await _wallets(tester);
      await tester.tap(find.bySemanticsLabel('Share'));
      await app.settle();
      final file = sent.single.files!.single;
      final rows = const LineSplitter().convert(utf8.decode(await file.readAsBytes()));
      expect(rows.first, contains('Name,Phone,Wallet,Points'));
      final book = WalletBook.of(app.all.all(Col.ledger), DateTime(2026, 6));
      expect(rows.skip(1).where((r) => r.isNotEmpty), hasLength(book.wallets.length));
      expect(sent.single.fileNameOverrides?.single ?? file.name, contains('2026-06-18'));
    });

    testWidgets('is calm when nobody has anything', (tester) async {
      await _wallets(
        tester,
        prepare: (db) {
          for (final e in db.all(Col.ledger).toList()) {
            if (e.kind == LedgerKind.wallet || e.kind == LedgerKind.points) {
              db.remove(Col.ledger, e.id);
            }
          }
        },
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Customers'), findsNothing);
      expect(find.text('Wallets are empty'), findsOne);
    });

    testWidgets('reads well with very large letters', (tester) async {
      final app = await _wallets(tester, size: const Size(320, 640), text: 2);
      expect(tester.takeException(), isNull);
      await app.press(find.byType(PanelRow));
      expect(app.path, startsWith('/a/person/'));
    });

    testWidgets('is on Manage, with what the riders are owed', (tester) async {
      final app = await startApp(tester, role: Role.admin, path: Paths.adminMore);
      final entries = app.all.all(Col.ledger);
      Money sum(LedgerKind kind, {String? who}) => Money(
        entries
            .where((e) => e.kind == kind && (who == null || e.userId == who))
            .fold(0, (sum, e) => sum + e.amount),
      );
      final riders = {
        for (final e in entries)
          if (e.kind == LedgerKind.earning) e.userId,
      };
      final pay = Money.sum(
        riders.map((id) => sum(LedgerKind.earning, who: id)).where((m) => m.isPositive),
      );
      expect(find.bySemanticsLabel('To pay, ${pay + app.inWallets}'), findsOne);
      await app.press(find.text('Wallets'));
      expect(app.path, AdminPaths.wallets);
    });
  });
}
