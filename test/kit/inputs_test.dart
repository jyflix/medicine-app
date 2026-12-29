import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/choices.dart';
import 'package:pharmacy/core/widgets/codes.dart';
import 'package:pharmacy/core/widgets/fields.dart';
import 'package:pharmacy/core/widgets/numbers.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy/core/widgets/stepper.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault, Money, Role;

import '../support/shots.dart' show loadFonts, usePhone;

Widget host(
  Widget child, {
  bool still = false,
  double text = 1,
  Role role = Role.customer,
  Brightness mode = Brightness.light,
}) => MaterialApp(
  theme: buildTheme(role, mode),
  themeAnimationDuration: Duration.zero,
  builder: (context, page) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(disableAnimations: still, textScaler: TextScaler.linear(text)),
    child: page!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(child: child),
    ),
  ),
);

/// Holds the value the way a screen does. [seen] lists everything it was told.
class Holder<T> extends StatefulWidget {
  const Holder(this.start, this.build, {super.key, this.seen});

  final T start;
  final List<T>? seen;
  final Widget Function(T value, ValueChanged<T> change) build;

  @override
  State<Holder<T>> createState() => HolderState<T>();
}

class HolderState<T> extends State<Holder<T>> {
  late T value = widget.start;

  void change(T next) {
    widget.seen?.add(next);
    setState(() => value = next);
  }

  @override
  Widget build(BuildContext context) => widget.build(value, change);
}

/// Every buzz of the phone from now on.
List<String> feel(WidgetTester tester) {
  final felt = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add('${call.arguments}'.split('.').last);
      return null;
    });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return felt;
}

const _tap = 'lightImpact', _tick = 'selectionClick', _snap = 'mediumImpact';
const _error = 'errorNotification', _success = 'successNotification';

/// Plays [ms] milliseconds the way a phone would.
Future<void> play(WidgetTester tester, int ms, [void Function()? each]) async {
  for (var i = 0; i < ms; i += 16) {
    await tester.pump(const Duration(milliseconds: 16));
    each?.call();
  }
}

/// What a screen reader does with the control it calls [label].
Future<void> act(
  WidgetTester tester,
  Pattern label, [
  SemanticsAction action = SemanticsAction.tap,
]) async {
  tester.semantics.performAction(find.semantics.byLabel(label), action);
  await tester.pump();
}

void main() {
  setUpAll(loadFonts);
  setUp(() => Money.symbol = '₹');

  group('numbers', () {
    testWidgets('are read as a whole, the new one at once', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const RollingNumber(value: 1249, suffix: ' points')));
      expect(find.semantics.byLabel('1,249 points'), findsOne);
      await tester.pumpWidget(host(const RollingNumber(value: 1250, suffix: ' points')));
      expect(find.semantics.byLabel('1,250 points'), findsOne);
      await tester.pumpWidget(host(const RollingMoney(value: Money(12845050))));
      expect(find.semantics.byLabel('₹1,28,450.50'), findsOne);
      await tester.pumpWidget(host(const RollingMoney(value: Money(1240000), compact: true)));
      expect(find.semantics.byLabel('₹12.4K'), findsOne);
      semantics.dispose();
    });

    testWidgets('keep their width while the digits roll', (tester) async {
      double width() => tester.getSize(find.byType(RollingNumber)).width;
      await tester.pumpWidget(host(const RollingNumber(value: 11)));
      final before = width();
      await tester.pumpWidget(host(const RollingNumber(value: 88)));
      await play(tester, 700, () => expect(width(), moreOrLessEquals(before)));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('make room for another digit without a jump', (tester) async {
      double width() => tester.getSize(find.byType(RollingMoney)).width;
      await tester.pumpWidget(host(const RollingMoney(value: Money(99900))));
      var last = width();
      await tester.pumpWidget(host(const RollingMoney(value: Money(100000))));
      expect(width(), moreOrLessEquals(last));
      await play(tester, 900, () {
        expect(width() - last, inInclusiveRange(-0.5, 8));
        last = width();
      });
      await tester.pumpWidget(host(RollingMoney(key: UniqueKey(), value: const Money(100000))));
      expect(last, moreOrLessEquals(width(), epsilon: 0.1));
    });

    testWidgets('can fill up with zeros or stay away', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const RollingNumber(value: 5, minDigits: 2)));
      expect(find.semantics.byLabel('05'), findsOne);
      await tester.pumpWidget(host(RollingNumber(key: UniqueKey(), value: 0, minDigits: 0)));
      expect(tester.getSize(find.byType(RollingNumber)).width, 0);
      semantics.dispose();
    });

    testWidgets('do not roll when less movement is asked for', (tester) async {
      await tester.pumpWidget(host(const RollingNumber(value: 9), still: true));
      await tester.pumpWidget(host(const RollingNumber(value: 1200), still: true));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('stepper', () {
    Widget stepper(int start, List<int> seen, {int max = 9, bool small = false}) => Holder(
      start,
      seen: seen,
      (value, change) => QuantityStepper(
        value: value,
        max: max,
        small: small,
        name: 'Dolo 650',
        onChanged: change,
      ),
    );
    Offset minus(WidgetTester tester) =>
        tester.getTopLeft(find.byType(QuantityStepper)) + const Offset(20, 24);
    Offset plus(WidgetTester tester) =>
        tester.getTopRight(find.byType(QuantityStepper)) + const Offset(-20, 24);

    for (final small in [true, false]) {
      testWidgets('adds, counts and goes back to Add in the same room, small: $small', (
        tester,
      ) async {
        final seen = <int>[], size = QuantityStepper.sizeOf(small: small);
        await tester.pumpWidget(host(stepper(0, seen, small: small)));
        for (final at in [plus, plus, minus, minus]) {
          await tester.tapAt(at(tester));
          await play(tester, 600, () => expect(tester.getSize(find.byType(QuantityStepper)), size));
        }
        expect(seen, [1, 2, 1, 0]);
      });
    }

    testWidgets('a round one is as wide as a finger needs, and opens when it counts', (
      tester,
    ) async {
      final seen = <int>[], it = find.byType(QuantityStepper);
      await tester.pumpWidget(
        host(
          Holder(
            0,
            seen: seen,
            (value, change) => QuantityStepper(
              value: value,
              small: true,
              round: true,
              name: 'Dolo 650',
              onChanged: change,
            ),
          ),
        ),
      );
      expect(tester.getSize(it), const Size.square(48));
      for (final (at, size) in [
        (plus, QuantityStepper.sizeOf(small: true, round: true)),
        (minus, const Size.square(48)),
      ]) {
        var width = tester.getSize(it).width;
        final opens = size.width > width;
        await tester.tapAt(at(tester));
        await tester.pump();
        // In steps that also paint the moments when there is not yet room for both halves.
        for (var ms = 0; ms < 120; ms += 4) {
          await tester.pump(const Duration(milliseconds: 4));
          final next = tester.getSize(it).width;
          expect(opens ? next >= width : next <= width, isTrue, reason: 'It goes one way.');
          width = next;
        }
        await tester.pumpAndSettle();
        expect(tester.getSize(it), size);
      }
      expect(seen, [1, 0]);
    });

    testWidgets('a double tap on Add does not take it out again', (tester) async {
      final seen = <int>[];
      await tester.pumpWidget(host(stepper(0, seen)));
      await tester.tapAt(minus(tester));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(minus(tester));
      await tester.pumpAndSettle();
      expect(seen, [1]);
    });

    testWidgets('holding counts faster and faster and stops at the limit', (tester) async {
      final seen = <int>[], felt = feel(tester);
      await tester.pumpWidget(host(stepper(1, seen, max: 12)));
      final up = await tester.startGesture(plus(tester));
      final at = <int>[];
      for (var ms = 0; ms < 4000; ms += 10) {
        await tester.pump(const Duration(milliseconds: 10));
        while (at.length < seen.length) {
          at.add(ms);
        }
      }
      await up.up();
      expect(seen, [for (var n = 2; n <= 12; n++) n]);
      expect(at[2] - at[1], greaterThan(at.last - at[at.length - 2]));
      expect(felt.where((f) => f == _tick), hasLength(11));

      seen.clear();
      final down = await tester.startGesture(minus(tester));
      await play(tester, 4000);
      await down.up();
      expect(seen.last, 1, reason: 'Holding never takes the last one out of the basket.');
      await tester.pumpAndSettle();
    });

    testWidgets('shakes when there are no more', (tester) async {
      final seen = <int>[], felt = feel(tester);
      await tester.pumpWidget(host(stepper(3, seen, max: 3)));
      await tester.tapAt(plus(tester));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(seen, isEmpty);
      expect(felt, [_snap]);
    });

    testWidgets('says why when there is no room for even one', (tester) async {
      final seen = <int>[];
      var asked = 0;
      Widget full({VoidCallback? onFull}) =>
          host(QuantityStepper(value: 0, max: 0, onChanged: seen.add, onFull: onFull));
      await tester.pumpWidget(full(onFull: () => asked++));
      await tester.tap(find.byType(QuantityStepper));
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(seen, isEmpty);

      // Without anything to say it is simply off.
      await tester.pumpWidget(full());
      await tester.tap(find.byType(QuantityStepper), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(seen, isEmpty);
    });

    testWidgets('has names for screen readers and follows them', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <int>[];
      await tester.pumpWidget(host(stepper(0, seen, max: 2)));
      await act(tester, 'Add Dolo 650');
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('Remove Dolo 650'), findsOne);
      await act(tester, 'One more Dolo 650');
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('One less Dolo 650'), findsOne);
      expect(
        tester.getSemantics(find.bySemanticsLabel('One more Dolo 650')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      expect(seen, [1, 2]);
      semantics.dispose();
    });

    testWidgets('stays put when disabled', (tester) async {
      await tester.pumpWidget(
        host(QuantityStepper(value: 0, enabled: false, onChanged: (_) => fail('disabled'))),
      );
      await tester.tapAt(plus(tester));
      await tester.longPressAt(minus(tester));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('stands out where it is the one thing to do', (tester) async {
      for (final prominent in [false, true]) {
        await tester.pumpWidget(
          host(QuantityStepper(value: 0, prominent: prominent, onChanged: (_) {})),
        );
        final pal = tester.element(find.byType(QuantityStepper)).pal;
        expect(
          find.byType(QuantityStepper),
          paints..rrect(color: prominent ? pal.primary : pal.soft),
        );
      }
    });
  });

  group('fields', () {
    TextField field(WidgetTester tester, String label) => tester.widget(
      find.descendant(
        of: find.ancestor(of: find.text(label), matching: find.byType(AppField)),
        matching: find.byType(TextField),
      ),
    );
    Finder typed(String label) =>
        find.ancestor(of: find.text(label), matching: find.byType(TextField));
    String? need(String? text) => text!.trim().isEmpty ? 'Fill this in.' : null;

    testWidgets('a submit shows what is wrong and goes to the first problem', (tester) async {
      final form = GlobalKey<FormState>(), felt = feel(tester);
      await tester.pumpWidget(
        host(
          Form(
            key: form,
            child: Column(
              children: [
                const AppField(label: 'Shop', initialValue: 'Copperpod'),
                AppField(label: 'Name', validator: need, helper: 'As on your papers.'),
                AppField(label: 'Street', validator: need),
              ],
            ),
          ),
        ),
      );
      expect(checkForm(form), isFalse);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Fill this in.'), findsNWidgets(2));
      expect(find.text('As on your papers.'), findsNothing);
      expect(field(tester, 'Name').focusNode!.hasFocus, isTrue);
      expect(felt, [_error], reason: 'One buzz, however many fields are wrong.');

      await tester.enterText(typed('Name'), 'Asha');
      await tester.pumpAndSettle();
      expect(find.text('Fill this in.'), findsOne);
      expect(find.text('As on your papers.'), findsOne);
      await tester.enterText(typed('Street'), 'Lake Road');
      await tester.pumpAndSettle();
      expect(checkForm(form), isTrue);

      form.currentState!.reset();
      await tester.pumpAndSettle();
      expect(field(tester, 'Shop').controller!.text, 'Copperpod');
      expect(field(tester, 'Name').controller!.text, isEmpty);
      expect(find.text('Fill this in.'), findsNothing);
    });

    testWidgets('are as large for a screen reader as they look', (tester) async {
      await tester.pumpWidget(
        host(
          Semantics(
            container: true,
            child: const Column(
              children: [
                AppField(label: 'Medicine', helper: 'As it says on the pack'),
                SizedBox(height: 300),
              ],
            ),
          ),
        ),
      );
      final node = tester.getSemantics(find.byType(EditableText));
      expect(node.label, startsWith('Medicine'));
      expect(node.rect.size, tester.getSize(find.byType(AppField)));
    });

    testWidgets('a long name gets smaller rather than lose its end', (tester) async {
      usePhone(tester, size: const Size(320, 640));
      const label = 'Landmark, if there is one';
      await tester.pumpWidget(
        host(const AppField(label: label, icon: Icons.flag_rounded), text: 2),
      );
      final name = find.text(label);
      expect(tester.renderObject<RenderParagraph>(name).didExceedMaxLines, isFalse);
      final room = tester.getRect(find.byType(AppField)), words = tester.getRect(name);
      expect(words.right, lessThan(room.right));
      expect(words.center.dy, closeTo(room.center.dy, 1));
    });

    testWidgets('a problem from outside shows up and shakes', (tester) async {
      final felt = feel(tester);
      await tester.pumpWidget(host(const AppField(label: 'Email')));
      await tester.pumpWidget(host(const AppField(label: 'Email', error: 'Already in use.')));
      await tester.pumpAndSettle();
      expect(find.text('Already in use.'), findsOne);
      expect(felt, [_error]);
      await tester.pumpWidget(host(const AppField(label: 'Email')));
      await tester.pumpAndSettle();
      expect(find.text('Already in use.'), findsNothing);
    });

    testWidgets('keeps what was typed when it scrolls away', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Role.customer, Brightness.light),
          home: Scaffold(
            body: ListView(
              children: [
                const AppField(label: 'Name'),
                for (var i = 0; i < 20; i++) const Placeholder(),
              ],
            ),
          ),
        ),
      );
      await tester.enterText(typed('Name'), 'Asha');
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 9000));
      await tester.pumpAndSettle();
      expect(find.text('Asha'), findsOne);
    });

    testWidgets('counts down when it is nearly full', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const AppField(label: 'Note', maxLength: 100, maxLines: 4)));
      await tester.enterText(find.byType(TextField), 'a' * 70);
      await tester.pumpAndSettle();
      expect(find.byType(RollingNumber), findsNothing);
      await tester.enterText(find.byType(TextField), 'a' * 88);
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel(RegExp('12 left')), findsOne);
      await tester.enterText(find.byType(TextField), 'a' * 130);
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel(RegExp(r'\b0 left')), findsOne);
      semantics.dispose();
    });

    testWidgets('can open a picker instead of the keyboard', (tester) async {
      var opened = 0;
      await tester.pumpWidget(host(AppField(label: 'Birthday', onTap: () => opened++)));
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('a password hides until asked', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const PasswordField()));
      expect(field(tester, 'Password').obscureText, isTrue);
      await act(tester, 'Show password');
      await tester.pumpAndSettle();
      expect(field(tester, 'Password').obscureText, isFalse);
      await act(tester, 'Hide password');
      await tester.pumpAndSettle();
      expect(field(tester, 'Password').obscureText, isTrue);
      semantics.dispose();
    });

    testWidgets('a phone number is grouped while typing', (tester) async {
      final phone = TextEditingController();
      addTearDown(phone.dispose);
      await tester.pumpWidget(host(PhoneField(controller: phone)));
      for (final (typing, shown) in [
        ('98765', '98765'),
        ('987654', '98765 4'),
        ('9876543210', '98765 43210'),
        ('+91', '+91'),
        ('+919', '+91 9'),
        ('+919876543210', '+91 98765 43210'),
        ('098765-43210', '0 98765 43210'),
        ('+1 415-555-2671', '+14155552671'),
        ('+44 20 7946 0958', '+442079460958'),
        ('call me', ''),
      ]) {
        await tester.enterText(find.byType(TextField), typing);
        expect(phone.text, shown);
      }
      // A digit in the middle leaves the cursor right behind it.
      phone.text = '98765 4321';
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: '987065 4321', selection: TextSelection.collapsed(offset: 4)),
      );
      await tester.pump();
      expect((phone.text, phone.selection.baseOffset), ('98706 54321', 4));

      expect(PhoneField.check('98765 43210'), isNull);
      expect(PhoneField.check('98765'), isNotNull);
      expect(PhoneField.check(null), isNotNull);
      await tester.pumpWidget(host(PhoneField(key: UniqueKey(), initialValue: '+919876543210')));
      expect(find.text('+91 98765 43210'), findsOne);
    });

    testWidgets('a mobile number has ten digits, however it is typed or pasted', (tester) async {
      final phone = TextEditingController();
      addTearDown(phone.dispose);
      await tester.pumpWidget(host(MobileField(controller: phone)));
      for (final (typing, shown) in [
        ('98765', '98765'),
        ('987654', '98765 4'),
        ('9876543210', '98765 43210'),
        ('98765432101', '98765 43210'),
        // Phones fill in and copy numbers with what comes before them.
        ('+91 98765-43210', '98765 43210'),
        ('098765 43210', '98765 43210'),
        ('9187654321', '91876 54321'),
        ('call me', ''),
      ]) {
        await tester.enterText(find.byType(TextField), typing);
        expect(phone.text, shown, reason: typing);
      }
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.keyboardType, TextInputType.number);
      expect(field.autofillHints, [AutofillHints.telephoneNumber]);

      expect(MobileField.check('98765 43210'), isNull);
      for (final typed in ['', '98765 4321', '12345', null]) {
        expect(MobileField.check(typed), 'Enter a 10-digit mobile number');
      }
    });

    testWidgets('a mobile number says what it is, also to those who hear it', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const MobileField()));
      expect(find.text('+91'), findsOne);
      for (final typed in ['', '9876543210']) {
        await tester.enterText(find.byType(TextField), typed);
        await tester.pumpAndSettle();
        final said = tester.getSemantics(find.byType(EditableText));
        expect(said.label, contains('Mobile number'), reason: '"$typed"');
      }
      semantics.dispose();
    });

    testWidgets('money comes out as Money', (tester) async {
      final seen = <Money?>[];
      await tester.pumpWidget(
        host(
          Holder<Money?>(
            const Money(4550),
            seen: seen,
            (value, change) => MoneyField(value: value, onChanged: change),
          ),
        ),
      );
      final text = tester.widget<TextField>(find.byType(TextField)).controller!;
      expect(text.text, '45.50');
      for (final (typing, shown, amount) in [
        ('128450', '1,28,450', Money.of(128450)),
        ('128450.', '1,28,450.', Money.of(128450)),
        ('12.505', '12.50', Money.of(12.5)),
        ('.5', '0.5', Money.of(0.5)),
        ('007', '7', Money.of(7)),
        ('abc', '', null),
      ]) {
        await tester.enterText(find.byType(TextField), typing);
        await tester.pump();
        expect((text.text, seen.last), (shown, amount));
      }
      tester.state<HolderState<Money?>>(find.byType(Holder<Money?>)).change(const Money(900000));
      await tester.pump();
      expect(text.text, '9,000');
    });

    testWidgets('an amount can be filled in from outside, also in a form', (tester) async {
      Widget form(Money? amount) => host(Form(child: MoneyField(value: amount)));
      await tester.pumpWidget(form(null));
      await tester.pumpWidget(form(const Money(4550)));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('45.50'), findsOne);
      // Two in a row, and only the last one counts.
      await tester.pumpWidget(form(const Money(100)));
      await tester.pumpWidget(form(null));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
    });
  });

  group('search', () {
    testWidgets('types and clears', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <String>[];
      await tester.pumpWidget(host(SearchPill(onChanged: seen.add)));
      expect(find.semantics.byLabel('Clear'), findsNothing);
      await tester.enterText(find.byType(TextField), 'dolo');
      await tester.pumpAndSettle();
      await act(tester, 'Clear');
      await tester.pumpAndSettle();
      expect(seen, ['dolo', '']);
      expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
      expect(find.semantics.byLabel('Clear'), findsNothing);
      semantics.dispose();
    });

    testWidgets('goes through its examples and is read without them', (tester) async {
      final semantics = tester.ensureSemantics();
      Widget pill() =>
          SearchPill(hint: 'Search for', examples: const ['Dolo 650', 'vitamin C'], onTap: () {});
      await tester.pumpWidget(host(pill()));
      expect(find.text('Dolo 650'), findsOne);
      await tester.pump(const Duration(milliseconds: 3300));
      await tester.pumpAndSettle();
      expect(find.text('vitamin C'), findsOne);
      expect(find.text('Dolo 650'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Search')),
        isSemantics(isButton: true, label: 'Search', hasTapAction: true),
      );
      await tester.pumpWidget(host(pill(), still: true));
      await tester.pump(const Duration(seconds: 20));
      expect(find.text('vitamin C'), findsOne);
      semantics.dispose();
    });

    testWidgets('glides to the search page and back with the keyboard up', (tester) async {
      usePhone(tester);
      Widget page(Widget pill, {double top = 200}) => Scaffold(
        body: Padding(padding: EdgeInsets.fromLTRB(20, top, 20, 0), child: pill),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Role.customer, Brightness.light),
          home: Builder(
            builder: (context) => page(
              SearchPill(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => page(top: 60, const SearchPill(autofocus: true)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(SearchPill));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('zinc');
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(TextField)).dy, lessThan(100));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('zinc'), findsWidgets, reason: 'The words travel with the box.');
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('code input', () {
    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    testWidgets('hands over the code once, when it is complete', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <String>[], felt = feel(tester);
      await tester.pumpWidget(host(CodeInput(onCompleted: seen.add)));
      expect(find.semantics.byLabel(RegExp('Code, 4 digits')), findsOne);
      for (final text in ['4', '48', '482', '4821']) {
        expect(seen, isEmpty);
        await type(tester, text);
      }
      await tester.pumpAndSettle();
      expect(seen, ['4821']);
      expect(felt.where((f) => f == _tick), hasLength(4));
      semantics.dispose();
    });

    testWidgets('takes the digits out of anything that is pasted', (tester) async {
      final seen = <String>[];
      await tester.pumpWidget(host(CodeInput(length: 6, onCompleted: seen.add)));
      await type(tester, 'Your code: 482-190. Valid for 10 minutes');
      await tester.pumpAndSettle();
      expect(seen, ['482190']);
    });

    testWidgets('a refused code says why and can be typed again', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <String>[], felt = feel(tester);
      Future<void> send(String code) async {
        seen.add(code);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (code != '4821') throw const AppFault('wrong-code', 'Ask the customer once more.');
      }

      await tester.pumpWidget(host(CodeInput(onCompleted: send)));
      await type(tester, '1234');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.semantics.byLabel('Checking the code'), findsOne);
      await type(tester, '12');
      expect(find.text('1234'), findsOne, reason: 'It cannot change while it is being checked.');

      await play(tester, 400);
      expect(find.text('Ask the customer once more.'), findsOne);
      expect(find.semantics.byLabel(RegExp('not right')), findsOne);
      expect(felt, contains(_error));
      await play(tester, 1200);
      await type(tester, '4821');
      await play(tester, 1400);
      expect(seen, ['1234', '4821']);
      expect(felt.last, _success);
      await type(tester, '9');
      expect(find.text('4821'), findsOne, reason: 'Right is right.');
      await tester.pumpAndSettle(const Duration(seconds: 1));
      semantics.dispose();
    });

    testWidgets('types a code that stands on the page by itself', (tester) async {
      final strip = GlobalKey<CodeInputState>(), seen = <String>[];
      Future<void> send(String code) async {
        seen.add(code);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (code != '4821') throw const AppFault('wrong-code', 'Not this one.');
      }

      await tester.pumpWidget(host(CodeInput(key: strip, onCompleted: send)));
      strip.currentState!.type('1234').ignore();
      await play(tester, 200);
      expect(find.text('1'), findsOne);
      expect(find.text('4'), findsNothing, reason: 'One digit after the other.');
      await play(tester, 1800);
      expect(find.text('1'), findsNothing, reason: 'Wrong clears it, as it does by hand.');
      strip.currentState!.type('4821').ignore();
      await play(tester, 1800);
      strip.currentState!.type('9999').ignore();
      await play(tester, 1800);
      expect(seen, ['1234', '4821'], reason: 'Right is right.');
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('can be typed over while a wrong one is still closing', (tester) async {
      final seen = <String>[];
      await tester.pumpWidget(
        host(
          Holder(
            false,
            (wrong, change) => CodeInput(
              wrong: wrong,
              onCompleted: (code) {
                seen.add(code);
                change(code != '4821');
              },
            ),
          ),
        ),
      );
      for (final code in ['1111', '2222']) {
        await type(tester, code);
        await tester.pumpAndSettle();
        expect(find.text(code), findsNothing, reason: 'Wrong clears it every time.');
      }
      await type(tester, '3333');
      await play(tester, 400);
      await type(tester, '4821');
      await tester.pumpAndSettle();
      expect(find.text('4821'), findsOne);
      expect(seen, ['1111', '2222', '3333', '4821']);
    });

    testWidgets('cannot be used when disabled', (tester) async {
      await tester.pumpWidget(host(CodeInput(enabled: false, onCompleted: (_) => fail('off'))));
      await tester.tap(find.byType(CodeInput));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  group('code blister', () {
    const blister = CodeBlister(code: '4821', caption: 'Give this code to the rider');

    testWidgets('keeps the code to itself until it is opened', (tester) async {
      final semantics = tester.ensureSemantics();
      final felt = feel(tester);
      await tester.pumpWidget(host(blister));
      expect(find.text('4'), findsNothing);
      expect(find.semantics.byLabel(RegExp('4')), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Show code')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await act(tester, 'Show code');
      await play(tester, 900);
      expect(find.semantics.byLabel('4, 8, 2, 1'), findsOne);
      expect(find.semantics.byLabel('Show code'), findsNothing);
      expect(felt, [_tap, _tap, _tap, _tap]);
      expect(tester.hasRunningAnimations, isFalse, reason: 'The foil only shines when sealed.');
      semantics.dispose();
    });

    testWidgets('can say what kind of code it is, and be passed on from there', (tester) async {
      var sent = 0;
      await tester.pumpWidget(
        host(
          CodeBlister(
            code: '4821',
            title: 'Delivery code',
            caption: 'Share it with Kiran at the door',
            onSend: (_) async => sent++,
          ),
        ),
      );
      final title = tester.getRect(find.text('Delivery code'));
      final caption = tester.getRect(find.text('Share it with Kiran at the door'));
      final show = tester.getRect(find.text('Show'));
      expect(show.center.dy, closeTo(title.center.dy, 2));
      expect(show.left, greaterThan(title.right));
      expect(find.text('Share').hitTestable(), findsNothing, reason: 'nobody sends a sealed code');
      await tester.tap(find.text('Show'));
      await play(tester, 1200);
      final digit = tester.getRect(find.text('4'));
      expect(digit.top, greaterThan(title.bottom));
      expect(digit.bottom, lessThan(caption.top));
      final share = find.text('Share');
      expect(tester.getCenter(share).dy, closeTo(title.center.dy, 2));
      await tester.tap(share);
      await play(tester, 600);
      expect(sent, 1);
    });

    testWidgets('opens nearest the finger first', (tester) async {
      await tester.pumpWidget(host(blister));
      final box = tester.getRect(find.byType(CodeBlister));
      await tester.tapAt(box.topLeft + Offset(box.width * 0.6, 50));
      await play(tester, 160);
      expect(find.text('2'), findsOne);
      expect(find.text('4'), findsNothing);
      await play(tester, 900);
      expect(find.text('4'), findsOne);
    });

    testWidgets('opens one by one under a finger that runs across', (tester) async {
      await tester.pumpWidget(host(blister));
      final box = tester.getRect(find.byType(CodeBlister));
      final finger = await tester.startGesture(box.topLeft + Offset(box.width * 0.1, 50));
      await finger.moveBy(const Offset(25, 0));
      await finger.moveBy(Offset(box.width * 0.2, 0));
      await play(tester, 600);
      expect(find.text('8'), findsOne);
      expect(find.text('1'), findsNothing);
      await finger.moveBy(Offset(box.width * 0.6, 0));
      await finger.up();
      await play(tester, 600);
      expect(find.text('1'), findsOne);
    });

    testWidgets('stays open when it scrolls away, until the code changes', (tester) async {
      usePhone(tester);
      Widget list(Widget first) => MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: Scaffold(
          body: ListView(children: [first, for (var i = 0; i < 20; i++) const Placeholder()]),
        ),
      );
      await tester.pumpWidget(list(blister));
      await tester.tap(find.byType(CodeBlister));
      await play(tester, 1200);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(find.byType(CodeBlister), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 9000));
      await tester.pumpAndSettle();
      expect(find.text('4'), findsOne);

      await tester.pumpWidget(list(const CodeBlister(code: '7306', caption: 'New code')));
      await play(tester, 600);
      expect(find.text('7'), findsNothing);
      await tester.pumpWidget(
        list(const CodeBlister(code: '7306', caption: 'New code', startOpen: true)),
      );
      await play(tester, 900);
      expect(find.text('7'), findsOne);
    });
  });

  group('tabs', () {
    const stages = [
      Choice(0, 'New', badge: 3),
      Choice(1, 'Packing', badge: 12),
      Choice(2, 'On the way'),
      Choice(3, 'Done'),
    ];
    Widget tabs(int start, List<int> seen) => Holder(
      start,
      seen: seen,
      (value, change) => CapsuleTabs(options: stages, value: value, onChanged: change),
    );

    testWidgets('switch, tick once and say where you are', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <int>[], felt = feel(tester);
      await tester.pumpWidget(host(tabs(0, seen)));
      await act(tester, 'On the way');
      await tester.pumpAndSettle();
      await act(tester, 'On the way');
      expect(seen, [2]);
      expect(felt, [_tick]);
      expect(
        tester.getSemantics(find.bySemanticsLabel('On the way')),
        isSemantics(isButton: true, isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('New, 3')),
        isSemantics(isButton: true, isSelected: false),
      );
      semantics.dispose();
    });

    testWidgets('only move while something changes', (tester) async {
      Widget at(int fresh) => host(
        CapsuleTabs(
          options: [
            Choice(0, 'New', badge: fresh),
            const Choice(1, 'Done'),
          ],
          value: 1,
          onChanged: (_) {},
        ),
      );
      await tester.pumpWidget(at(0));
      expect(find.text('0'), findsNothing);
      final press = await tester.startGesture(tester.getCenter(find.text('Done').first));
      await tester.pump();
      await press.up();
      await tester.pump();
      await play(tester, 260);
      expect(tester.hasRunningAnimations, isFalse, reason: 'A press only squeezes the words.');
      await tester.pumpWidget(at(1));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isTrue, reason: 'A new count pops.');
      await tester.pumpAndSettle();
      expect(find.text('1'), findsWidgets);
    });

    testWidgets('are all to be seen on a small phone, also with the largest letters', (
      tester,
    ) async {
      for (final text in [0.92, 1.0, 1.3]) {
        usePhone(tester, size: const Size(360, 600));
        await tester.pumpWidget(host(tabs(3, []), text: text));
        await tester.pump();
        final bar = tester.getRect(find.byType(CapsuleTabs<int>));
        var left = bar.left;
        for (final stage in stages) {
          final words = tester.getRect(find.text(stage.label).first);
          expect(words.left, greaterThan(left), reason: '${stage.label} at $text');
          expect(words.right, lessThan(bar.right), reason: '${stage.label} at $text');
          left = words.right;
        }
      }
    });

    testWidgets('bring the current one into view when they do not fit', (tester) async {
      usePhone(tester, size: const Size(340, 600));
      await tester.pumpWidget(host(tabs(3, []), text: 2));
      await tester.pump();
      Rect place(String label) => tester.getRect(find.text(label).first);
      final bar = tester.getRect(find.byType(CapsuleTabs<int>));
      expect(bar.contains(place('Done').centerRight), isTrue);
      expect(bar.contains(place('New').center), isFalse);
      await tester.tap(find.text('On the way').first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(bar.contains(place('On the way').centerLeft), isTrue);
      expect(bar.contains(place('On the way').centerRight), isTrue);
    });
  });

  group('chips', () {
    const reasons = [
      Choice('late', 'Too late'),
      Choice('price', 'Price'),
      Choice('other', 'Other'),
    ];

    testWidgets('choose one', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <String>[];
      await tester.pumpWidget(
        host(
          Holder<String?>(
            null,
            (value, change) => ChoiceChips(
              options: reasons,
              value: value,
              onChanged: (reason) {
                seen.add(reason);
                change(reason);
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Price'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Price'));
      await tester.pumpAndSettle();
      expect(seen, ['price']);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Price')),
        isSemantics(isButton: true, isSelected: true),
      );
      semantics.dispose();
    });

    testWidgets('choose any number and leave the old set alone', (tester) async {
      final seen = <Set<String>>[];
      const start = {'late'};
      await tester.pumpWidget(
        host(
          Holder(
            start,
            seen: seen,
            (values, change) =>
                ChoiceChips.multi(options: reasons, values: values, wraps: true, onChanged: change),
          ),
        ),
      );
      for (final label in ['Other', 'Too late', 'Other']) {
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();
      }
      expect(seen, [
        {'late', 'other'},
        {'other'},
        <String>{},
      ]);
    });

    testWidgets('show all of a long reason', (tester) async {
      const long = 'I ordered it by mistake or no longer need it';
      usePhone(tester, size: const Size(320, 900));
      await tester.pumpWidget(
        host(
          text: 2,
          ChoiceChips(
            options: const [Choice(0, long), Choice(1, 'Other')],
            value: 1,
            wraps: true,
            onChanged: (_) {},
          ),
        ),
      );
      final words = tester.renderObject<RenderParagraph>(find.text(long));
      expect(words.didExceedMaxLines, isFalse);
      expect(words.size.height, greaterThan(tester.getSize(find.text('Other')).height * 2));
    });

    testWidgets('show the chosen one in a long row and stay put when disabled', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        host(
          ChoiceChips(
            options: [for (var i = 0; i < 30; i++) Choice(i, 'Filter $i')],
            value: 20,
            onChanged: null,
          ),
        ),
      );
      await tester.pump();
      expect(tester.getCenter(find.text('Filter 20')).dx, moreOrLessEquals(195, epsilon: 2));
      await tester.tap(find.text('Filter 21'));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('switch', () {
    testWidgets('turns with a tap and with a drag, and clicks when the halves join', (
      tester,
    ) async {
      final seen = <bool>[], felt = feel(tester);
      await tester.pumpWidget(
        host(
          Holder(
            false,
            seen: seen,
            (on, change) => CapsuleSwitch(value: on, onChanged: change, label: 'Online'),
          ),
        ),
      );
      await tester.tap(find.byType(CapsuleSwitch));
      await tester.pumpAndSettle();
      expect(seen, [true]);
      expect(felt, [_tap, _snap]);
      await tester.drag(find.byType(CapsuleSwitch), const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(seen, [true, false]);
      // Not far enough.
      await tester.drag(find.byType(CapsuleSwitch), const Offset(22, 0));
      await tester.pumpAndSettle();
      expect(seen, [true, false]);
    });

    testWidgets('comes back when the answer is no', (tester) async {
      final place = GlobalKey();
      Future<void> refuse(bool on) async {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        throw const AppFault('busy', 'Finish this delivery first.');
      }

      Future<List<int>> look() async {
        final box = place.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await tester.runAsync(() => box.toImage());
        final bytes = await tester.runAsync(() => image!.toByteData());
        return bytes!.buffer.asUint8List();
      }

      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: place,
            child: CapsuleSwitch(value: false, onChanged: refuse, label: 'Online'),
          ),
        ),
      );
      final off = await look();
      await tester.tap(find.byType(CapsuleSwitch));
      await play(tester, 700);
      expect(await look(), isNot(off), reason: 'It goes at once and waits there.');
      await play(tester, 1600);
      expect(find.text('Finish this delivery first.'), findsOne);
      expect(await look(), off);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('a row is one switch from end to end', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <bool>[], felt = feel(tester);
      await tester.pumpWidget(
        host(
          Holder(
            false,
            seen: seen,
            (on, change) => PanelGroup(
              children: [
                SwitchRow(
                  title: 'Vibration',
                  subtitle: 'Feel it when things snap',
                  value: on,
                  onChanged: change,
                ),
                const SwitchRow(title: 'Street map', value: true, onChanged: null),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Vibration'));
      await tester.pumpAndSettle();
      expect(seen, [true]);
      expect(felt, [_tap, _snap]);
      expect(
        tester.getSemantics(find.text('Vibration')),
        isSemantics(
          label: 'Vibration\nFeel it when things snap',
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.text('Street map')),
        isSemantics(isToggled: true, isEnabled: false, hasTapAction: false),
      );
      semantics.dispose();
    });
  });

  group('stars', () {
    testWidgets('light up to the finger', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <int>[];
      await tester.pumpWidget(
        host(
          Holder(
            0,
            seen: seen,
            (value, change) => StarPicker(value: value, onChanged: change),
          ),
        ),
      );
      final box = tester.getRect(find.byType(StarPicker));
      Offset star(int n) => box.centerLeft + Offset(box.width * (n - 0.5) / 5, 0);
      await tester.tapAt(star(4));
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(star(4));
      await finger.moveTo(star(3));
      await finger.moveTo(star(1) - const Offset(200, 0));
      await finger.moveTo(star(5) + const Offset(200, 0));
      await finger.up();
      await tester.pumpAndSettle();
      expect(seen, [4, 3, 1, 5]);

      await act(tester, 'Rating', SemanticsAction.decrease);
      await tester.pumpAndSettle();
      expect(seen.last, 4);
      expect(
        tester.getSemantics(find.byType(StarPicker)),
        isSemantics(
          label: 'Rating',
          value: '4 stars out of 5',
          increasedValue: '5 stars out of 5',
          decreasedValue: '3 stars out of 5',
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('get smaller together where there is little room', (tester) async {
      final seen = <int>[];
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 180,
            child: Holder(
              0,
              seen: seen,
              (value, change) => StarPicker(value: value, onChanged: change),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byType(StarPicker));
      expect(box.width, 180);
      Offset star(int n) => box.centerLeft + Offset(box.width * (n - 0.5) / 5, 0);
      await tester.tapAt(star(5));
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(star(2));
      await finger.moveTo(star(3));
      await finger.moveTo(star(4));
      await finger.up();
      await tester.pumpAndSettle();
      expect(seen, [5, 3, 4]);
    });

    testWidgets('a rating is read in words', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final (rating, words) in [
        (const StarRating(value: 4.3, count: 128), '4.3 out of 5 stars, 128 ratings'),
        (const StarRating(value: 4.98, count: 1), '5 out of 5 stars, 1 rating'),
        (const StarRating(value: 3.5), '3.5 out of 5 stars'),
        (const StarRating(value: 0, count: 0), 'No ratings yet'),
      ]) {
        await tester.pumpWidget(host(rating));
        expect(find.semantics.byLabel(words), findsOne);
      }
      semantics.dispose();
    });
  });

  group('all of them', () {
    const people = [
      Choice(0, 'Customers', badge: 1284),
      Choice(1, 'Riders', badge: 8),
      Choice(2, 'Staff', badge: 3),
    ];
    Widget everything() => Column(
      spacing: 16,
      children: [
        RollingMoney(value: const Money(1284505000), style: numberStyle(40)),
        QuantityStepper(value: 0, onChanged: (_) {}),
        QuantityStepper(value: 12, small: true, name: 'Dolo 650', onChanged: (_) {}),
        const AppField(
          label: 'Flat, house number, building or company name',
          helper: 'So the rider finds you without calling first.',
          icon: Icons.home_rounded,
        ),
        const PasswordField(),
        const PhoneField(initialValue: '+919876543210'),
        const MobileField(helper: 'Any 10-digit number works in this demo'),
        const MoneyField(value: Money(1284505000)),
        SearchPill(examples: const ['Paracetamol 650 for fever'], onTap: () {}),
        const SearchPill(hint: 'Name, ingredient or what it is used for'),
        CodeInput(onCompleted: (_) {}),
        const CodeBlister(code: '482190', caption: 'Give this code to the person at the counter'),
        CapsuleTabs(options: people, value: 1, onChanged: (_) {}),
        ChoiceChips(options: people, value: 1, onChanged: (_) {}),
        ChoiceChips.multi(
          options: const [...people, Choice(3, 'I ordered it by mistake or no longer need it')],
          values: const {0},
          wraps: true,
          onChanged: (_) {},
        ),
        PanelGroup(
          children: [
            SwitchRow(
              title: 'Private notifications',
              subtitle: 'Hide medicine names on the lock screen',
              icon: Icons.visibility_off_rounded,
              value: true,
              onChanged: (_) {},
            ),
          ],
        ),
        CapsuleSwitch(value: false, onChanged: (_) {}, label: 'Online', height: 56),
        const StarRating(value: 4.3, count: 128),
        Panel(child: StarPicker(value: 3, onChanged: (_) {})),
      ],
    );

    for (final (width, text) in [(320.0, 1.0), (320.0, 2.0), (1000.0, 1.3)]) {
      testWidgets('fit on a screen $width wide with text at $text', (tester) async {
        usePhone(tester, size: Size(width, 900));
        for (final mode in Brightness.values) {
          await tester.pumpWidget(host(everything(), text: text, mode: mode, role: Role.rider));
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('are easy to hit and have a name', (tester) async {
      usePhone(tester, size: const Size(390, 2400));
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(everything()));
      await tester.pump(const Duration(milliseconds: 500));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('stand still when less movement is asked for', (tester) async {
      usePhone(tester, size: const Size(390, 2400));
      Widget page(int step) => host(
        still: true,
        Column(
          spacing: 16,
          children: [
            RollingMoney(value: Money(99900 + step * 100)),
            QuantityStepper(value: step, onChanged: (_) {}),
            AppField(label: 'Name', error: step == 0 ? null : 'Fill this in.'),
            const SearchPill(examples: ['Dolo 650', 'vitamin C']),
            CodeBlister(code: '4821', caption: 'Your code', startOpen: step > 0),
            CapsuleTabs(
              options: [
                Choice(0, 'New', badge: 1 + step * 999),
                const Choice(1, 'Done'),
              ],
              value: step,
              onChanged: (_) {},
            ),
            ChoiceChips(options: people, value: step, onChanged: (_) {}),
            CapsuleSwitch(value: step > 0, onChanged: (_) {}, label: 'Online'),
            StarPicker(value: step * 4, onChanged: (_) {}),
          ],
        ),
      );
      await tester.pumpWidget(page(0));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(page(1));
      // Colours and messages may still fade.
      await tester.pump();
      await tester.pump(Motion.base);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('4'), findsOne);
      expect(find.text('Fill this in.'), findsOne);
    });
  });
}
