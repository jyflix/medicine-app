import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/choices.dart';
import 'package:pharmacy/core/widgets/codes.dart';
import 'package:pharmacy/core/widgets/fields.dart';
import 'package:pharmacy/core/widgets/numbers.dart';
import 'package:pharmacy/core/widgets/page.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy/core/widgets/stepper.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault, Money, Role;

import '../support/shots.dart';

/// The same widgets in light and dark, side by side.
Widget both(Widget Function(BuildContext context) build, {Role role = Role.customer}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, Brightness.light),
      home: Row(
        children: [
          for (final mode in Brightness.values.reversed)
            Expanded(
              child: Theme(
                data: buildTheme(role, mode),
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Builder(builder: build),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

/// Shows a value that the test changes.
Widget live<T>(ValueNotifier<T> value, Widget Function(T value) build) =>
    ValueListenableBuilder(valueListenable: value, builder: (_, now, _) => build(now));

void main() {
  setUpAll(loadFonts);

  testWidgets('numbers roll', (tester) async {
    usePhone(tester, size: const Size(420, 250), scale: 1.5);
    final count = ValueNotifier(9);
    final money = ValueNotifier(const Money(99900));
    await tester.pumpWidget(
      both(
        (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            live(count, (n) => RollingNumber(value: n, style: numberStyle(40))),
            live(money, (m) => RollingMoney(value: m, style: numberStyle(34))),
            live(money, (m) => RollingMoney(value: m, compact: true, style: numberStyle(26))),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                live(money, (m) => RollingMoney(value: m, style: numberStyle(20))),
                Text(' per strip', style: context.text.bodyMedium),
              ],
            ),
            live(count, (n) => RollingNumber(value: n, suffix: ' min', minDigits: 2)),
          ],
        ),
      ),
    );
    await tester.pump();
    count.value = 10;
    money.value = const Money(105050);
    await tester.pump();
    await filmstrip(tester, 'inputs_numbers_up', [
      0,
      40,
      80,
      120,
      160,
      200,
      260,
      320,
      400,
      500,
      640,
      900,
    ], columns: 4);
    count.value = 9;
    money.value = const Money(24000);
    await tester.pump();
    await filmstrip(tester, 'inputs_numbers_down', [
      0,
      40,
      80,
      120,
      160,
      200,
      260,
      320,
      400,
      500,
      640,
      900,
    ], columns: 4);
    await tester.pumpAndSettle();
  });

  testWidgets('stepper opens and shuts', (tester) async {
    usePhone(tester, size: const Size(400, 176), scale: 2);
    final count = ValueNotifier(0);
    await tester.pumpWidget(
      both(
        (context) => Panel(
          child: Column(
            spacing: 12,
            children: [
              live(count, (n) => QuantityStepper(value: n, onChanged: (v) => count.value = v)),
              live(
                count,
                (n) => QuantityStepper(value: n, small: true, onChanged: (v) => count.value = v),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    count.value = 1;
    await tester.pump();
    await filmstrip(tester, 'inputs_stepper_open', [
      0, 32, 64, 96, 128, 160, 200, 260, 320, 400, 520, 800, //
    ], columns: 4);
    count.value = 0;
    await tester.pump();
    await filmstrip(tester, 'inputs_stepper_shut', [
      0, 32, 64, 96, 128, 160, 200, 260, 320, 400, 520, 800, //
    ], columns: 4);
    await tester.pumpAndSettle();
  });

  testWidgets('stepper full', (tester) async {
    usePhone(tester, size: const Size(340, 72), scale: 2.5);
    await tester.pumpWidget(
      both((context) => QuantityStepper(value: 5, max: 5, onChanged: (_) {})),
    );
    await tester.pump();
    final plus = tester.getCenter(find.byType(QuantityStepper).first) + const Offset(44, 0);
    await tester.tapAt(plus);
    await tester.pump();
    await filmstrip(tester, 'inputs_stepper_full', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, //
    ], columns: 3);
  });

  testWidgets('stepper states', (tester) async {
    for (final (name, text) in [('states', 1.0), ('states_large', 2.0)]) {
      usePhone(tester, size: const Size(640, 408), scale: 2, text: text);
      await tester.pumpWidget(
        both(
          (context) => Panel(
            child: Column(
              spacing: 10,
              children: [
                for (final (value, max, on) in [
                  (0, 5, true),
                  (3, 5, true),
                  (5, 5, true),
                  (12, 99, true),
                  (0, 5, false),
                  (2, 5, false),
                ])
                  Row(
                    spacing: 16,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final small in [false, true])
                        QuantityStepper(
                          value: value,
                          max: max,
                          enabled: on,
                          small: small,
                          onChanged: (_) {},
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await shot(tester, 'inputs_stepper_$name');
    }
  });

  Widget form(BuildContext context, GlobalKey<FormState> key) => Form(
    key: key,
    child: Column(
      spacing: 14,
      children: [
        AppField(
          label: 'Full name',
          icon: Icons.person_rounded,
          validator: (name) => name!.isEmpty ? 'Tell us your name.' : null,
        ),
        const PhoneField(initialValue: '9876543210', helper: 'The rider calls this number'),
        const PasswordField(),
        const MoneyField(label: 'Price', value: Money(12845050)),
        const AppField(hint: 'No label, only a hint'),
        const AppField(label: 'Shop', initialValue: 'Palm Court Pharmacy', enabled: false),
        const AppField(
          label: 'Note for the rider',
          icon: Icons.sticky_note_2_rounded,
          initialValue: 'Ring the second bell, the first one has been broken since the rains.',
          maxLines: 4,
          maxLength: 80,
        ),
      ],
    ),
  );

  testWidgets('fields', (tester) async {
    for (final (name, size, text) in [
      ('form', const Size(720, 690), 1.0),
      ('form_large', const Size(720, 1160), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      final keys = [GlobalKey<FormState>(), GlobalKey<FormState>()];
      await tester.pumpWidget(both((context) => form(context, keys[context.pal.isDark ? 1 : 0])));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'inputs_$name');
      for (final key in keys) {
        checkForm(key);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'inputs_${name}_wrong');
    }
  });

  testWidgets('field moves', (tester) async {
    usePhone(tester, size: const Size(700, 190), scale: 1.3);
    final keys = [GlobalKey<FormState>(), GlobalKey<FormState>()];
    await tester.pumpWidget(
      both(
        (context) => Form(
          key: keys[context.pal.isDark ? 1 : 0],
          child: Column(
            spacing: 14,
            children: [
              AppField(
                label: 'Full name',
                hint: 'As on your ID',
                icon: Icons.person_rounded,
                validator: (name) => name!.isEmpty ? 'Tell us your name.' : null,
              ),
              const PasswordField(),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(AppField).first);
    await tester.pump();
    await filmstrip(tester, 'inputs_field_focus', [0, 48, 96, 144, 200, 400], columns: 3);
    for (final key in keys) {
      key.currentState!.validate();
    }
    await tester.pump();
    await filmstrip(tester, 'inputs_field_wrong', [
      0, 48, 96, 144, 200, 260, 320, 400, 700, //
    ], columns: 3);
    await tester.enterText(find.byType(AppField).first, 'Asha');
    await tester.pump();
    await filmstrip(tester, 'inputs_field_fixed', [0, 48, 96, 144, 200, 400], columns: 3);
    await tester.enterText(find.byType(PasswordField).first, 'secret 1');
    await tester.enterText(find.byType(PasswordField).last, 'secret 1');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Show password').first);
    await tester.tap(find.bySemanticsLabel('Show password').last);
    await tester.pump();
    await filmstrip(tester, 'inputs_password_show', [
      0, 48, 96, 144, 200, 260, 320, 400, 700, //
    ], columns: 3);
    await tester.tap(find.bySemanticsLabel('Hide password').first);
    await tester.tap(find.bySemanticsLabel('Hide password').last);
    await tester.pump();
    await filmstrip(tester, 'inputs_password_hide', [0, 48, 96, 144, 200, 400], columns: 3);
  });

  const names = ['Dolo 650', 'vitamin C', 'baby wipes'];

  testWidgets('search pill', (tester) async {
    for (final (name, size, text) in [
      ('search', const Size(720, 330), 1.0),
      ('search_large', const Size(720, 450), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      final typed = [TextEditingController(text: 'paracet'), TextEditingController(text: 'syrup')];
      await tester.pumpWidget(
        both((context) {
          final camera = SizedBox.square(
            dimension: 48,
            child: Icon(Icons.document_scanner_rounded, color: context.pal.primaryText),
          );
          return Column(
            spacing: 14,
            children: [
              SearchPill(hint: 'Search for', examples: names, onTap: () {}),
              SearchPill(hint: 'Search medicines', onTap: () {}, trailing: camera),
              const SearchPill(hint: 'Order number, name or phone'),
              SearchPill(hint: 'Search', controller: typed[context.pal.isDark ? 1 : 0]),
            ],
          );
        }),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byType(SearchPill).at(3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await shot(tester, 'inputs_$name');
    }
  });

  testWidgets('search moves', (tester) async {
    usePhone(tester, size: const Size(700, 86), scale: 1.3);
    await tester.pumpWidget(
      both((context) => SearchPill(hint: 'Search for', examples: names, onTap: () {})),
    );
    await tester.pump(const Duration(milliseconds: 3200));
    await filmstrip(tester, 'inputs_search_hint', [0, 48, 96, 144, 200, 320], columns: 3);

    await tester.pumpWidget(both((context) => const SearchPill(hint: 'Search')));
    await tester.enterText(find.byType(SearchPill).first, 'd');
    await tester.pump();
    await filmstrip(tester, 'inputs_search_type', [0, 48, 96, 144, 200, 400], columns: 3);
    await tester.tap(find.bySemanticsLabel('Clear').first);
    await tester.pump();
    await filmstrip(tester, 'inputs_search_clear', [0, 48, 96, 144, 200, 400], columns: 3);
  });

  testWidgets('search glides between pages', (tester) async {
    usePhone(tester, size: const Size(390, 330));
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, Brightness.light),
        home: AppPage(
          title: 'Good evening, Asha',
          subtitle: 'What do you need today?',
          children: [
            SearchPill(
              hint: 'Search for',
              examples: names,
              onTap: () => nav.currentState!.push(
                MaterialPageRoute<void>(
                  builder: (_) => const AppPage(
                    title: 'Search',
                    children: [SearchPill(hint: 'Name, ingredient or use', autofocus: true)],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byType(SearchPill));
    await tester.pump();
    await filmstrip(tester, 'inputs_search_glide', [
      0, 48, 96, 160, 240, 320, 420, 900, //
    ], columns: 4);
    await tester.enterText(find.byType(TextField), 'dolo');
    await tester.pump(const Duration(milliseconds: 400));
    nav.currentState!.pop();
    await tester.pump();
    await filmstrip(tester, 'inputs_search_back', [
      0, 48, 96, 160, 240, 320, 420, 900, //
    ], columns: 4);
  });

  testWidgets('code states', (tester) async {
    for (final (name, size, text) in [
      ('codes', const Size(780, 624), 1.0),
      ('codes_large', const Size(780, 900), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      await tester.pumpWidget(
        both(
          (context) => Column(
            spacing: 14,
            children: [
              CodeInput(onCompleted: (_) {}),
              CodeInput(onCompleted: (_) {}, enabled: false),
              const CodeBlister(code: '4821', caption: 'Give this code to the rider'),
              const CodeBlister(
                code: '7306',
                caption: 'Give this code to the rider',
                startOpen: true,
              ),
            ],
          ),
          role: name == 'codes' ? Role.customer : Role.rider,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(CodeInput).first, '48');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await shot(tester, 'inputs_$name');
    }
  });

  testWidgets('code moves', (tester) async {
    usePhone(tester, size: const Size(390, 144), scale: 2);
    Widget page(Widget child, {Brightness mode = Brightness.light}) => MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Role.customer, mode),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
    await tester.pumpWidget(page(CodeInput(autofocus: true, onCompleted: (_) {})));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byType(CodeInput), '4');
    await tester.pump();
    await filmstrip(tester, 'inputs_code_type', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, 400, 480, 640, //
    ], columns: 4);

    usePhone(tester, size: const Size(390, 250), scale: 2);
    await tester.pumpWidget(
      page(
        Align(
          alignment: Alignment.bottomCenter,
          child: CodeInput(
            autofocus: true,
            onCompleted: (_) =>
                Future.error(const AppFault('wrong-code', 'That code does not match.')),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byType(CodeInput), '4821');
    await tester.pump();
    await filmstrip(tester, 'inputs_code_wrong', [
      160, 280, 340, 400, 460, 560, 700, 800, 860, 920, 1000, 1300, //
    ], columns: 4);
    await tester.pump(const Duration(seconds: 5));

    usePhone(tester, size: const Size(390, 144), scale: 2);
    await tester.pumpWidget(
      page(
        CodeInput(
          autofocus: true,
          onCompleted: (_) => Future.delayed(const Duration(milliseconds: 700)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byType(CodeInput), '4821');
    await tester.pump();
    await filmstrip(tester, 'inputs_code_right', [
      100, 200, 300, 400, 500, 600, 720, 780, 840, 900, 980, 1200, //
    ], columns: 4);
  });

  testWidgets('blister moves', (tester) async {
    usePhone(tester, size: const Size(390, 190), scale: 2);
    for (final mode in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(mode),
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Role.customer, mode),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: CodeBlister(code: '4821', caption: 'Give this code to the rider'),
            ),
          ),
        ),
      );
      await tester.pump();
      await filmstrip(tester, 'inputs_blister_shine_${mode.name}', [
        0, 1200, 1300, 1400, 1500, 1600, 1700, 1800, //
      ], columns: 4);
      await tester.tapAt(const Offset(150, 60));
      await tester.pump();
      await filmstrip(tester, 'inputs_blister_open_${mode.name}', [
        0, 48, 96, 144, 192, 240, 288, 336, 400, 480, 600, 900, //
      ], columns: 4);
    }
  });

  const stages = [
    Choice(0, 'New', badge: 3),
    Choice(1, 'Packing', badge: 12),
    Choice(2, 'On the way', badge: 1),
    Choice(3, 'Done'),
  ];
  const people = [
    Choice(0, 'Customers', badge: 128),
    Choice(1, 'Riders', badge: 8),
    Choice(2, 'Staff', badge: 3),
  ];
  const views = [
    Choice(0, 'List', icon: Icons.view_agenda_rounded),
    Choice(1, 'Map', icon: Icons.map_rounded),
  ];
  const signUp = [Choice(0, 'Customer'), Choice(1, 'Shop staff'), Choice(2, 'Rider')];

  testWidgets('tabs states', (tester) async {
    for (final (name, size, text) in [
      ('tabs', const Size(780, 270), 1.0),
      ('tabs_large', const Size(780, 370), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      await tester.pumpWidget(
        both(
          (context) => Column(
            spacing: 12,
            children: [
              CapsuleTabs(options: views, value: 0, onChanged: (_) {}),
              CapsuleTabs(options: signUp, value: 1, onChanged: (_) {}),
              CapsuleTabs(options: people, value: 1, onChanged: (_) {}),
              CapsuleTabs(options: stages, value: 2, onChanged: (_) {}),
            ],
          ),
          role: text == 1 ? Role.shopkeeper : Role.admin,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'inputs_$name');
    }
  });

  testWidgets('tabs move', (tester) async {
    usePhone(tester, size: const Size(780, 80), scale: 1.5);
    final stage = ValueNotifier(0);
    final fresh = ValueNotifier(9);
    await tester.pumpWidget(
      both(
        (context) => live(
          fresh,
          (n) => live(
            stage,
            (now) => CapsuleTabs(
              options: [
                Choice(0, 'New', badge: n),
                ...stages.skip(1),
              ],
              value: now,
              onChanged: (v) => stage.value = v,
            ),
          ),
        ),
        role: Role.shopkeeper,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    stage.value = 2;
    await tester.pump();
    await filmstrip(tester, 'inputs_tabs_right', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, 600, //
    ], columns: 2);
    stage.value = 1;
    await tester.pump();
    await filmstrip(tester, 'inputs_tabs_left', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, 600, //
    ], columns: 2);
    fresh.value = 10;
    await tester.pump();
    await filmstrip(tester, 'inputs_tabs_count', [
      0, 48, 96, 144, 200, 500, //
    ], columns: 2);
    final press = await tester.startGesture(tester.getCenter(find.text('Done').first));
    await tester.pump(const Duration(milliseconds: 100));
    await filmstrip(tester, 'inputs_tabs_press', [0, 200], columns: 2);
    await press.up();
    await tester.pumpAndSettle();
  });

  const filters = [
    Choice(0, 'All', badge: 214),
    Choice(1, 'Low', badge: 12),
    Choice(2, 'Out', badge: 3),
    Choice(3, 'Expiring in 60 days', badge: 7),
    Choice(4, 'Expired'),
  ];
  const labels = [
    Choice('home', 'Home', icon: Icons.home_rounded),
    Choice('work', 'Work', icon: Icons.work_rounded),
    Choice('other', 'Other', icon: Icons.place_rounded),
  ];
  const week = [
    Choice(1, 'Mon'),
    Choice(2, 'Tue'),
    Choice(3, 'Wed'),
    Choice(4, 'Thu'),
    Choice(5, 'Fri'),
    Choice(6, 'Sat'),
    Choice(7, 'Sun'),
  ];

  testWidgets('chips states', (tester) async {
    for (final (name, size, text) in [
      ('chips', const Size(780, 400), 1.0),
      ('chips_large', const Size(780, 740), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      await tester.pumpWidget(
        both(
          (context) => ClipRect(
            clipBehavior: Clip.none,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                ChoiceChips(options: filters, value: 0, onChanged: (_) {}),
                ChoiceChips(options: filters, value: 0, onChanged: null),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      ChoiceChips(options: labels, value: 'home', wraps: true, onChanged: (_) {}),
                      ChoiceChips.multi(
                        options: week,
                        values: const {1, 3, 5},
                        wraps: true,
                        onChanged: (_) {},
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          role: text == 1 ? Role.customer : Role.support,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'inputs_$name');
    }
  });

  testWidgets('chips fill', (tester) async {
    usePhone(tester, size: const Size(390, 72), scale: 2);
    final filter = ValueNotifier(1);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, Brightness.light),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: live(
              filter,
              (now) =>
                  ChoiceChips(options: filters, value: now, onChanged: (v) => filter.value = v),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(
      tester.getTopLeft(find.text('Expiring in 60 days').first) + const Offset(20, 8),
    );
    await tester.pump();
    await filmstrip(tester, 'inputs_chips_fill', [
      0, 32, 64, 96, 128, 176, 240, 400, 700, //
    ], columns: 3);
  });

  testWidgets('switch states', (tester) async {
    for (final (name, size, text) in [
      ('switches', const Size(780, 430), 1.0),
      ('switches_large', const Size(780, 780), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      await tester.pumpWidget(
        both(
          (context) => Column(
            spacing: 14,
            children: [
              PanelGroup(
                children: [
                  SwitchRow(
                    title: 'Vibration',
                    icon: Icons.vibration_rounded,
                    value: true,
                    onChanged: (_) {},
                  ),
                  SwitchRow(
                    title: 'Private notifications',
                    subtitle: 'Hide medicine names on the lock screen',
                    icon: Icons.visibility_off_rounded,
                    value: false,
                    onChanged: (_) {},
                  ),
                  const SwitchRow(title: 'Street map', value: true, onChanged: null),
                  const SwitchRow(title: 'Lively demo', value: false, onChanged: null),
                ],
              ),
              Row(
                spacing: 12,
                children: [
                  CapsuleSwitch(value: true, onChanged: (_) {}, label: 'Online', height: 52),
                  CapsuleSwitch(value: false, onChanged: (_) {}, label: 'Online', height: 52),
                ],
              ),
            ],
          ),
          role: text == 1 ? Role.customer : Role.rider,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'inputs_$name');
    }
  });

  testWidgets('switch moves', (tester) async {
    usePhone(tester, size: const Size(260, 84), scale: 2.5);
    final on = ValueNotifier(false);
    await tester.pumpWidget(
      both(
        (context) => live(
          on,
          (now) => CapsuleSwitch(
            value: now,
            onChanged: (v) => on.value = v,
            label: 'Online',
            height: 52,
          ),
        ),
      ),
    );
    await tester.pump();
    on.value = true;
    await tester.pump();
    await filmstrip(tester, 'inputs_switch_on', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, 400, 500, 700, //
    ], columns: 4);
    on.value = false;
    await tester.pump();
    await filmstrip(tester, 'inputs_switch_off', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, 400, 500, 700, //
    ], columns: 4);
  });

  testWidgets('switch under a finger', (tester) async {
    const places = 5;
    usePhone(tester, size: const Size(900, 72), scale: 1.5);
    await tester.pumpWidget(
      both(
        (context) => Row(
          spacing: 8,
          children: [
            for (var i = 0; i < places; i++)
              CapsuleSwitch(value: false, onChanged: (_) {}, label: 'Online', height: 40),
          ],
        ),
      ),
    );
    final switches = find.byType(CapsuleSwitch);
    final fingers = <TestGesture>[];
    for (var i = 0; i < places * 2; i++) {
      final finger = await tester.startGesture(tester.getCenter(switches.at(i)));
      // The first part only tells a drag from a tap.
      await finger.moveBy(const Offset(19, 0));
      await finger.moveBy(Offset(8.0 * (i % places), 0));
      fingers.add(finger);
    }
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'inputs_switch_drag');
    for (final finger in fingers) {
      await finger.up();
    }
    await tester.pumpAndSettle();
  });

  testWidgets('stars', (tester) async {
    for (final (name, size, text) in [
      ('stars', const Size(780, 330), 1.0),
      ('stars_large', const Size(780, 380), 2.0),
    ]) {
      usePhone(tester, size: size, scale: 1.5, text: text);
      await tester.pumpWidget(
        both(
          (context) => Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                const StarRating(value: 4.3, count: 128),
                const StarRating(value: 3.5, size: 22),
                const StarRating(value: 5, count: 1, size: 14),
                const StarRating(value: 0, count: 0),
                StarPicker(value: 0, onChanged: (_) {}),
                StarPicker(value: 4, onChanged: (_) {}),
              ],
            ),
          ),
          role: text == 1 ? Role.customer : Role.shopkeeper,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'inputs_$name');
    }
    usePhone(tester, size: const Size(620, 92), scale: 1.5);
    final stars = ValueNotifier(0);
    await tester.pumpWidget(
      both(
        (context) => live(stars, (n) => StarPicker(value: n, onChanged: (v) => stars.value = v)),
      ),
    );
    await tester.pump();
    stars.value = 4;
    await tester.pump();
    await filmstrip(tester, 'inputs_stars_pop', [
      0, 32, 64, 96, 128, 160, 208, 256, 320, 400, 500, 800, //
    ], columns: 3);
  });

  testWidgets('small phone', (tester) async {
    for (final (name, height, text) in [('small', 1010.0, 1.0), ('small_large', 1720.0, 2.0)]) {
      usePhone(tester, size: Size(640, height), scale: 1.5, text: text);
      await tester.pumpWidget(
        both(
          (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              CodeInput(length: 6, onCompleted: (_) {}),
              const CodeBlister(code: '4821', caption: 'Show this at the counter'),
              CapsuleTabs(options: stages, value: 1, onChanged: (_) {}),
              ChoiceChips(options: filters, value: 1, onChanged: (_) {}),
              const AppField(
                label: 'Flat, house number, building',
                helper: 'So the rider finds you without a call.',
                icon: Icons.home_rounded,
                initialValue: '12B, Lake View',
              ),
              const MoneyField(value: Money(1284505000)),
              SearchPill(hint: 'Search for', examples: const ['Dolo 650'], onTap: () {}),
              Panel(
                child: Column(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: 12,
                      children: [
                        Expanded(
                          child: RollingMoney(value: const Money(64550), style: numberStyle(22)),
                        ),
                        QuantityStepper(value: 2, onChanged: (_) {}),
                      ],
                    ),
                    StarPicker(value: 5, onChanged: (_) {}),
                    ChoiceChips(
                      options: const [
                        Choice(0, 'I ordered it by mistake or no longer need it'),
                        Choice(1, 'Something else'),
                      ],
                      value: 0,
                      wraps: true,
                      onChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ],
          ),
          role: Role.support,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'inputs_$name');
    }
  });
}
