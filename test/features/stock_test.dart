import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/mine.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/common/layout.dart';
import 'package:pharmacy/features/staff/shelves.dart';
import 'package:pharmacy/features/staff/step_button.dart';
import 'package:pharmacy/features/stock/bill.dart';
import 'package:pharmacy/features/stock/buying.dart';
import 'package:pharmacy/features/stock/product_draft.dart';
import 'package:pharmacy/features/stock/recalls.dart';
import 'package:pharmacy/features/stock/regulars.dart';
import 'package:pharmacy/features/stock/send_home_screen.dart';
import 'package:pharmacy/features/stock/till.dart';
import 'package:pharmacy/features/stock/widgets/bill_printer.dart';
import 'package:pharmacy/features/stock/widgets/live_pack.dart';
import 'package:pharmacy/features/stock/widgets/shelf_gauge.dart';
import 'package:pharmacy/features/stock/widgets/stock_row.dart';
import 'package:pharmacy/features/stock/widgets/till_bill.dart';
import 'package:pharmacy/features/stock/widgets/till_done.dart';
import 'package:pharmacy/features/stock/widgets/till_products.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';
import '../support/lossy_server.dart';

const _para = 'paracetamol-650', _ibu = 'ibuprofen-400', _cough = 'ors-orange';
const _paraCode = '8900412569091', _ibuCode = '8900412498612';
const _ananya = 'usr_ananya';

/// A round button, by what it says to a screen reader.
Finder round(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

/// Something that can be tapped, by the start of what a screen reader says.
Finder spoken(String start) => find.bySemanticsLabel(RegExp('^${RegExp.escape(start)}'));

/// A filter with or without a number.
Finder chip(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}(, \\d+)?\$'));

/// An amount in rolling figures.
Finder rolling(Money amount) =>
    find.byWidgetPredicate((w) => w is RollingMoney && w.value == amount, description: '$amount');

extension on TestApp {
  Product product(String id) => all.get(Col.products, id);
  int stock(String id) => product(id).stockOn(container.read(clockProvider)());

  CounterBill get bill => container.read(counterBillProvider);
  BillView get view => container.read(billViewProvider);
  TillStep get till => container.read(tillProvider);

  /// The last thing in the shop's log.
  String get lastEntry {
    final all_ = [...all.all(Col.audit)]..sort((a, b) => a.at.compareTo(b.at));
    return '${all_.last.action}, ${all_.last.details}';
  }

  /// Sales over the counter, newest first.
  List<Order> get sales =>
      [...all.all(Col.orders).where((o) => o.isCounter)]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Goes over from the demo to a pharmacy's own server.
  Future<LossyServer> connect() => connectTo(LossyServer.new, Role.shopkeeper);

  /// Scrolls until [what] exists and brings it to the middle.
  Future<void> bring(Finder what) async {
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -260));
      await settle(250);
    }
    final target = tester.element(what.first);
    if (Scrollable.maybeOf(target) != null) {
      Scrollable.ensureVisible(target, alignment: 0.5).ignore();
      await settle(200);
    }
  }

  Future<void> press(Finder what, [int ms = 900]) async {
    await bring(what);
    await tester.tap(what.first);
    await settle(ms);
  }

  Future<void> pressText(String words, [int ms = 900]) => press(find.text(words), ms);

  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is AppField && w.label == label || w is MoneyField && w.label == label,
      description: 'field $label',
    ),
    matching: find.byType(EditableText),
  );

  /// Into the topmost field of that name: a sheet lies over its page.
  Future<void> type(String label, String words) async {
    await bring(field(label));
    await tester.enterText(field(label).last, words);
    await settle(300);
  }

  String typed(String label) => tester.widget<EditableText>(field(label).last).controller.text;

  /// Types into the search box, as a finger or a scanner would.
  Future<void> search(String words, {bool enter = false}) async {
    await tester.enterText(find.byType(SearchPill), words);
    if (enter) await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(600);
  }

  /// A scanner that types without anybody having tapped a field.
  Future<void> scan(String code, [int ms = 600]) async {
    for (final letter in code.split('')) {
      await simulateKeyDownEvent(LogicalKeyboardKey(letter.codeUnitAt(0)), character: letter);
      await simulateKeyUpEvent(LogicalKeyboardKey(letter.codeUnitAt(0)));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(ms);
  }

  Future<void> fill(Map<String, int> items) async {
    container.read(counterBillProvider.notifier).restore(CounterBill(items: items));
    await settle(400);
  }

  /// Text as large as somebody chose it in the settings.
  Future<void> letters(double size) async {
    container.read(settingsProvider.notifier).change((s) => s.copyWith(textScale: size));
    await settle();
  }

  /// A walk-in customer at the shop's other till.
  void sellElsewhere(String id, int qty) => as(person(Role.admin).id, 'counterSale', {
    'items': [CartItem(productId: id, qty: qty).toJson()],
    'method': PayMethod.cash.name,
    'customerName': '',
    'customerPhone': '',
    'rxChecked': true,
    'doctorName': '',
  });
}

/// Catches what is shared.
List<ShareParams> _catchShares() {
  final shared = <ShareParams>[], before = Share.sender;
  Share.sender = (params) async {
    shared.add(params);
    return const ShareResult('', ShareResultStatus.success);
  };
  addTearDown(() => Share.sender = before);
  return shared;
}

Product _product({
  String id = 'p',
  String name = 'Thing',
  int stock = 0,
  int lowAt = 10,
  List<StockBatch>? batches,
  DateTime? createdAt,
  bool needsRx = false,
}) => Product(
  id: id,
  name: name,
  salt: 'Salt',
  maker: 'Maker',
  categoryId: 'c',
  form: DosageForm.tablet,
  pack: 'Strip of 10 tablets',
  mrp: Money.of(100),
  price: Money.of(90),
  lowAt: lowAt,
  needsRx: needsRx,
  batches:
      batches ?? [if (stock > 0) StockBatch(batchNo: 'A1', expiry: DateTime(2028), qty: stock)],
  createdAt: createdAt ?? DateTime(2025),
);

void main() {
  final now = DateTime(2026, 6, 18, 11, 20);

  group('how much to buy', () {
    int packs(Product p, int sold) => packsToBuy(p, sold: sold, now: now);

    test('is what sells in thirty days plus the reserve, minus the shelf', () {
      expect(packs(_product(stock: 12), 30), 30 + 10 - 12);
      expect(packs(_product(), 30), 40);
      expect(packs(_product(stock: 40), 30), 0);
      expect(packs(_product(stock: 400), 30), 0);
    });

    test('is always enough to be above the low-stock level again', () {
      expect(packs(_product(stock: 3), 0), 8);
      expect(packs(_product(stock: 10), 0), 1);
      expect(packs(_product(lowAt: 0), 0), 1);
    });

    test('does not count on packs nobody will buy in time', () {
      StockBatch batch(String no, DateTime expiry, int qty) =>
          StockBatch(batchNo: no, expiry: expiry, qty: qty);
      // One a day, and only today and five more days to sell them in.
      expect(packs(_product(batches: [batch('A', DateTime(2026, 6, 23), 100)]), 30), 40 - 6);
      expect(packs(_product(batches: [batch('A', DateTime(2026, 6, 17), 100)]), 30), 40);
      expect(
        packs(
          _product(
            batches: [batch('A', DateTime(2026, 6, 23), 100), batch('B', DateTime(2028), 9)],
          ),
          30,
        ),
        40 - 15,
      );
    });

    test('measures something new by the days it was there', () {
      final fresh = _product(createdAt: DateTime(2026, 6, 8));
      expect(packs(fresh, 20), 60 + 10);
      // One good day does not make a trend.
      expect(packs(_product(createdAt: DateTime(2026, 6, 17)), 7), 30 + 10);
    });

    test('is asked for what is low or gone within a week, the most urgent first', () {
      final shelves = [
        _product(id: 'plenty', name: 'A', stock: 500),
        _product(id: 'low', name: 'B', stock: 9),
        _product(id: 'fast', name: 'C', stock: 60),
        _product(id: 'out', name: 'D'),
      ];
      final list = toBuy(shelves, const {'fast': 300, 'plenty': 30}, now);
      expect([for (final p in list) p.id], ['out', 'fast', 'low']);
      expect(toBuy([shelves.last.copyWith(active: false)], const {}, now), isEmpty);
    });

    test('is changed by hand until the packs come in', () {
      final low = _product(id: 'low', name: 'B', stock: 4), more = _product(id: 'more', stock: 90);
      List<BuyLine> list(Map<String, BuyChange> changes, [Product? now_]) =>
          buyList([now_ ?? low, more], const {'low': 6}, changes, now);
      expect(list(const {}).single, (product: low, qty: 12, suggested: 12, sold: 6));
      expect(list(const {'low': (qty: 20, stock: 4)}).single.qty, 20);
      expect(list(const {'low': (qty: 0, stock: 4)}), isEmpty);
      final added = list(const {'more': (qty: 5, stock: 90)});
      expect([for (final l in added) (l.product.id, l.qty)], [('low', 12), ('more', 5)]);
      // Twenty were bought and came in, so the change has done its work.
      final full = _product(id: 'low', name: 'B', stock: 24);
      expect(list(const {'low': (qty: 20, stock: 4)}, full), isEmpty);
      expect(
        list(const {'low': (qty: 20, stock: 4)}, _product(id: 'low', stock: 2)).single.qty,
        20,
      );
    });
  });

  test('the parts of a suggestion add up', () {
    for (final (stock, sold, lowAt) in [(3, 40, 10), (0, 0, 5), (5, 0, 5), (400, 12, 10)]) {
      final sum = buySum(
        _product(stock: stock, lowAt: lowAt),
        sold: sold,
        now: now,
      );
      final wanted = sum.sells + sum.reserve + sum.spare - sum.usable;
      expect(sum.packs, wanted < 0 ? 0 : wanted, reason: '$stock left, $sold sold, low at $lowAt');
      expect(
        sum.packs,
        packsToBuy(
          _product(stock: stock, lowAt: lowAt),
          sold: sold,
          now: now,
        ),
      );
    }
  });

  group('how long it lasts', () {
    String words(int stock, int sold) => paceWords(_product(stock: stock), sold, now);

    test('is said in days, months or not at all', () {
      expect(words(0, 5), 'Out of stock');
      expect(words(12, 30), 'Lasts about 12 days');
      expect(words(1, 30), 'Lasts about 1 day');
      expect(words(1, 60), 'Runs out today');
      expect(words(90, 30), 'Lasts about 3 months');
      expect(words(900, 30), 'Lasts over a year');
      expect(words(5, 0), 'No sales in 30 days');
    });

    test('counts sales of the last thirty days and no returns', () {
      final shop = buildDemoWorld(now).db;
      final orders = shop.all(Col.orders);
      final sold = unitsSold(orders, now);
      for (final id in [_para, _cough]) {
        expect(dailyUnits(orders, id, now), hasLength(30));
        expect(dailyUnits(orders, id, now).fold(0, (a, b) => a + b), sold[id] ?? 0);
      }
      expect(unitsSold(orders.map((o) => o.copyWith(status: OrderStatus.cancelled)), now), isEmpty);
    });
  });

  group('a product being typed', () {
    test('only brings along what was changed', () {
      final before = _product(stock: 5);
      final draft = ProductDraft(before)
        ..now = before.copyWith(price: Money.of(80), name: 'Thing ');
      expect(draft.changed, {ProductPart.price});
      final latest = before.copyWith(name: 'Renamed', price: Money.of(95), lowAt: 3);
      final saved = draft.onto(latest);
      expect((saved.name, saved.price, saved.lowAt), ('Renamed', Money.of(80), 3));
    });

    test('can lose its photo and its barcode', () {
      final before = _product().copyWith(photo: () => 'pic', barcode: () => '123456');
      final draft = ProductDraft(before)
        ..now = before.copyWith(photo: () => null, barcode: () => ' ');
      expect(draft.changed, {ProductPart.look, ProductPart.details});
      final saved = draft.onto(before);
      expect((saved.photo, saved.barcode), (null, null));
    });

    test('is not advertised once it needs a prescription', () {
      final before = _product().copyWith(featured: true);
      final draft = ProductDraft(before)..now = before.copyWith(needsRx: true);
      expect(draft.finished.featured, isFalse);
      expect(draft.onto(before).featured, isFalse);
    });

    test('is checked before it is sent', () {
      final fine = _product();
      final others = [
        _product(id: 'other', name: 'Other').copyWith(barcode: () => '123456'),
        fine.copyWith(barcode: () => '654321'),
      ];
      expect(ProductChecks.name('Thing'), isNull);
      expect(ProductChecks.name(' '), 'Enter the name');
      expect(ProductChecks.pack('Strip'), isNull);
      expect(ProductChecks.pack(''), 'Enter the pack size');
      const all = [Category(id: 'c', name: 'C')];
      expect(ProductChecks.category('c', all), isNull);
      expect(ProductChecks.category('gone', all), 'Choose a category');
      expect(ProductChecks.barcode(fine.copyWith(barcode: () => ' '), others), isNull);
      expect(ProductChecks.barcode(fine.copyWith(barcode: () => '654321'), others), isNull);
      expect(
        ProductChecks.barcode(fine.copyWith(barcode: () => '123456'), others),
        'Used by Other',
      );
      expect(ProductChecks.mrp(Money.of(32)), isNull);
      expect(ProductChecks.mrp(Money.zero), 'Add MRP');
      expect(ProductChecks.mrp(Money.of(890041256909)), 'Too high');
      expect(ProductChecks.price(Money.of(100), Money.of(100)), isNull);
      expect(ProductChecks.price(Money.of(101), Money.of(100)), 'Too high');
      expect(ProductChecks.price(Money.zero, Money.of(100)), 'Add price');
      expect(ProductChecks.lowAt(0), isNull);
      expect(ProductChecks.lowAt(null), '0 or more');
      expect(ProductChecks.maxPerOrder(1), isNull);
      expect(ProductChecks.maxPerOrder(0), '1 or more');
      expect(ProductChecks.wrongForCustomers(fine), isFalse);
      expect(ProductChecks.wrongForCustomers(fine.copyWith(uses: ['x' * 201])), isTrue);
      expect(ProductChecks.wrongForCustomers(fine.copyWith(alsoKnownAs: ['x' * 61])), isTrue);
    });

    test('says what its price is made of', () {
      final p = _product().copyWith(mrp: Money.of(32), price: Money.of(28.8));
      expect(priceParts(p), (discount: Money.of(3.2), gst: Money.of(1.37), profit: null));
      // What is left once the tax and the cost are paid.
      final bought = priceParts(p.copyWith(lastCost: () => Money.of(20)))!;
      expect(bought.profit, Money.of(28.8) - Money.of(1.37) - Money.of(20));
      expect(priceParts(p.copyWith(price: Money.of(32), gstPercent: 0)), (
        discount: Money.zero,
        gst: Money.zero,
        profit: null,
      ));
      expect(priceParts(p.copyWith(price: Money.of(33))), isNull);
      expect(priceParts(p.copyWith(price: Money.zero)), isNull);
      expect(priceBelow(Money.of(32), 10), Money.of(28.8));
    });

    test('has colours with names', () {
      for (final (colour, name) in [...packColours, ...trimColours]) {
        expect(colourName(colour), name);
      }
      expect(colourName(0xFF2358D6), isIn(['Blue', 'Navy']));
    });
  });

  Future<TestApp> shopkeeper(
    WidgetTester tester, [
    String path = Paths.shopStock,
    void Function(Db db)? prepare,
  ]) => startApp(tester, role: Role.shopkeeper, path: path, prepare: prepare);

  Finder row(String name) => find.widgetWithText(StockRow, name);

  group('the shelves', () {
    testWidgets('filter what is low, out, expiring, expired and hidden', (tester) async {
      final app = await shopkeeper(tester);
      expect(find.text('79 products'), findsOne);
      expect(chip('Low stock, 6'), findsOne);
      for (final (label, many) in [
        ('Low stock', 6),
        ('Out of stock', 2),
        ('Expiring', 4),
        ('Expired', 1),
      ]) {
        await app.press(chip(label));
        expect(find.text(many == 1 ? '1 product' : '$many products'), findsOne, reason: label);
      }
      await app.press(chip('Hidden'));
      expect(find.text('No hidden products'), findsOne);
      // The first row of what is low is what is sold out.
      await app.press(chip('Low stock'));
      expect(tester.widget<StockRow>(find.byType(StockRow).first).product.batches, isEmpty);
    });

    testWidgets('are searched by name, ingredient and barcode', (tester) async {
      final app = await shopkeeper(tester);
      await app.search('ibuprofen');
      expect(row('Ibuprofen 400'), findsOne);
      expect(find.text('Order list'), findsNothing);
      await app.search('xyz');
      expect(find.text('No products found'), findsOne);
      await app.pressText('Clear search');
      expect(find.text('79 products'), findsOne);
      // A scanner ends with enter, and then there is only one product it can mean.
      await app.search(_ibuCode, enter: true);
      expect(app.path, Paths.shopProduct(_ibu));
      app.router.pop();
      await app.settle();
      expect(find.text('79 products'), findsOne);
    });

    testWidgets('say where a search only looked', (tester) async {
      final app = await shopkeeper(tester);
      await app.press(chip('Expired'));
      await app.search('ibuprofen');
      expect(find.text('Only searched in Expired'), findsOne);
      await app.pressText('Search all');
      expect(row('Ibuprofen 400'), findsOne);
    });

    testWidgets('are sorted by what matters', (tester) async {
      final app = await shopkeeper(tester);
      await app.press(spoken('Sorted by A to Z'));
      await app.pressText('Lowest stock');
      expect(app.product('calcium-d3-500').batches, isEmpty);
      expect(tester.widget<StockRow>(find.byType(StockRow).first).product.batches, isEmpty);
      await app.press(spoken('Sorted by Lowest stock'));
      await app.pressText('Best selling');
      final sold = app.container.read(unitsSoldProvider);
      final best = sold.values.reduce((a, b) => a > b ? a : b);
      expect(sold[tester.widget<StockRow>(find.byType(StockRow).first).product.id], best);
    });

    testWidgets('open on what another screen talks about', (tester) async {
      final app = await shopkeeper(tester);
      app.container.read(stockViewProvider.notifier).show(StockFilter.expiring);
      await app.settle();
      expect(find.text('4 products'), findsOne);
    });

    testWidgets('change by themselves when something is sold elsewhere', (tester) async {
      final app = await shopkeeper(tester);
      await app.search('paracetamol 650');
      final before = app.stock(_para);
      expect(find.bySemanticsLabel(RegExp('$before in stock')), findsWidgets);
      app.sellElsewhere(_para, 3);
      await app.settle();
      expect(find.bySemanticsLabel(RegExp('${before - 3} in stock')), findsWidgets);
    });

    testWidgets('let go of what is expired, with a way back', (tester) async {
      final app = await shopkeeper(tester);
      final gel = app.all
          .all(Col.products)
          .firstWhere((p) => p.batches.any((b) => b.batchNo == 'QLT7561'));
      bool there() => app.product(gel.id).batches.any((b) => b.batchNo == 'QLT7561');
      await app.press(chip('Expired'));
      await app.press(spoken('Remove 4 expired'), 600);
      expect(find.text('4 expired packs removed'), findsOne);
      expect(find.byType(StockRow), findsNothing);
      await app.pressText('Undo');
      expect(row(gel.name), findsOne);
      await app.settle(6000);
      expect(there(), isTrue);
      await app.press(spoken('Remove 4 expired'));
      expect(there(), isTrue, reason: 'it can still be taken back');
      await app.settle(6000);
      expect(there(), isFalse);
      expect(find.text('Nothing is expired'), findsOne);
      expect(app.lastEntry, contains('Expired'));
    });

    testWidgets('send what was cleared before the app goes away', (tester) async {
      final app = await shopkeeper(tester);
      await app.press(chip('Expired'));
      await app.press(spoken('Remove 4 expired'), 600);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(
        app.all.all(Col.products).any((p) => p.batches.any((b) => b.batchNo == 'QLT7561')),
        isFalse,
      );
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await app.settle();
    });

    testWidgets('scroll through hundreds of products', (tester) async {
      final app = await shopkeeper(tester, Paths.shopStock, (db) {
        final one = db.get(Col.products, _para);
        for (var i = 0; i < 600; i++) {
          db.put(Col.products, one.copyWith(id: 'x$i', name: 'Extra $i', barcode: () => null));
        }
      });
      expect(find.text('679 products'), findsOne);
      expect(find.byType(StockRow).evaluate().length, lessThan(20));
      await tester.fling(find.byType(CustomScrollView).last, const Offset(0, -2400), 6000);
      await app.settle(2000);
      expect(find.byType(StockRow).evaluate().length, inInclusiveRange(4, 20));
    });

    testWidgets('say so when there is nothing yet', (tester) async {
      final app = await shopkeeper(tester, Paths.shopStock, (db) {
        for (final p in [...db.all(Col.products)]) {
          db.remove(Col.products, p.id);
        }
      });
      expect(find.text('No products yet'), findsOne);
      await app.pressText('Add product');
      expect(app.path, Paths.newProduct);
    });

    testWidgets('say how much there is to order, and what is on its way', (tester) async {
      final app = await shopkeeper(tester);
      final toBuy = app.container.read(buyListProvider).length;
      expect(spoken('Order list, $toBuy products to buy'), findsOne);
      expect(find.text('Receive'), findsOne);
      // What sells well elsewhere has to be bought too.
      app.sellElsewhere(_para, app.stock(_para));
      await app.settle();
      expect(spoken('Order list, ${toBuy + 1} products to buy'), findsOne);
      for (final label in ['Low stock', 'Out of stock']) {
        await app.press(chip(label));
        expect(find.text('Order list').hitTestable(), findsOne, reason: label);
        expect(find.text('Categories').hitTestable(), findsNothing, reason: label);
      }
      await app.press(chip('Expiring'));
      expect(find.text('Order list').hitTestable(), findsNothing, reason: 'nothing to buy there');
    });

    testWidgets('tell apart what several companies make', (tester) async {
      final app = await shopkeeper(tester);
      await app.search('paracetamol 650');
      final twins = [
        for (final p in app.all.all(Col.products))
          if (p.name == 'Paracetamol 650') p,
      ];
      expect(twins, hasLength(3));
      for (final p in twins) {
        expect(row('Paracetamol 650'), findsNWidgets(3));
        expect(find.text('${p.price}  ${p.maker.split(' ').first}'), findsOne);
      }
    });

    testWidgets('keep their shape at every text size', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopStock,
        size: const Size(360, 780),
      );
      Rect at(Finder what) => tester.getRect(what.first);
      for (final size in const [0.92, 1.0, 1.1, 1.2, 1.3]) {
        await app.letters(size);
        await app.settle();
        final list = at(find.text('Order list')), shelves = at(find.text('Categories'));
        expect(list.top, shelves.top, reason: 'side by side at $size');
        expect(list.right + Gap.m, lessThan(shelves.left), reason: 'at $size');
        final box = at(find.text('On the way')), open = at(find.text('Receive'));
        expect((box.center.dy - open.center.dy).abs(), lessThan(20), reason: 'at $size');
        expect(box.right + Gap.m, lessThan(open.left), reason: 'at $size');
        // The pack, what it is called and how many there are, from left to right.
        final row = find.byType(StockRow).first;
        final art = at(find.descendant(of: row, matching: find.byType(PackHero)));
        final name = at(find.descendant(of: row, matching: find.byType(Text)));
        final left = at(find.descendant(of: row, matching: find.byType(ShelfCount)));
        expect(art.right + Gap.m, lessThanOrEqualTo(name.left), reason: 'at $size');
        expect(name.right + Gap.m, lessThanOrEqualTo(left.left), reason: 'at $size');
        expect(left.right, lessThanOrEqualTo(360 - Gap.page), reason: 'at $size');
      }
    });
  });

  testWidgets('the shelves lead to a product, a new one and the categories', (tester) async {
    final app = await shopkeeper(tester);
    await app.press(round('Add product'));
    expect(app.path, Paths.newProduct);
    app.router.pop();
    await app.settle();
    await app.pressText('Categories');
    expect(app.path, Paths.shopCategories);
    app.router.pop();
    await app.settle();
    await app.pressText('Absorbent cotton');
    expect(app.path, startsWith(Paths.shopProduct('')));
    expect(find.text('in stock'), findsOne);
    await app.press(round('Edit'));
    expect(app.path, endsWith('/edit'));
  });

  /// A button that fills its line or a small one, by its words.
  Finder button(String label) => find.widgetWithText(CapsuleButton, label);

  /// The chip of a batch that is there already.
  Finder known(String batchNo) =>
      find.descendant(of: find.byType(ChoiceChips<String>), matching: find.text(batchNo));

  group('one product', () {
    Future<TestApp> open(WidgetTester tester, String id, [void Function(Db db)? prepare]) async {
      final app = await shopkeeper(tester, Paths.shopStock, prepare);
      await app.push(Paths.shopProduct(id));
      return app;
    }

    testWidgets('shows its stock, its batches and its pace', (tester) async {
      final app = await open(tester, _para);
      final p = app.product(_para), sold = app.container.read(unitsSoldProvider)[_para] ?? 0;
      expect(find.text(paceWords(p, sold, now)), findsOne);
      expect(find.text('10% off'), findsOne);
      expect(find.text('MRP ₹32'), findsOne);
      await app.bring(find.text('KVP8804'));
      expect(find.text('Sells first'), findsOne);
      expect(
        tester.getTopLeft(find.text('KVP9457')).dy,
        lessThan(tester.getTopLeft(find.text('KVP8804')).dy),
        reason: 'what expires first is on top',
      );
      await app.bring(find.text('Sales'));
      expect(find.text('$sold  sold in 30 days'), findsOne);
    });

    testWidgets('says "Out of stock" once, and offers to add some', (tester) async {
      final app = await open(tester, 'calcium-d3-500');
      expect(find.text('Out of stock'), findsOne);
      expect(find.text('in stock'), findsNothing);
      expect(find.text('Batches'), findsNothing, reason: 'there are none');
      await app.pressText('Add stock');
      await app.type('Batch number', 'cal1');
      await app.press(spoken('Aug 2027'));
      await app.press(spoken('10 more'));
      await app.press(spoken('10 more'));
      await app.pressText('Add 20 packs');
      expect(find.text('Out of stock'), findsNothing);
      expect(find.text('in stock'), findsOne);
      expect(find.text('CAL1'), findsOne);
      expect(find.text('Sells first'), findsNothing, reason: 'it is the only one');
    });

    testWidgets('takes in a delivery', (tester) async {
      final app = await open(tester, _para);
      final before = app.stock(_para);
      await app.pressText('Add stock');
      await app.press(button('Add stock').last);
      expect(find.text('Enter the batch number'), findsOne);
      expect(find.text('Choose the expiry month'), findsOne);
      expect(find.text('Enter the number of packs'), findsOne);
      await app.type('Batch number', 'new77');
      await app.press(spoken('2028'));
      await app.press(spoken('Aug 2028'));
      await app.press(spoken('10 more'));
      await app.press(spoken('50 more'));
      await app.press(spoken('One more'));
      await app.pressText('Add 61 packs');
      final batch = app.product(_para).batches.firstWhere((b) => b.batchNo == 'NEW77');
      expect((batch.qty, batch.expiry), (61, DateTime(2028, 8, 31)));
      expect(app.stock(_para), before + 61);
      expect(find.text('61 packs added'), findsOne);
    });

    testWidgets('says what a pack leaves at the price it was bought for', (tester) async {
      final app = await open(tester, _para);
      final product = app.product(_para);
      String left(Money cost) =>
          leftWords(product.price, cost: cost, gstPercent: product.gstPercent);
      await app.pressText('Add stock');
      await app.bring(find.text(left(product.lastCost!)));
      await app.type('Cost per pack', '${product.price.minor / 100}');
      expect(left(product.price), startsWith('Loss'), reason: 'the tax is in the price');
      expect(find.text(left(product.price)), findsOne);
      await app.type('Cost per pack', '');
      expect(find.textContaining('Profit'), findsNothing);
      expect(find.textContaining('Loss'), findsNothing);
      await app.type('Cost per pack', '12.5');
      expect(find.text(left(Money.of(12.5))), findsOne);

      await app.type('Batch number', 'new78');
      await app.press(spoken('2028'));
      await app.press(spoken('Aug 2028'));
      await app.press(spoken('10 more'));
      await app.pressText('Add 10 packs');
      final batch = app.product(_para).batches.firstWhere((b) => b.batchNo == 'NEW78');
      expect((batch.cost, app.product(_para).lastCost), (Money.of(12.5), Money.of(12.5)));

      // A slip of the finger is put right on the batch itself.
      await app.pressText('NEW78');
      await app.pressText('₹12.50');
      await app.type('Cost per pack', '21.5');
      await app.press(button('Save').last);
      expect(app.product(_para).batches.last.cost, Money.of(21.5));
      expect(app.product(_para).lastCost, Money.of(21.5));
      expect(find.text('₹21.50'), findsOne);
      expect(find.text('Packs in stock'), findsOne, reason: 'back where it was opened');
    });

    testWidgets('puts more of the same batch together', (tester) async {
      final app = await open(tester, _para);
      final before = app.product(_para).batches.firstWhere((b) => b.batchNo == 'KVP8804').qty;
      await app.pressText('Add stock');
      await app.press(known('KVP8804'));
      expect(find.text('$before in stock, expires Apr 2028'), findsOne);
      expect(find.text('Expiry'), findsNothing, reason: 'one number has one date');
      await app.press(spoken('10 more'));
      await app.pressText('Add 10 packs');
      final batches = app.product(_para).batches.where((b) => b.batchNo == 'KVP8804');
      expect(batches.single.qty, before + 10);
    });

    testWidgets('is counted, with a reason', (tester) async {
      final app = await open(tester, _para);
      final before = app.product(_para).batches.firstWhere((b) => b.batchNo == 'KVP8804').qty;
      await app.pressText('KVP8804');
      expect(find.textContaining('Was '), findsNothing);
      await app.press(spoken('One less'));
      await app.press(spoken('One less'));
      expect(find.text('Was $before'), findsOne);
      await app.pressText('Damaged');
      await app.pressText('Save');
      final batch = app.product(_para).batches.firstWhere((b) => b.batchNo == 'KVP8804');
      expect(batch.qty, before - 2);
      expect(app.lastEntry, contains('Damaged'));
      expect(find.text('Batch KVP8804: ${before - 2} in stock'), findsOne);
    });

    testWidgets('loses a batch when none of it is left', (tester) async {
      final app = await open(tester, _para);
      await app.pressText('KVP9457');
      await tester.enterText(
        find
                .descendant(of: find.byType(BottomSheet), matching: find.byType(EditableText))
                .evaluate()
                .isEmpty
            ? find.byType(EditableText).last
            : find.descendant(of: find.byType(BottomSheet), matching: find.byType(EditableText)),
        '0',
      );
      await app.settle(300);
      await app.pressText('Remove batch');
      expect(app.product(_para).batches.any((b) => b.batchNo == 'KVP9457'), isFalse);
      expect(find.text('Batch KVP9457 removed'), findsOne);
    });

    testWidgets('is hidden and shown again', (tester) async {
      final app = await open(tester, _para);
      await app.pressText('Show in shop');
      expect(app.product(_para).active, isFalse);
      expect(find.text('Cannot be ordered or sold'), findsOne);
      await app.pressText('Show in shop');
      expect(app.product(_para).active, isTrue);
      expect(find.text('Cannot be ordered or sold'), findsNothing);
    });

    testWidgets('is put forward, unless it needs a prescription', (tester) async {
      final app = await open(tester, _para);
      final before = app.product(_para).featured;
      await app.pressText('Featured');
      expect(app.product(_para).featured, !before);
      app.router.pop();
      await app.settle();
      await app.push(Paths.shopProduct(_ibu));
      await app.pressText('Featured');
      expect(app.product(_ibu).featured, isFalse);
      expect(find.text('Not for prescription medicines'), findsOne);
    });

    testWidgets('shows what customers wrote, without what was reported', (tester) async {
      final app = await open(tester, _para);
      final all = app.all.all(Col.reviews).where((r) => r.productId == _para && !r.hidden).toList();
      final stars = app.product(_para).rating.toStringAsFixed(1);
      await app.bring(find.text('$stars (${all.length})'));
      await app.pressText('Reviews');
      expect(find.text('All reviews'), findsOne);
      for (final review in all) {
        final words = find.text(paired(review.text));
        expect(words, findsOne);
        await app.press(find.bySemanticsLabel('Report the review of ${review.userName}'));
        await app.pressText('Private details');
        await app.pressText('Send report');
        expect(words, findsNothing);
      }
      expect(find.text('No reviews yet').hitTestable(), findsOne);
      expect(app.all.all(Col.threads).where((t) => t.isReport), hasLength(all.length));
      app.router.pop();
      await app.settle();
      expect(find.text('All reviews'), findsNothing);
      expect(find.text('$stars (${all.length})'), findsOne, reason: 'the shop looks at them first');
      await app.pressText('Reviews');
      expect(find.text('All reviews'), findsNothing, reason: 'there is nothing left to read');
    });

    testWidgets('says so when it is gone', (tester) async {
      final app = await open(tester, 'no-such-id');
      expect(find.text('Product not found'), findsOne);
      await app.pressText('Back to stock');
      expect(app.path, Paths.shopStock);
    });
  });

  group('a recalled batch', () {
    const no = 'KVP9457';
    StockBatch? batchOf(TestApp app) =>
        app.product(_para).batches.where((b) => b.batchNo == no).firstOrNull;

    /// A bill at the till, with a number for the shop to call.
    void sellTo(TestApp app, String name, String phone) =>
        app.as(app.person(Role.shopkeeper).id, 'counterSale', {
          'items': [const CartItem(productId: _para, qty: 2).toJson()],
          'method': PayMethod.cash.name,
          'customerName': name,
          'customerPhone': phone,
          'rxChecked': true,
          'doctorName': '',
        });

    /// The order that still stands in the shop with some of it in its bag.
    Order bagIn(TestApp app) => app.all
        .all(Col.orders)
        .firstWhere(
          (o) =>
              o.status.index < OrderStatus.pickedUp.index &&
              o.lines.any((l) => l.batches.any((b) => b.batchNo == no && b.out > 0)),
        );

    Future<TestApp> open(WidgetTester tester, {bool recalled = false}) async {
      final app = await shopkeeper(tester, Paths.shopStock);
      sellTo(app, 'Nazia', '55501 23456');
      if (recalled) {
        app.as(app.person(Role.admin).id, 'recallBatch', {
          'id': _para,
          'batchNo': no,
          'reason': 'May be too weak',
        });
      }
      await app.push(Paths.shopProduct(_para));
      return app;
    }

    test('is about people, not about orders', () {
      BatchBuyer time(String id, String phone, Told told, [int day = 1]) => BatchBuyer(
        orderId: id,
        number: id,
        name: 'Somebody',
        phone: phone,
        qty: 1,
        at: DateTime(2026, 6, day),
        told: told,
      );
      final buyers = buyersOf([
        time('o6', '', Told.no, 6),
        time('o5', '1', Told.yes, 5),
        time('o4', '2', Told.sent, 4),
        time('o3', '2', Told.no, 3),
        time('o2', '3', Told.no, 2),
        time('o1', '', Told.no),
      ]);
      expect(
        [for (final b in buyers) b.phone],
        ['3', '2', '1', '', ''],
        reason: 'whom the app cannot tell first, and whom nobody can call last',
      );
      expect((buyers[1].packs, buyers[1].toldBy(null)), (2, Told.sent));
      final recall = Recall(reason: 'x', at: DateTime(2026, 6, 6), told: const ['o3']);
      expect(buyers[1].toldBy(recall), Told.yes, reason: 'one call is enough for both orders');
      expect(buyers[1].tickedIn(recall), ['o3']);
      expect(buyers.last.canHear(null), isFalse);
    });

    testWidgets('is called back from where it is counted', (tester) async {
      final app = await open(tester);
      final before = app.stock(_para), packs = batchOf(app)!.qty;
      await app.pressText(no);
      await app.pressText('Recalled');
      expect(find.text('Packs in stock'), findsNothing, reason: 'the count does not matter');
      expect(find.text('$packs packs will be off sale'), findsOne);
      expect(find.text('14 customers to inform'), findsOne);
      expect(find.textContaining(bagIn(app).number), findsOne);
      await app.press(button('Recall batch'));
      expect(find.text('Enter a reason'), findsOne);
      expect(batchOf(app)!.recalled, isNull);
      await app.pressText('May be too weak');
      expect(app.typed('Message to customers'), 'May be too weak');
      await app.press(button('Recall batch'), 1500);
      expect(batchOf(app)!.recalled!.reason, 'May be too weak');
      expect(app.stock(_para), before - packs, reason: 'nobody can buy it any more');
      expect(find.text('Recalled'), findsOne);
      expect(find.text('14 customers to inform'), findsOne, reason: 'people come before packs');
      expect(
        tester.getTopLeft(find.text(no)).dy,
        lessThan(tester.getTopLeft(find.text('KVP8804')).dy),
        reason: 'it is what somebody has to see to first',
      );
      expect(find.text('Sells first'), findsNothing, reason: 'one batch is left to sell');
    });

    testWidgets('is in sight when it has gone to the top of the list', (tester) async {
      final app = await open(tester);
      final last = find.text('KVP8804');
      await app.bring(last);
      // Just below the title bar, with the other batches behind it.
      await tester.drag(
        find.byType(CustomScrollView).last,
        Offset(0, 140 - tester.getTopLeft(last).dy),
      );
      await app.settle();
      await tester.tap(last);
      await app.settle();
      await app.pressText('Recalled');
      await app.pressText('May be too weak');
      await app.press(button('Recall batch'), 1500);
      expect(find.text('Recalled').hitTestable(), findsOne);
    });

    testWidgets('may be sold out by now', (tester) async {
      final app = await shopkeeper(tester, Paths.shopStock);
      app.as(app.person(Role.shopkeeper).id, 'adjustStock', {
        'id': _para,
        'batchNo': no,
        'qty': 0,
        'reason': 'Counted',
      });
      await app.push(Paths.shopProduct(_para));
      expect(find.text(no), findsNothing);
      await app.pressText('Recall batch');
      await app.type('Batch number', no.toLowerCase());
      await app.settle(900);
      expect(find.text('None in stock'), findsOne);
      await app.type('Message to customers', 'Wrong label');
      await app.press(button('Recall batch'), 1500);
      expect((batchOf(app)!.qty, batchOf(app)!.recalled!.reason), (0, 'Wrong label'));
      await app.bring(find.text(no));
      expect(find.text('13 customers to inform'), findsOne);
      // A number that nobody has ever seen is most likely a slip.
      await app.pressText('Recall batch');
      await app.type('Batch number', no);
      await app.settle(900);
      expect(find.text('Already recalled'), findsOne);
      expect(button('Recall batch'), findsNothing);
      await app.type('Batch number', 'KVP9999');
      await app.settle(900);
      await app.pressText('Wrong label');
      await app.press(button('Recall batch'));
      expect(find.textContaining('Batch KVP9999 was never in stock'), findsOne);
    });

    testWidgets('says whom to call, and remembers who was told', (tester) async {
      final app = await open(tester, recalled: true);
      await app.pressText(no);
      expect(find.text('Recalled today'), findsOne);
      expect(find.text('customers to inform'), findsOne);
      Finder left(int n) => find.byWidgetPredicate((w) => w is RollingNumber && w.value == n);
      expect(left(14), findsWidgets);
      final nazia = find.text('Nazia');
      expect(
        tester.getTopLeft(nazia.first).dy,
        lessThan(tester.getTopLeft(find.text('Message sent').first).dy),
        reason: 'the app has told the others already',
      );
      expect(find.text('Not informed'), findsOne);
      final opened = <Uri>[], was = Launch.opener;
      Launch.opener = (uri, _) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => Launch.opener = was);
      await app.press(round('Call Nazia'));
      expect(opened.single.scheme, 'tel');
      expect(phoneKey(opened.single.path), '5550123456');
      await app.press(nazia);
      expect(find.text('Informed'), findsOne);
      expect(left(13), findsWidgets);
      expect(batchOf(app)!.recalled!.told, hasLength(1));
      await app.press(nazia);
      expect(find.text('Not informed'), findsOne);
      expect(batchOf(app)!.recalled!.told, isEmpty);
      // Whoever reads it in the app needs no call.
      final ananya = app.person(Role.customer);
      app.as(ananya.id, 'readNotices', {});
      await app.press(nazia);
      expect(left(12), findsWidgets);
      await app.bring(find.text('Message read'));
      await app.bring(find.text('10 without phone number'));
      expect(find.text('Walk-in customer'), findsNothing);
      await app.pressText('10 without phone number');
      await app.bring(find.text('Walk-in customer'));
    });

    testWidgets('goes back to the wholesaler', (tester) async {
      final app = await open(tester, recalled: true);
      final packs = batchOf(app)!.qty;
      await app.pressText(no);
      expect(find.text('Return $packs packs'), findsOne);
      await app.press(button('Done'));
      expect(batchOf(app)!.qty, 0);
      expect(app.lastEntry, contains('Sent back'));
      expect(find.text('Return $packs packs'), findsNothing);
      expect(find.text('$packs packs returned'), findsOne);
      await app.pressText('Undo');
      expect(batchOf(app)!.qty, packs);
      expect(find.text('Return $packs packs'), findsOne);
    });

    testWidgets('leads to the bags that have some of it', (tester) async {
      final app = await open(tester, recalled: true);
      await app.pressText(no);
      expect(find.textContaining(' coming back'), findsOne);
      final order = bagIn(app);
      await app.pressText('Swap packs in ${order.number}');
      expect(app.path, Paths.shopOrder(order.id));
      app.router.pop();
      await app.settle();
      expect(app.path, Paths.shopProduct(_para), reason: 'the sheet did not stay in the way');
    });

    testWidgets('was a mistake, and whoever was called hears that too', (tester) async {
      final app = await open(tester, recalled: true);
      final before = app.stock(_para);
      await app.pressText(no);
      await app.press(find.text('Nazia'));
      await app.pressText('Undo recall');
      await app.pressText('Go back');
      expect(batchOf(app)!.recalled, isNotNull);
      await app.pressText('Undo recall');
      await app.press(button('Undo recall').last, 1500);
      expect(batchOf(app)!.recalled, isNull);
      expect(app.stock(_para), before + batchOf(app)!.qty);
      expect(find.text('Recall undone'), findsOne);
      expect(find.text('Call this customer again'), findsOne);
      expect(find.text('Not called yet'), findsOne);
      expect(round('Call Nazia'), findsOne);
      await app.press(find.text('Nazia'));
      expect(find.text('Informed'), findsOne);
      await app.pressText('Done');
      expect(find.text('Recalled'), findsNothing);
    });

    testWidgets('is not filled up again', (tester) async {
      final app = await open(tester, recalled: true);
      await app.pressText('Add stock');
      expect(known('KVP8804'), findsOne);
      expect(known(no), findsNothing);
      await app.type('Batch number', no);
      expect(find.text('Batch recalled. Do not sell these packs.'), findsOne);
      await app.press(spoken('10 more'));
      await app.press(spoken('2028'));
      await app.press(spoken('Aug 2028'));
      await app.pressText('Add 10 packs');
      expect(find.text('Batch recalled. Do not sell these packs.'), findsOne);
      expect(app.product(_para).batches, hasLength(2));
    });

    testWidgets('stands out in the list, and is not there without one', (tester) async {
      final app = await shopkeeper(tester);
      expect(chip('Recalled'), findsNothing);
      final packs = batchOf(app)!.qty;
      app.as(app.person(Role.admin).id, 'recallBatch', {
        'id': _para,
        'batchNo': no,
        'reason': 'May be too weak',
      });
      await app.settle();
      await app.press(chip('Recalled'));
      expect(find.text('1 product'), findsOne);
      expect(find.text('$packs recalled'), findsOne);
      expect(find.byType(StockRow), findsOne);
    });
  });

  group('the counter', () {
    Future<TestApp> till(WidgetTester tester, [void Function(Db db)? prepare]) =>
        shopkeeper(tester, Paths.shopCounter, prepare);

    /// Puts [items] on the bill and rings them up.
    Future<TestApp> sold(
      WidgetTester tester, {
      Map<String, int> items = const {_para: 3},
      List<String> notes = const [],
    }) async {
      final app = await till(tester);
      await app.fill(items);
      await app.pressText('Take payment');
      for (final note in notes) {
        await app.pressText(note, 300);
      }
      await app.pressText('Mark as paid', 2600);
      return app;
    }

    testWidgets('puts a tile on the bill with one tap', (tester) async {
      final app = await till(tester);
      expect(find.text('No items yet'), findsOne);
      final first = app.container.read(quickPicksProvider).first, p = app.product(first);
      await app.press(spoken('Add ${p.name}'));
      await app.press(spoken('Add ${p.name}'));
      expect(app.bill.items, {first: 2});
      expect(app.view.total, (p.price * 2).round());
      expect(spoken('Add ${p.name}, 2 on the bill'), findsOne);
      await app.press(spoken('One less ${p.name}'));
      expect(app.bill.items, {first: 1});
    });

    testWidgets('adds a scanned barcode at once and clears the field', (tester) async {
      final app = await till(tester);
      EditableText field() => tester.widget(find.byType(EditableText));
      await app.search(_paraCode, enter: true);
      expect(app.bill.items, {_para: 1});
      expect(field().controller.text, isEmpty);
      // The keyboard is gone and shows the bill, and the next scan needs no tap either.
      expect(field().focusNode.hasFocus, isFalse);
      await app.scan(_paraCode);
      expect(app.bill.items, {_para: 2});
      await app.search('8900000000000', enter: true);
      expect(find.text('Unknown barcode 8900000000000'), findsOne);
      expect(app.bill.items, {_para: 2});
    });

    testWidgets('hears a scanner without a tap on the field', (tester) async {
      final app = await till(tester);
      await app.scan(_paraCode);
      expect(app.bill.items, {_para: 1});
      // Also from the payment, when somebody finds one more thing to buy.
      await app.pressText('Take payment');
      await app.scan(_paraCode);
      expect(app.till, isA<Filling>());
      expect(app.bill.items, {_para: 2});
      // But not from another tab.
      await app.go(Paths.shopStock);
      await app.scan(_paraCode);
      expect(app.bill.items, {_para: 2});
    });

    testWidgets('says which scanned product is hidden', (tester) async {
      final app = await till(tester, (db) {
        db.put(Col.products, db.get(Col.products, _para).copyWith(active: false));
      });
      await app.search(_paraCode, enter: true);
      expect(find.text('Paracetamol 650 is hidden from sale'), findsOne);
      expect(app.bill.isEmpty, isTrue);
    });

    testWidgets('finds by name and is back at the bill after a tap', (tester) async {
      final app = await till(tester);
      await app.search('ors');
      expect(find.text('Take payment'), findsNothing);
      await app.pressText(app.product(_cough).name);
      expect(app.bill.items, {_cough: 1});
      expect(find.text('Take payment'), findsOne);
      await app.search('zzzz');
      expect(find.text('No products found'), findsOne);
      await app.pressText('Clear search');
      expect(find.text('Take payment'), findsOne);
    });

    testWidgets('never sells more than there is', (tester) async {
      final app = await till(tester, (db) {
        final p = db.get(Col.products, _para);
        db.put(Col.products, p.copyWith(batches: [p.batches.last.copyWith(qty: 2)]));
      });
      for (var i = 0; i < 3; i++) {
        await app.search(_paraCode, enter: true);
      }
      expect(app.bill.items, {_para: 2});
      expect(find.text('Paracetamol 650: only 2 left'), findsOne);
      final out = app.product('calcium-d3-500');
      await app.search(out.barcode!, enter: true);
      expect(find.text('${out.name} is out of stock'), findsOne);
      expect(app.bill.items, {_para: 2});
    });

    testWidgets('has room for fifty different products', (tester) async {
      final app = await till(tester);
      final others = [
        for (final p in app.all.all(Col.products))
          if (p.id != _para && p.active && app.stock(p.id) > 0) p.id,
      ];
      final full = {for (final id in others.take(maxProducts)) id: 1};
      await app.fill(full);
      await app.search(_paraCode, enter: true);
      expect(find.text(tooManyProducts), findsOne);
      expect(app.bill.items, full);
      await app.fill({...full}..remove(others.first));
      await app.search(_paraCode, enter: true);
      expect(app.bill.items, containsPair(_para, 1));
    });

    testWidgets('notices when somebody else takes the last ones', (tester) async {
      final app = await till(tester, (db) {
        final p = db.get(Col.products, _para);
        db.put(Col.products, p.copyWith(batches: [p.batches.last.copyWith(qty: 3)]));
      });
      await app.fill({_para: 3});
      app.sellElsewhere(_para, 2);
      await app.settle();
      expect(find.text('Only 1 left'), findsOne);
      await app.pressText('Take payment');
      expect(find.text('Paracetamol 650: only 1 left'), findsOne);
      expect(app.till, isA<Filling>());
      await app.pressText('Set to 1');
      await app.pressText('Take payment');
      expect(app.till, isA<Paying>());
    });

    testWidgets('takes lines off, with a way back', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 2, _cough: 1});
      await app.press(spoken('Remove ${app.product(_cough).name}'), 400);
      expect(app.bill.items, {_para: 2});
      await app.pressText('Undo');
      expect(app.bill.items, {_para: 2, _cough: 1});
      await app.pressText('Clear bill', 400);
      expect(app.bill.isEmpty, isTrue);
      await app.pressText('Undo');
      expect(app.bill.items, {_para: 2, _cough: 1});
    });

    testWidgets('loses no scan, whatever it asks', (tester) async {
      final app = await till(tester);
      final codes = [
        for (final id in const [_cough, _ibu, _para]) app.product(id).barcode!,
      ];
      Future<void> scanAll(Iterable<String> codes) async {
        for (final code in codes) {
          await app.scan(code, 375);
        }
      }

      await scanAll([...codes, _paraCode]);
      expect(app.bill.items, {_cough: 1, _ibu: 1, _para: 2});
      // The question comes when it is time to pay, and nobody has to answer it to go on.
      await app.pressText('Take payment');
      expect(find.text('Check prescription'), findsOne);
      await scanAll([_paraCode, codes.first]);
      expect(app.bill.items, {_cough: 2, _ibu: 1, _para: 3});
      expect(find.text('${app.product(_cough).name} added'), findsOne);
      await app.scan('8900000000000');
      expect(find.text('Unknown barcode 8900000000000'), findsOne);
      expect(find.text('Check prescription'), findsOne);
      await app.pressText('Mark as checked');
      expect(app.till, isA<Paying>());
    });

    testWidgets('lets a pack fall onto its line, and the total waits for it', (tester) async {
      final app = await till(tester);
      final first = app.container.read(quickPicksProvider).first, p = app.product(first);
      Finder picture(Finder within) =>
          find.descendant(of: within, matching: find.byType(MedicineArt));
      Money total() => tester
          .widget<RollingMoney>(
            find.descendant(of: find.byType(BillTotal), matching: find.byType(RollingMoney)),
          )
          .value;
      String? onButton() =>
          tester.widget<CapsuleButton>(find.widgetWithText(CapsuleButton, 'Take payment')).trailing;

      await tester.tap(spoken('Add ${p.name}'));
      await app.settle(100);
      expect(app.bill.items, {first: 1}, reason: 'the bill knows at once');
      expect(total(), Money.zero, reason: 'the pack is still in the air');
      expect(onButton(), isNull);
      final flying = find.descendant(of: find.byType(Flight), matching: find.byType(MedicineArt));
      expect(flying, findsOne);
      await app.settle(300);
      expect(flying, findsNothing);
      expect(total(), isNot(Money.zero));
      expect(total(), app.view.total);
      expect(picture(find.byType(BillSlip)), findsOne);

      // A quick hand waits for nothing.
      for (var i = 0; i < 3; i++) {
        await tester.tap(spoken('Add ${p.name}'));
        await app.settle(60);
      }
      expect(flying, findsNWidgets(3));
      await app.settle(500);
      expect(app.bill.items, {first: 4});
      expect(total(), app.view.total);
      expect(onButton(), '${app.view.total}');
    });

    testWidgets('keeps its shape at every text size', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: const Size(360, 780),
      );
      await app.fill({_cough: 1, _ibu: 1, _para: 2});
      Rect at(Finder what) => tester.getRect(what.first);
      Finder slip(Finder what) => find.descendant(of: find.byType(BillSlip), matching: what);

      for (final size in const [0.92, 1.0, 1.1, 1.2, 1.3]) {
        await app.letters(size);
        Scrollable.of(tester.element(find.byType(SearchPill))).position.jumpTo(0);
        await app.settle();
        // Two rows of tiles, and at the edge one that is cut off: there are more.
        final tiles = [for (final t in tester.elementList(find.byType(QuickTile))) t.renderObject!];
        final rects = [
          for (final t in tiles.cast<RenderBox>()) t.localToGlobal(Offset.zero) & t.size,
        ];
        expect({for (final r in rects) r.top}, hasLength(2), reason: 'at $size');
        expect(rects.where((r) => r.left < 360 - 24 && r.right > 360 + 8), hasLength(2));

        // The total and its button on one line.
        final total = at(
          find.descendant(of: find.byType(BillTotal), matching: rolling(app.view.total)),
        );
        final hold = at(find.widgetWithText(CapsuleButton, 'Hold'));
        expect(hold.right + Gap.m, lessThanOrEqualTo(total.left), reason: 'at $size');
        expect((hold.center.dy - total.center.dy).abs(), lessThan(8));

        // On a line of the bill the name on top, below it what it costs, then the count.
        await app.bring(slip(find.textContaining('Paracetamol 650')));
        final name = at(slip(find.textContaining('Paracetamol 650')));
        final sum = at(slip(rolling(app.product(_para).price * 2)));
        final count = at(slip(find.byWidgetPredicate((w) => w is QuantityStepper && w.value == 2)));
        expect(sum.top, greaterThanOrEqualTo(name.bottom), reason: 'at $size');
        expect(count.top, greaterThanOrEqualTo(name.bottom), reason: 'at $size');
        expect(sum.right + Gap.m, lessThanOrEqualTo(count.left), reason: 'at $size');

        await app.bring(find.text('Home delivery'));
        expect(find.byIcon(Icons.two_wheeler_rounded), findsOne, reason: 'at $size');
      }
    });

    testWidgets('holds a bill for the next customer', (tester) async {
      final app = await till(tester);
      final hold = spoken('Hold');
      expect(hold, findsNothing, reason: 'there is nothing on the bill');
      await app.fill({_para: 2, _cough: 1});
      final total = app.view.total;
      await app.press(hold);
      expect(app.bill.isEmpty, isTrue);
      expect(find.text('11:20 am'), findsOne);
      expect(find.text('$total'), findsOne);
      expect(app.stock(_para), greaterThan(0));

      // Its turn comes in the middle of another sale, which then waits in its place. With a name on
      // it, it is found by the name.
      await app.fill({_ibu: 1});
      app.container.read(counterBillProvider.notifier).noteCustomer(name: 'Kamala Devi', phone: '');
      await app.press(spoken('Bill of $total'));
      expect(app.bill.items, {_para: 2, _cough: 1});
      expect(find.text('11:20 am'), findsNothing);
      expect(find.text('Kamala'), findsOne);
      expect(find.bySemanticsLabel(RegExp('on hold, Kamala, 1 pack')), findsOne);

      // It survives another tab and a closed app.
      app.container.invalidate(asideBillsProvider);
      expect(app.container.read(asideBillsProvider).single.bill.items, {_ibu: 1});
      await app.press(hold);
      for (var i = 0; i < 3; i++) {
        await app.fill({_para: i + 1});
        await app.press(hold);
      }
      await app.fill({_cough: 1});
      await app.press(hold, 300);
      expect(app.bill.items, {_cough: 1}, reason: 'five are enough');
      expect(app.container.read(asideBillsProvider), hasLength(5));
      expect(find.text('Only 5 bills can be on hold'), findsOne);
      await app.settle(4000);
    });

    testWidgets('asks once for the prescription and remembers the doctor', (tester) async {
      final app = await till(tester);
      await app.search(_ibuCode, enter: true);
      expect(find.text('Check prescription'), findsNothing);
      await app.pressText('Prescription');
      await app.type('Doctor', 'Dr Meera Rao');
      await app.type('Patient', 'Kamala');
      await app.pressText('Mark as checked');
      expect(app.bill.rxSeen, isTrue);
      expect(find.text('Checked'), findsOne);
      // A second one on the same bill needs no second question.
      final other = app.all
          .all(Col.products)
          .firstWhere((p) => p.needsRx && p.id != _ibu && p.stockOn(now) > 3 && p.barcode != null);
      await app.search(other.barcode!, enter: true);
      await app.pressText('Take payment');
      expect(find.text('Check prescription'), findsNothing);
      await app.pressText('Mark as paid', 2600);
      final sale = app.sales.first;
      expect((sale.doctorName, sale.customer.name), ('Dr Meera Rao', 'Kamala'));
      expect(sale.lines, hasLength(2));
    });

    testWidgets('forgets a prescription with the medicine, and with the person', (tester) async {
      final app = await till(tester);
      (bool, String) paper() => (app.bill.rxSeen, app.bill.doctor);
      const seen = (true, 'Dr Meera Rao'), unseen = (false, '');
      await app.fill({_para: 1, _ibu: 1});
      await app.pressText('Prescription');
      await app.type('Doctor', seen.$2);
      await app.type('Patient', 'Kamala');
      await app.pressText('Mark as checked');
      expect(paper(), seen);
      await app.press(spoken('Remove ${app.product(_ibu).name}'), 400);
      expect(paper(), unseen);
      // It was a slip of the finger, so nobody has to look at the paper twice.
      await app.pressText('Undo');
      expect(app.bill.items, {_para: 1, _ibu: 1});
      expect(paper(), seen);

      final keeper = app.container.read(counterBillProvider.notifier);
      AppUser person(String id) => app.all.get(Col.users, id);
      keeper.noteCustomer(name: 'Kamala Devi', phone: '');
      expect(paper(), seen, reason: 'that is the same person');
      keeper.chooseCustomer(person(_ananya));
      expect(paper(), unseen);
      keeper
        ..noteRx(seen: true, doctor: seen.$2, doctorAddress: '')
        ..chooseCustomer(person('usr_rohan'));
      expect(paper(), unseen);

      // Taken off by mistake, and put back.
      keeper.noteRx(seen: true, doctor: seen.$2, doctorAddress: '');
      await app.settle();
      await app.press(round('Remove Rohan'));
      expect(paper(), unseen);
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect((app.bill.customerId, paper()), ('usr_rohan', seen));

      // The next one is asked again.
      keeper
        ..setQty(app.product(_ibu), 0)
        ..add(app.product(_ibu));
      await app.settle();
      await app.pressText('Take payment');
      expect(find.text('Check prescription'), findsOne);
      expect(app.typed('Doctor'), isEmpty);
    });

    testWidgets('does not take money for what needs a prescription nobody saw', (tester) async {
      final app = await till(tester);
      await app.search(_ibuCode, enter: true);
      expect(find.text('Needed'), findsOne);
      await app.pressText('Take payment');
      await app.pressText('Not now');
      expect(app.till, isA<Filling>());
      await app.pressText('Take payment');
      expect(find.text('Check prescription'), findsOne);
      // The doctor may stay unknown.
      await app.pressText('Mark as checked');
      expect(app.till, isA<Paying>());
      await app.pressText('Mark as paid', 2600);
      expect(app.sales.first.doctorName, isEmpty);
    });

    testWidgets('writes down where the doctor is for Schedule H1', (tester) async {
      final app = await till(tester);
      final strict = app.all.all(Col.products).firstWhere((p) => p.schedule == Schedule.h1);
      await app.search(strict.barcode!, enter: true);
      expect(find.text('H1'), findsOne);
      expect(find.bySemanticsLabel(RegExp('Schedule H1')), findsOne);
      await app.pressText('Take payment');
      await app.pressText('Mark as checked');
      expect(find.text("Enter the doctor's name"), findsOne);
      expect(app.till, isA<Filling>());
      await app.type('Doctor', 'Dr Meera Rao');
      await app.type("Doctor's address", '12 Temple Road');
      await app.type('Patient', 'Kamala');
      await app.pressText('Mark as checked');
      await app.pressText('Mark as paid', 2600);
      final sale = app.sales.first;
      expect((sale.doctorName, sale.doctorAddress), ('Dr Meera Rao', '12 Temple Road'));

      // The next time the doctor is known, and only the patient is asked for.
      await app.pressText('New sale', 1600);
      await app.search(strict.barcode!, enter: true);
      await app.pressText('Prescription');
      await app.pressText('Dr Meera Rao');
      expect(app.typed("Doctor's address"), '12 Temple Road');
      await app.pressText('Not now');
      expect(app.bill.doctorAddress, '12 Temple Road');
      expect(app.view.missingFor(app.bill), contains('Write down who it is for.'));
    });

    testWidgets('names the maker when two make the same', (tester) async {
      final app = await till(tester);
      final all = app.container.read(productsProvider);
      final only = all.firstWhere(
        (p) => p.stockOn(now) > 0 && all.where((q) => q.name == p.name).length == 1,
      );
      Finder maker(String id) => find.descendant(
        of: find.byType(BillSlip),
        matching: find.textContaining(app.product(id).maker.split(' ').first),
      );
      await app.fill({_para: 1});
      expect(maker(_para), findsOne);
      await app.fill({only.id: 1});
      expect(maker(only.id), findsNothing);
    });

    testWidgets('puts a name on the invoice', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 1});
      await app.pressText('Add customer');
      await app.type('Name or phone number', 'Joseph');
      await tester.enterText(find.byType(PhoneField), '12');
      await app.pressText('Add to bill');
      expect(find.text('Customer'), findsOne, reason: 'that is no phone number');
      await tester.enterText(find.byType(PhoneField), '9876543210');
      await app.pressText('Add to bill');
      expect(find.text('Joseph'), findsOne);
      await app.pressText('Take payment');
      await app.pressText('Mark as paid', 2600);
      expect(app.sales.first.customer.name, 'Joseph');
      expect(phoneKey(app.sales.first.customer.phone), phoneKey('9876543210'));
    });

    test('finds a regular by a few letters or figures', () {
      AppUser person(String id, String name, String phone) =>
          AppUser(id: id, role: Role.customer, name: name, phone: phone, createdAt: DateTime(2025));
      final people = [
        person('a', 'Ananya Rao', '5550000001'),
        person('b', 'Rohan Shetty', '5550000002'),
        person('c', 'Karan Anand', '5550000013'),
        person('d', 'Johanan Paul', '5550000004'),
      ];
      List<String> found(String typed, [Map<String, DateTime> lastHere = const {}]) => [
        for (final u in findRegulars(people, typed, lastHere: lastHere)) u.id,
      ];
      expect(found('a'), isEmpty, reason: 'one letter fits almost everybody');
      expect(found('zz'), isEmpty);
      expect(found('an'), ['a', 'c', 'd', 'b'], reason: 'those who begin with it come first');
      expect(found('an', {'c': DateTime(2026, 6), 'a': DateTime(2026)}), ['c', 'a', 'd', 'b']);
      expect(found('555 000 0001').first, 'a');
      expect(found('ROH'), ['b']);
      expect(findRegulars(people, '5550', most: 2), hasLength(2));
    });

    testWidgets('knows a regular, and what they always buy', (tester) async {
      final app = await till(tester);
      final points = balanceOf(app.all, _ananya, LedgerKind.points);
      expect(find.text('Add usual'), findsNothing);
      await app.pressText('Add customer');
      await app.type('Name or phone number', 'ana');
      await app.pressText('Ananya Rao', 1400);
      expect((app.bill.customerId, app.bill.customer), (_ananya, 'Ananya Rao'));
      expect(spoken('Bill for Ananya'), findsOne);

      final usual = app.container.read(usualProvider);
      expect(usual.length, greaterThan(2));
      await app.press(spoken('Add ${usual.first.name}, ').first);
      expect(app.bill.items, {usual.first.id: 1});
      await app.pressText('Add usual', 1600);
      expect(app.bill.items, {for (final p in usual) p.id: 1});
      expect(find.text('Add usual'), findsNothing, reason: 'all of it is on the bill');

      await app.pressText('Prescription');
      expect(find.text('Patient'), findsOne);
      await app.pressText('Lakshmi, mother');
      await app.pressText('Mark as checked');
      final due = pointsFor(app.view.bill.subtotal, app.container.read(shopProvider));
      expect(due, isPositive);
      await app.bring(find.textContaining('Earns $due points'));
      await app.pressText('Take payment');
      await app.pressText('Mark as paid', 2600);
      final sale = app.sales.first;
      expect((sale.customer.id, sale.patientName), (_ananya, 'Lakshmi Rao'));
      expect(balanceOf(app.all, _ananya, LedgerKind.points), points + due);

      // The next bill is for somebody else.
      await app.pressText('New sale', 1600);
      expect(app.bill, const CounterBill());
      expect(find.text('Add customer'), findsOne);
    });

    testWidgets('asks whether it is really them, until the shop has made sure', (tester) async {
      final app = await till(tester);
      AppUser newcomer() => app.all.get(Col.users, 'usr_aditya');
      Future<void> pick() async {
        await app.pressText('Add customer');
        await app.type('Name or phone number', 'adit');
        await app.pressText('Aditya Bose', 1600);
      }

      await app.fill({_para: 1});
      await pick();
      expect(find.text('Confirm Aditya'), findsOne);
      expect(find.textContaining('Call the number and check that their phone rings.'), findsOne);
      expect(round('Call Aditya Bose'), findsOne);
      await app.pressText('Continue without account', 1600);
      expect(newcomer().isConfirmed, isFalse);
      expect((app.bill.customerId, app.bill.customer), ('', 'Aditya Bose'));
      expect(phoneKey(app.bill.phone), phoneKey(newcomer().phone));
      expect(find.text('Name or phone number'), findsNothing);

      app.container.read(counterBillProvider.notifier).noteCustomer(name: '', phone: '');
      await app.settle();
      await pick();
      await app.pressText('Confirm', 1600);
      expect(newcomer().isConfirmed, isTrue);
      expect(app.bill.customerId, 'usr_aditya');
      expect(find.text('Name or phone number'), findsNothing);

      app.container.read(counterBillProvider.notifier).noteCustomer(name: '', phone: '');
      await app.settle();
      await pick();
      expect(find.text('Confirm Aditya'), findsNothing);
      expect(app.bill.customerId, 'usr_aditya');
    });

    testWidgets('puts the usual on the bill once, however often it is tapped', (tester) async {
      final app = await till(tester);
      final keeper = app.container.read(counterBillProvider.notifier)
        ..chooseCustomer(app.all.get(Col.users, _ananya));
      await app.settle();
      final usual = app.container.read(usualProvider);
      await app.bring(find.text('Add usual'));
      final at = tester.getCenter(find.text('Add usual'));
      await tester.tapAt(at);
      await app.settle(100);
      await tester.tapAt(at);
      // The last of them is scanned before it is its turn.
      keeper.add(usual.last);
      await app.settle(2000);
      expect(app.bill.items, {for (final p in usual) p.id: 1});
    });

    testWidgets('comes up to the usual where the screen is small', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: const Size(320, 640),
        text: 2,
      );
      // Right below what stays at the top of the page. The middle is behind the button here.
      await tester.ensureVisible(find.text('Add customer'));
      await app.settle();
      await tester.tap(find.text('Add customer'));
      await app.settle();
      await app.type('Name or phone number', 'ana');
      await app.pressText('Ananya Rao', 1600);
      expect(find.text('Add usual').hitTestable(), findsOne);
    });

    testWidgets('sends the bill home', (tester) async {
      final app = await till(tester);
      expect(find.text('Home delivery'), findsNothing, reason: 'there is nothing to send yet');
      await app.fill({_para: 2});
      await app.pressText('Home delivery');
      expect(find.byType(SendHomeScreen), findsOne);
      app.router.pop();
      await app.settle();
      expect(app.bill.items, {_para: 2});
    });

    testWidgets('warns of an allergy in the family of a regular', (tester) async {
      final app = await till(tester);
      const amoxicillin = 'amoxicillin-500';
      await app.fill({amoxicillin: 1});
      final warning = find.textContaining('is allergic to penicillin');
      expect(warning, findsNothing, reason: 'nobody knows who it is for');
      app.container
          .read(counterBillProvider.notifier)
          .chooseCustomer(app.all.get(Col.users, _ananya));
      await app.settle();
      await app.bring(warning);
      expect(warning, findsOne);

      // Taken off by mistake, and put back.
      await app.press(round('Remove Ananya'));
      expect((app.bill.customerId, app.bill.customer), ('', ''));
      expect(warning, findsNothing);
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(app.bill.customerId, _ananya);
      expect(app.bill.items, {amoxicillin: 1});

      // And they are still there after the phone closed the app.
      app.container.invalidate(counterBillProvider);
      expect(app.bill.customerId, _ananya);
    });

    testWidgets('works out the change', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 3}); // 86.40, which is rounded
      await app.pressText('Take payment');
      expect(spoken('To collect'), findsOne);
      expect(find.text('₹86'), findsWidgets);
      await app.pressText('₹50');
      expect(find.text('Short by'), findsOne);
      expect(rolling(Money.of(36)), findsOne);
      // Not enough money is no sale.
      await app.pressText('Mark as paid');
      expect(app.till, isA<Paying>());
      await app.pressText('₹50');
      expect(find.text('Change'), findsOne);
      expect(rolling(Money.of(14)), findsOne);
      await app.pressText('Clear');
      await app.pressText('Exact');
      expect(find.text('No change'), findsOne);
      await app.pressText('Clear');
      await app.pressText('₹500');
      expect(rolling(Money.of(414)), findsOne);
      await app.pressText('Mark as paid', 2600);
      expect(find.text('Sale complete'), findsOne);
      expect(find.textContaining('₹414'), findsWidgets);
      expect(app.sales.first.payMethod, PayMethod.cash);
    });

    testWidgets('shows a code for the exact amount', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 3});
      await app.pressText('Take payment');
      await app.press(spoken('UPI'));
      final code = tester.widget<UpiQr>(find.byType(UpiQr));
      expect(code.uri.queryParameters['am'], '86.00');
      await app.pressText('Mark as paid', 2600);
      expect(app.sales.first.payMethod, PayMethod.upi);
      // Most customers pay like the last one.
      await app.pressText('New sale', 1600);
      await app.fill({_para: 1});
      await app.pressText('Take payment');
      expect(find.byType(UpiQr), findsOne);
      await app.press(spoken('Card'));
      await app.pressText('Mark as paid', 2600);
      expect(app.sales.first.payMethod, PayMethod.card);
    });

    testWidgets('prints the bill and is ready for the next customer', (tester) async {
      final app = await sold(tester);
      final sale = app.sales.first;
      expect(sale.isCounter, isTrue);
      expect(sale.bill.total, Money.of(86));
      expect(sale.checkedBy, isEmpty);
      expect(find.byType(PrintedBill), findsWidgets);
      expect(app.bill.isEmpty, isTrue);
      await app.pressText('New sale', 1600);
      expect(app.till, isA<Filling>());
      expect(find.text('No items yet'), findsOne);
      expect(find.text('Last sale'), findsOne);
    });

    testWidgets('shares and prints the invoice of the sale', (tester) async {
      final app = await sold(tester);
      final sent = <MethodCall>[];
      const channel = MethodChannel('net.nfet.printing');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent.add(call);
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(round('Print invoice'), findsOne);
      await tester.runAsync(() async {
        await tester.tap(round('Share invoice'));
        for (var i = 0; i < 100 && sent.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await app.settle();
      expect(sent.single.method, 'sharePdf');
      expect('${(sent.single.arguments as Map)['name']}', contains(app.sales.first.number));
    });

    testWidgets('lets the paper be torn off', (tester) async {
      final app = await sold(tester);
      await app.settle(3000);
      final paper = find.byType(BillPrinter);
      // A little tug is not enough.
      await tester.drag(paper, const Offset(0, 40));
      await app.settle();
      expect(app.till, isA<Sold>());
      final pull = await tester.startGesture(tester.getCenter(paper));
      for (var i = 0; i < 12; i++) {
        await pull.moveBy(const Offset(0, 14));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await pull.up();
      await app.settle(1600);
      expect(app.till, isA<Filling>());
    });

    testWidgets('undoes a slip of the finger', (tester) async {
      final app = await sold(tester, items: {_para: 3, _cough: 2});
      final sale = app.sales.first, left = app.stock(_para);
      await app.pressText('Undo sale');
      await app.pressText('Wrong item');
      await app.press(find.widgetWithText(CapsuleButton, 'Undo sale').last);
      expect(app.all.get(Col.orders, sale.id).status, OrderStatus.cancelled);
      expect(app.stock(_para), left + 3);
      expect(find.text('Sale undone'), findsOne);
      expect(spoken('Return to customer\n${sale.bill.total}'), findsOne);
      await app.pressText('Restore bill');
      expect(app.bill.items, {_para: 3, _cough: 2});
      expect(app.till, isA<Filling>());
    });

    testWidgets('sends the same sale again after a lost answer', (tester) async {
      final app = await till(tester);
      final server = await app.connect();
      await app.fill({_para: 3});
      await app.pressText('Take payment');
      server.faults.addAll(const [AppFault.offline(), AppFault('no-answer', 'No answer.')]);
      final before = app.sales.length;
      await app.pressText('Mark as paid', 2600);
      expect(find.text('Try again'), findsOne);
      expect(find.text('No response yet'), findsOne);
      expect(app.bill.items, {_para: 3});
      await app.pressText('Try again', 2600);
      await app.pressText('Try again', 2600);
      expect(server.asked, hasLength(3));
      expect(server.asked.toSet(), hasLength(1), reason: 'the shop must recognise it');
      expect(app.sales, hasLength(before + 1));
      expect(find.text('Sale complete'), findsOne);
    });

    testWidgets('keeps an unfinished bill', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 2});
      await app.go(Paths.shopStock);
      await app.go(Paths.shopCounter);
      expect(app.bill.items, {_para: 2});
      expect(
        find.descendant(
          of: find.byType(BillSlip),
          matching: find.textContaining('Paracetamol 650'),
        ),
        findsOne,
      );
      // Also when the phone closed the app.
      final saved = app.container.read(myStoreProvider).read('counter-bill');
      expect(CounterBill.fromJson(asJson(jsonDecode(saved!))).items, {_para: 2});
      app.container.invalidate(counterBillProvider);
      expect(app.bill.items, {_para: 2});
    });

    testWidgets('goes back one step at a time', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 1});
      await app.pressText('Take payment');
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(app.till, isA<Filling>());
      expect(app.bill.items, {_para: 1});
    });

    testWidgets('lets the old words of the button leave from the middle', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 1});
      await tester.tap(find.text('Take payment'));
      await app.settle(50);
      final button = tester.getRect(find.byType(StepButton));
      for (final words in const ['Take payment', 'Mark as paid']) {
        final at = tester.getRect(find.text(words, skipOffstage: false));
        expect(at.center.dx, closeTo(button.center.dx, 20), reason: words);
      }
      await app.settle();
    });

    testWidgets('puts up with a hand that changes its mind', (tester) async {
      final app = await till(tester);
      await app.fill({_para: 1});
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Take payment').hitTestable());
        await app.settle(100);
        await tester.binding.handlePopRoute();
        await app.settle(100);
        expect(tester.takeException(), isNull);
      }
      await app.settle();
      expect(find.byType(SearchPill), findsOne);
      expect(app.till, isA<Filling>());
    });

    testWidgets('shows the best result first, however far down the bill was', (tester) async {
      final app = await till(tester);
      final many = app.all.all(Col.products).where((p) => p.active && p.stock > 0 && !p.needsRx);
      await app.fill({for (final p in many.take(12)) p.id: 1});
      double down() => Scrollable.of(tester.element(find.byType(SearchPill))).position.pixels;
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -500));
      await app.settle();
      expect(down(), greaterThan(300));
      await app.search('a');
      expect(down(), 0);
    });

    testWidgets('puts products and bill side by side on a tablet', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: const Size(1112, 834),
      );
      await app.fill({_para: 2});
      final search = tester.getRect(find.byType(SearchPill));
      final bill = tester.getRect(find.byType(BillSlip));
      expect(search.right, lessThan(bill.left));
      await app.pressText('Take payment');
      expect(find.byType(SearchPill), findsOne);
      expect(spoken('To collect'), findsOne);
    });
  });

  group('the order list', () {
    Future<TestApp> open(WidgetTester tester, [void Function(Db db)? prepare]) async {
      final app = await shopkeeper(tester, Paths.shopStock, prepare);
      await app.pressText('Order list');
      return app;
    }

    List<BuyLine> lines(TestApp app) => app.container.read(buyListProvider);

    testWidgets('suggests what is low, and says how', (tester) async {
      final app = await open(tester);
      final wanted = toBuy(
        app.container.read(shelvesProvider),
        app.container.read(unitsSoldProvider),
        now,
        coming: app.container.read(onTheWayProvider),
      );
      expect([for (final l in lines(app)) l.product.id], [for (final p in wanted) p.id]);
      final packs = lines(app).fold(0, (sum, l) => sum + l.qty);
      expect(find.text('${wanted.length} products, $packs packs'), findsOne);
    });

    testWidgets('is changed with steppers, and lines come off', (tester) async {
      final app = await open(tester);
      final first = lines(app).first;
      await app.press(spoken('One more ${first.product.name}'));
      expect(lines(app).first.qty, first.qty + 1);
      expect(lines(app).first.suggested, first.qty);
      // Down to nothing takes it off, and that can be taken back.
      final last = lines(app).reduce((a, b) => a.qty < b.qty ? a : b);
      for (var i = 1; i < last.qty; i++) {
        await app.press(spoken('One less ${last.product.name}'), 300);
      }
      await app.press(spoken('Remove ${last.product.name}'), 400);
      expect(lines(app).any((l) => l.product.id == last.product.id), isFalse);
      expect(find.text('${last.product.name} removed'), findsOne);
      await app.pressText('Undo');
      expect(lines(app).any((l) => l.product.id == last.product.id), isTrue);
      await app.pressText('Reset');
      expect(lines(app).first.qty, first.qty);
      expect(find.text('Reset'), findsNothing, reason: 'it is as it was suggested');
    });

    testWidgets('takes large numbers in a sheet with the sum behind them', (tester) async {
      final app = await open(tester);
      final first = lines(app).first;
      await app.pressText(first.product.name);
      expect(find.text('Packs to order'), findsOne);
      expect(find.text('Sold in 30 days'), findsOne);
      expect(find.text('Suggested'), findsOne);
      await tester.enterText(find.byType(EditableText).last, '250');
      await app.settle(300);
      await app.pressText('Done');
      expect(lines(app).first.qty, 250);
      // It is still there after a call, or tomorrow.
      app.container.invalidate(buyChangesProvider);
      expect(lines(app).first.qty, 250);
    });

    testWidgets('takes anything else as well', (tester) async {
      final app = await open(tester);
      final p = app.product(_para);
      expect(lines(app).any((l) => l.product.id == _para), isFalse);
      await app.press(round('Add product'));
      await tester.enterText(find.byType(EditableText).last, p.barcode!);
      await app.settle(600);
      await app.press(find.text(p.name));
      expect(find.text('Packs to order'), findsOne);
      await app.press(spoken('10 more'));
      await app.pressText('Done');
      final line = lines(app).singleWhere((l) => l.product.id == _para);
      expect(line.suggested, 0);
      expect(line.qty, greaterThanOrEqualTo(11));
    });

    testWidgets('goes to the wholesaler as words or as a table', (tester) async {
      final shared = _catchShares();
      final app = await open(tester);
      final first = lines(app).first, all = lines(app);
      await app.press(round('Share'));
      await app.pressText('Message');
      final words = shared.single.text!;
      expect(words, startsWith('Order from ${app.all.shop.name}, 18 Jun 2026\n'));
      expect(
        words,
        contains(
          '${first.qty} x ${first.product.name}, ${first.product.pack} '
          '(${first.product.maker})',
        ),
      );
      expect(words, contains('${all.length} products'));
      await app.press(round('Share'));
      await app.pressText('Spreadsheet');
      expect(shared, hasLength(2));
      final file = await tester.runAsync(() => shared.last.files!.single.readAsString());
      final rows = const LineSplitter().convert(file!);
      expect(rows.first, contains('Product,Pack,Maker,Barcode,Packs'));
      expect(rows, hasLength(all.length + 1));
    });

    testWidgets('is short when there is enough of everything', (tester) async {
      final app = await open(tester, (db) {
        for (final p in [...db.all(Col.products)]) {
          db.put(
            Col.products,
            p.copyWith(
              batches: [StockBatch(batchNo: 'FULL', expiry: DateTime(2028), qty: 9000)],
            ),
          );
        }
      });
      expect(find.text('Nothing to order'), findsOne);
      expect(round('Share'), findsNothing);
      await app.pressText('Add product');
      expect(find.byType(SearchPill), findsWidgets);
    });
  });

  group('changing a product', () {
    Future<TestApp> open(WidgetTester tester, [String path = '', void Function(Db)? prep]) async {
      final app = await shopkeeper(tester, Paths.shopStock, prep);
      await app.push(path.isEmpty ? Paths.editProduct(_para) : path);
      return app;
    }

    /// A figure under the price, by its name.
    Finder part(String name, String amount) =>
        find.bySemanticsLabel(RegExp('^${RegExp.escape(amount)}\n$name\$'));

    testWidgets('sends only what was changed here', (tester) async {
      final app = await open(tester);
      await app.type('Your price', '27');
      expect(part('Discount', '₹5'), findsOne);
      expect(part('GST', '₹1.29'), findsOne);
      expect(part('Profit', '₹7.61'), findsOne);
      // Meanwhile a colleague renames it and a customer buys one.
      final latest = app.product(_para);
      app
        ..as(app.person(Role.admin).id, 'saveProduct', latest.copyWith(name: 'Para 650').toJson())
        ..sellElsewhere(_para, 1);
      await app.settle();
      final stock = app.stock(_para);
      await app.pressText('Save', 1500);
      final saved = app.product(_para);
      expect((saved.price, saved.name), (Money.of(27), 'Para 650'));
      expect(app.stock(_para), stock);
      expect(app.path, Paths.shopStock);
    });

    testWidgets('never lays the pack at the top over what is under it', (tester) async {
      final app = await open(tester);
      await tester.ensureVisible(app.field('Name'));
      await app.settle();
      await tester.tap(app.field('Name'));
      await app.settle();
      expect(tester.widget<EditableText>(app.field('Name')).focusNode.hasFocus, isTrue);
      // What it has shrunk to is still there.
      expect(
        find.descendant(of: find.byType(LivePack), matching: find.text('₹28.80')).hitTestable(),
        findsOne,
      );
    });

    testWidgets('warns above the MRP, next to the price', (tester) async {
      final app = await open(tester);
      await app.type('Your price', '35');
      expect(find.text('₹3 above the MRP'), findsOne);
      await app.pressText('Save');
      expect(find.text('Too high'), findsOne);
      expect(app.product(_para).price, Money.of(28.8));
      await app.pressText('5% off');
      expect(app.typed('Your price'), '30.40');
      expect(find.text('Too high'), findsNothing);
      expect(find.textContaining('above the MRP'), findsNothing);
      await app.pressText('Save', 1500);
      expect(app.product(_para).price, Money.of(30.4));
    });

    testWidgets('opens the folded part where something is wrong', (tester) async {
      final app = await open(tester);
      expect(app.field('Uses'), findsNothing);
      await app.pressText('Description');
      await app.type('Uses', 'x' * 201);
      await app.pressText('Description');
      expect(app.field('Uses'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('^Description\nNot saved yet')), findsOne);
      await app.pressText('Save');
      expect(find.text('Up to 200 letters per line'), findsOne);
      expect(app.path, Paths.editProduct(_para));
    });

    testWidgets('asks before it throws anything away', (tester) async {
      final app = await open(tester);
      await app.press(round('Back'));
      expect(app.path, Paths.shopStock, reason: 'nothing was changed');
      await app.push(Paths.editProduct(_para));
      await app.type('Maker', 'Somebody else');
      await app.press(round('Back'));
      expect(find.text('Leave without saving?'), findsOne);
      await app.pressText('Keep editing');
      expect(app.typed('Maker'), 'Somebody else');
      await app.press(round('Back'));
      await app.pressText('Leave');
      expect(app.path, Paths.shopStock);
      expect(app.product(_para).maker, isNot('Somebody else'));
    });

    testWidgets('refuses a barcode that another product has', (tester) async {
      final app = await open(tester);
      await app.type('Barcode', _ibuCode);
      await app.pressText('Save');
      expect(find.text('Used by Ibuprofen 400'), findsOne);
      await app.type('Barcode', '');
      await app.pressText('Save', 1500);
      expect(app.product(_para).barcode, isNull);
    });

    testWidgets('keeps prescription medicines off the home page', (tester) async {
      final app = await open(tester, '', (db) {
        db.put(Col.products, db.get(Col.products, _para).copyWith(featured: true));
      });
      await app.pressText('Prescription (Rx)');
      expect(find.text('Not allowed on the home page'), findsOne);
      await app.pressText('Save', 1500);
      final saved = app.product(_para);
      expect((saved.needsRx, saved.featured), (true, false));
    });

    /// The list the medicine is on, as a screen reader says it.
    String chosen(WidgetTester tester) => tester
        .widgetList<Pressable>(find.byType(Pressable))
        .where((p) => p.selected ?? false)
        .map((p) => p.label ?? '')
        .firstWhere((label) => label.contains('rescription') || label.contains('Schedule'));

    testWidgets('says who can have it, and how it is kept', (tester) async {
      final app = await open(tester);
      expect(app.typed('Minimum age'), '12');
      expect(chosen(tester), 'No prescription');
      await app.type('Minimum age', '30');
      await app.pressText('Save');
      expect(find.text('Enter 1 to 21, or leave empty'), findsOne);
      await app.type('Minimum age', '14');
      await app.pressText('Keep in fridge');
      await app.pressText('Description');
      await app.type('Other names', 'Crocin, , Dolo 650 ');
      await app.pressText('Save', 1500);
      var saved = app.product(_para);
      expect((saved.schedule, saved.fromYears, saved.cold), (Schedule.none, 14, true));
      expect(saved.alsoKnownAs, ['Crocin', 'Dolo 650']);

      // With a prescription the doctor decides about the age.
      await app.push(Paths.editProduct(_para));
      await app.pressText('Schedule H1');
      expect(find.text('Register needs doctor details'), findsOne);
      expect(app.field('Minimum age'), findsNothing);
      await app.pressText('Save', 1500);
      saved = app.product(_para);
      expect((saved.schedule, saved.fromYears, saved.cold), (Schedule.h1, null, true));
      await app.push(Paths.editProduct(_para));
      await app.bring(find.text('Schedule H1'));
      expect(chosen(tester), startsWith('Schedule H1'));
      await app.pressText('No prescription');
      await app.pressText('Save', 1500);
      expect(app.product(_para).schedule, Schedule.none);
    });

    testWidgets('writes one entry on each line', (tester) async {
      final app = await open(tester);
      await app.pressText('Description');
      await app.type('Warnings', 'Not with alcohol\n\n  Keep away from children ');
      await app.pressText('Save', 1500);
      expect(app.product(_para).warnings, ['Not with alcohol', 'Keep away from children']);
    });

    testWidgets('repaints the pack in its colours and kind', (tester) async {
      final app = await open(tester);
      await app.pressText('Photo and colours');
      await app.press(spoken('Red'));
      final art = find.descendant(of: find.byType(LivePack), matching: find.byType(MedicineArt));
      expect(tester.widget<MedicineArt>(art).a, const Color(0xFFD0303F));
      await app.pressText('Syrup');
      expect(tester.widget<MedicineArt>(art).form, DosageForm.syrup);
      await app.pressText('Save', 1500);
      final saved = app.product(_para);
      expect((saved.colorA, saved.form), (0xFFD0303F, DosageForm.syrup));
    });

    testWidgets('takes a photo of the pack, and lets go of it', (tester) async {
      final before = Photos.picker;
      Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
      addTearDown(() => Photos.picker = before);
      final app = await open(tester);
      await app.pressText('Photo and colours');
      await app.pressText('Add photo');
      await tester.tap(find.text('Camera'));
      await develop(tester);
      await app.settle();
      expect(find.text('Change'), findsOne);
      await app.pressText('Save', 1500);
      expect(app.product(_para).photo, isNotNull);
      // Whoever takes stock sees it too, and can look closer.
      await app.push(Paths.shopProduct(_para));
      expect(spoken('Photo of the pack'), findsOne);
      await app.push(Paths.editProduct(_para));
      await app.pressText('Photo and colours');
      await app.pressText('Remove');
      await app.pressText('Save', 1500);
      expect(app.product(_para).photo, isNull);
      expect(spoken('Photo of the pack'), findsNothing);
    });

    testWidgets('says so when there is no such product', (tester) async {
      await open(tester, Paths.editProduct('no-such-id'));
      expect(find.text('Product not found'), findsOne);
    });

    testWidgets('adds a new one with its first stock', (tester) async {
      final app = await open(tester, Paths.newProduct);
      await app.press(button('Add product'));
      expect(find.text('Enter the name'), findsOne);
      expect(find.text('Enter the pack size'), findsOne);
      expect(find.text('Choose a category'), findsOne);
      expect(find.text('Add MRP'), findsOne);
      expect(find.text('Add price'), findsOne);
      await app.type('Name', 'Amoxicillin 250');
      await app.pressText('Capsule');
      await app.type('Strength', '250 mg');
      await app.type('Pack size', 'Strip of 10 capsules');
      await app.type('Maker', 'Kolv');
      await app.press(spoken('Kolvanta'));
      expect(app.typed('Maker'), startsWith('Kolvanta'));
      await app.press(app.field('Category'));
      await app.pressText('Antibiotics');
      expect(app.typed('Category'), 'Antibiotics');
      expect(find.text('Choose a category'), findsNothing);
      await app.type('MRP', '60');
      await app.pressText('10% off');
      await app.pressText('Opening stock');
      await app.press(button('Add product'));
      expect(find.text('Enter the batch number'), findsOne);
      await app.type('Batch number', 'amx1');
      await app.press(spoken('Aug 2027'));
      await app.press(spoken('50 more'));
      await app.press(button('Add product'), 1800);
      final made = app.all.all(Col.products).singleWhere((p) => p.name == 'Amoxicillin 250');
      expect(app.path, Paths.shopProduct(made.id));
      expect(find.text('Product added'), findsOne);
      expect((made.price, made.mrp), (Money.of(54), Money.of(60)));
      expect((made.form, made.categoryId), (DosageForm.capsule, 'antibiotics'));
      expect(made.batches.single.batchNo, 'AMX1');
      expect(app.stock(made.id), 50);
      // Back leads to the shelves, not into the empty form.
      app.router.pop();
      await app.settle();
      expect(app.path, Paths.shopStock);
    });

    testWidgets('does not add a product twice when the answer is lost', (tester) async {
      final app = await shopkeeper(tester);
      final server = await app.connect();
      await app.push(Paths.newProduct);
      await app.type('Name', 'Honey');
      await app.type('Pack size', 'Jar of 250 g');
      await app.press(app.field('Category'));
      await app.pressText('Vitamins');
      await app.type('MRP', '100');
      await app.pressText('At MRP');
      server.faults.add(const AppFault('no-answer', 'No answer.'));
      await app.press(button('Add product'), 2600);
      await app.press(button('Add product'), 2600);
      expect(server.asked, hasLength(2));
      expect(server.asked.toSet(), hasLength(1));
      expect(app.all.all(Col.products).where((p) => p.name == 'Honey'), hasLength(1));
    });

    testWidgets('points out what is on the shelves already', (tester) async {
      final app = await open(tester, Paths.newProduct);
      await app.type('Name', 'Ibuprofen 400');
      expect(find.text('Already added'), findsOne);
      await app.pressText('Already added');
      expect(app.path, Paths.shopProduct(_ibu));
    });
  });

  group('categories', () {
    Future<TestApp> open(WidgetTester tester, [void Function(Db db)? prepare]) async {
      final app = await shopkeeper(tester, Paths.shopStock, prepare);
      await app.push(Paths.shopCategories);
      return app;
    }

    List<String> order(TestApp app) => [
      for (final c in app.container.read(categoriesProvider)) c.name,
    ];

    testWidgets('are put in another order with the handle', (tester) async {
      final app = await open(tester);
      expect(order(app).take(3), ['Pain & fever', 'Cold & cough', 'Stomach']);
      final handle = find.byIcon(Icons.drag_indicator_rounded).first;
      final drag = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 16; i++) {
        await drag.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await app.settle();
      expect(order(app).take(3), ['Cold & cough', 'Stomach', 'Pain & fever']);
      expect(app.all.get(Col.categories, 'pain-fever').sort, 3);
    });

    testWidgets('move for a screen reader, which cannot drag', (tester) async {
      final app = await open(tester);
      final heard = tester.getSemantics(spoken('Cold & cough')).getSemanticsData();
      expect(heard.customSemanticsActionIds, isNotEmpty, reason: 'the row that moves has a name');
      final row = tester.widget<Semantics>(
        find
            .ancestor(
              of: find.text('Cold & cough'),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && (w.properties.customSemanticsActions ?? {}).isNotEmpty,
              ),
            )
            .first,
      );
      final moves = row.properties.customSemanticsActions!;
      moves.entries.firstWhere((move) => move.key.label == 'Move up').value();
      await app.settle();
      expect(order(app).take(2), ['Cold & cough', 'Pain & fever']);
    });

    testWidgets('can be moved again before the first move is saved', (tester) async {
      final app = await open(tester);
      final page = tester.widget<SliverReorderableList>(find.byType(SliverReorderableList));
      page.onReorderItem!(0, 2);
      page.onReorderItem!(0, 1);
      await app.settle();
      expect(order(app).take(3), ['Stomach', 'Cold & cough', 'Pain & fever']);
      expect([for (final c in app.container.read(categoriesProvider)) c.sort].take(3), [1, 2, 3]);
    });

    testWidgets('are added and changed in a sheet', (tester) async {
      final app = await open(tester);
      await app.pressText('New category');
      expect(find.text('Name'), findsOne);
      await app.pressText('Add category');
      expect(find.text('Enter a name'), findsOne);
      await app.type('Name', 'stomach');
      await app.pressText('Add category');
      expect(find.text('Name already used'), findsOne);
      await app.type('Name', 'Elder care');
      await app.press(spoken('Shield'));
      await app.press(spoken('Green'));
      await app.pressText('Add category', 1500);
      expect(find.text('Category added'), findsOne);
      final made = app.all.all(Col.categories).singleWhere((c) => c.name == 'Elder care');
      expect((made.art, made.tint), ('shield', 0xFFCBF1D9));
      expect(order(app).last, 'Elder care');
      await app.pressText('Elder care');
      await app.type('Name', 'Elder and home care');
      await app.pressText('Save', 1500);
      expect(app.all.get(Col.categories, made.id).name, 'Elder and home care');
    });

    testWidgets('are only deleted when they are empty', (tester) async {
      final app = await open(tester, (db) {
        db.put(Col.categories, const Category(id: 'cat_old', name: 'Old things', sort: 0));
      });
      await app.pressText('Stomach');
      await app.bring(find.text('To delete, move its 8 products first'));
      expect(find.text('Delete category'), findsNothing);
      app.router.pop();
      await app.settle();
      await app.pressText('Old things');
      await app.pressText('Delete category');
      expect(find.text('Delete Old things?'), findsOne);
      await app.press(find.widgetWithText(CapsuleButton, 'Delete'), 1500);
      expect(app.all.find(Col.categories, 'cat_old'), isNull);
      expect(find.text('Category deleted'), findsOne);
    });

    testWidgets('can be made while a product is typed in', (tester) async {
      final app = await shopkeeper(tester);
      await app.push(Paths.newProduct);
      await app.press(app.field('Category'));
      await app.pressText('New category');
      await app.type('Name', 'Pets');
      await app.pressText('Add category', 1500);
      final made = app.all.all(Col.categories).singleWhere((c) => c.name == 'Pets');
      // It is chosen at once, and the product goes there.
      expect(app.typed('Category'), 'Pets');
      await app.type('Name', 'Dog shampoo');
      await app.type('Pack size', 'Bottle of 200 ml');
      await app.type('MRP', '250');
      await app.pressText('At MRP');
      await app.press(button('Add product'), 1800);
      final product = app.all.all(Col.products).singleWhere((p) => p.name == 'Dog shampoo');
      expect(product.categoryId, made.id);
    });
  });
}
