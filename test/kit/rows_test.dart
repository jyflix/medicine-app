import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/medicine_art.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';
import '../support/words.dart';

void main() {
  setUpAll(loadFonts);

  const picture = SizedBox.square(
    key: ValueKey('picture'),
    dimension: 48,
    child: ColoredBox(color: Colors.teal),
  );

  /// Rows on a phone this [width] wide, with the usual margins of a page.
  Future<void> show(
    WidgetTester tester,
    List<Widget> rows, {
    double width = 360,
    double text = 1,
    bool intrinsic = false,
  }) async {
    usePhone(tester, size: Size(width, 780));
    final group = PanelGroup(children: rows);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(Gap.page),
                children: [intrinsic ? IntrinsicHeight(child: group) : group],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether [value] stands in the same line as [title].
  bool beside(WidgetTester tester, String title, String value) =>
      tester.getRect(find.text(value)).left > tester.getRect(find.text(title)).right;

  Finder shownPictures() => find.byKey(const ValueKey('picture')).hitTestable();

  testWidgets('no name of a medicine is torn, however large the letters are', (tester) async {
    final products = buildDemoWorld(DateTime(2026, 6, 18, 11, 20)).db.all(Col.products);
    for (final text in [1.0, 1.3, 1.5]) {
      final torn = <String>{};
      for (final product in products) {
        await show(tester, text: text, [
          PanelRow(
            leading: MedicineArt.product(product, size: 48),
            title: product.name,
            subtitle: '2 x ${product.pack}',
            value: '${product.price * 2}',
            onTap: () {},
          ),
        ]);
        torn.addAll(tornWords(tester, find.text(product.name)));
      }
      expect(torn, isEmpty, reason: 'letters $text times as large');
    }
  });

  group('when there is less room', () {
    const name = 'Chlorpheniramine', price = '₹1,240.50';

    testWidgets('the amount goes below the title first, and then the picture goes', (tester) async {
      Future<void> at(double width) =>
          show(tester, width: width, [const PanelRow(leading: picture, title: name, value: price)]);
      await at(390);
      expect(beside(tester, name, price), isTrue);
      expect(shownPictures(), findsOne);
      await at(320);
      expect(beside(tester, name, price), isFalse);
      expect(
        tester.getRect(find.text(price)).top,
        greaterThanOrEqualTo(tester.getRect(find.text(name)).bottom),
      );
      expect(shownPictures(), findsOne);
      await at(240);
      expect(shownPictures(), findsNothing);
      expect(tester.getRect(find.text(name)).left, Gap.page + 18, reason: 'it starts at the edge');
      expect(tornWords(tester, find.byType(PanelRow)), isEmpty);
    });

    testWidgets('a wide button gets a line of its own, with the picture', (tester) async {
      var pressed = 0;
      Future<void> at(double width) => show(tester, width: width, [
        PanelRow(
          leading: picture,
          title: name,
          subtitle: '10 tablets',
          trailing: CapsuleButton(
            label: 'Remind me',
            small: true,
            expand: false,
            onPressed: () => pressed++,
          ),
          onTap: () {},
        ),
      ]);
      final button = find.byType(CapsuleButton);
      await at(390);
      expect(tester.getRect(button).left, greaterThan(tester.getRect(find.text(name)).right));
      await at(260);
      final low = tester.getRect(button);
      expect(low.top, greaterThan(tester.getRect(find.text('10 tablets')).bottom));
      expect(low.right, 260 - Gap.page - 18);
      expect(tester.getRect(shownPictures()).center.dy, moreOrLessEquals(low.center.dy));
      expect(tornWords(tester, find.byType(PanelRow)), isEmpty);
      await tester.tap(button);
      expect(pressed, 1);
    });

    testWidgets('the rows of a group do it together', (tester) async {
      Future<void> showWith(String other) => show(tester, width: 320, [
        const PanelRow(leading: picture, title: 'Zinc', value: '₹40'),
        PanelRow(leading: picture, title: other, value: '₹1,240.50'),
      ]);
      await showWith('Iron');
      expect(beside(tester, 'Zinc', '₹40'), isTrue);
      await showWith(name);
      expect(beside(tester, 'Zinc', '₹40'), isFalse, reason: 'the amounts stay in one column');
      await showWith('Iron');
      expect(beside(tester, 'Zinc', '₹40'), isTrue, reason: 'and back again');
    });

    testWidgets('a long word that comes later is seen as well', (tester) async {
      final other = ValueNotifier('Iron');
      addTearDown(other.dispose);
      await show(tester, width: 320, [
        const PanelRow(leading: picture, title: 'Zinc', value: '₹40'),
        ValueListenableBuilder(
          valueListenable: other,
          builder: (context, title, _) =>
              PanelRow(leading: picture, title: title, value: '₹1,240.50'),
        ),
      ]);
      expect(beside(tester, 'Zinc', '₹40'), isTrue);
      other.value = name;
      await tester.pump();
      expect(beside(tester, 'Zinc', '₹40'), isFalse);
      expect(beside(tester, name, '₹1,240.50'), isFalse);
    });
  });

  testWidgets('with very large letters an amount stays only beside a title of one line', (
    tester,
  ) async {
    await show(tester, text: 2, [
      const PanelRow(title: 'Items', value: '₹243'),
      const PanelRow(title: 'Delivery', value: 'Free'),
    ]);
    expect(beside(tester, 'Items', '₹243'), isTrue);
    await show(tester, text: 2, [
      const PanelRow(title: 'Items', value: '₹243'),
      const PanelRow(title: 'Number of the order', value: 'P-1042'),
    ]);
    expect(beside(tester, 'Items', '₹243'), isFalse);
    expect(beside(tester, 'Number of the order', 'P-1042'), isFalse);
  });

  testWidgets('knows how tall it will be before it is laid out', (tester) async {
    for (final width in [390.0, 320.0, 240.0]) {
      final rows = [
        PanelRow(leading: picture, title: 'Chlorpheniramine', subtitle: '10 tablets', onTap: () {}),
        PanelRow(
          title: 'Zinc',
          value: '₹1,240.50',
          trailing: CapsuleButton(label: 'Remind me', small: true, expand: false, onPressed: () {}),
        ),
      ];
      await show(tester, rows, width: width);
      final free = tester.getSize(find.byType(PanelGroup));
      await show(tester, rows, width: width, intrinsic: true);
      expect(tester.getSize(find.byType(PanelGroup)), free, reason: '$width wide');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('reads out the title, what it costs and nothing that cannot be seen', (tester) async {
    final handle = tester.ensureSemantics();
    Future<void> at(double width) => show(tester, width: width, [
      PanelRow(
        leading: Semantics(label: 'A picture', child: picture),
        title: 'Chlorpheniramine',
        value: '₹1,240.50',
        onTap: () {},
      ),
    ]);
    await at(390);
    expect(find.bySemanticsLabel('A picture\nChlorpheniramine\n₹1,240.50'), findsOne);
    await at(240);
    expect(find.bySemanticsLabel('Chlorpheniramine\n₹1,240.50'), findsOne);
    handle.dispose();
  });
}
