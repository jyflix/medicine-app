import 'dart:convert';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction, SemanticsActionEvent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/features/common/help_bag.dart' show whatComesNext;
import 'package:pharmacy/features/support/chat_view.dart';
import 'package:pharmacy/features/support/chats.dart';
import 'package:pharmacy/features/support/orders.dart';
import 'package:pharmacy/features/support/tickets.dart';
import 'package:pharmacy/features/support/widgets/bubble.dart';
import 'package:pharmacy/features/support/widgets/bubble_parts.dart';
import 'package:pharmacy/features/support/widgets/chat_bar.dart';
import 'package:pharmacy/features/support/widgets/chat_marks.dart';
import 'package:pharmacy/features/support/widgets/landing.dart';
import 'package:pharmacy/features/support/widgets/linked_text.dart';
import 'package:pharmacy/features/support/widgets/order_card.dart';
import 'package:pharmacy/features/support/widgets/order_strip.dart';
import 'package:pharmacy/features/support/widgets/product_card.dart';
import 'package:pharmacy/features/support/widgets/read_mark.dart';
import 'package:pharmacy/features/support/widgets/saved_replies.dart';
import 'package:pharmacy/features/support/widgets/ticket_card.dart';
import 'package:pharmacy/features/support/widgets/typing.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

const _ananya = 'usr_ananya', _harish = 'usr_harish', _farah = 'usr_farah', _ravi = 'usr_ravi';

/// A pharmacy on a server that can be slow, or out of reach.
final class _Server extends PharmacyServer {
  _Server(super.inner);

  bool offline = false;

  /// Does what it is told, but the answer gets lost on the way back.
  bool mute = false;

  /// How long an answer takes.
  Duration pause = Duration.zero;

  /// Like the real one, it knows a message that comes again and gives the first answer.
  final _answers = <String, Object?>{};

  void as(String userId, String method, [Json args = const {}]) =>
      inner.engine.run(userId, method, args);

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    if (pause > Duration.zero) await Future<void>.delayed(pause);
    if (offline) throw const AppFault.offline();
    final key = '$method ${jsonEncode(args)}', again = _answers.containsKey(key);
    final answer = again ? _answers[key] : await super.call(method, args);
    if (!mute) return answer;
    _answers[key] = answer;
    throw const AppFault('no-answer', 'The pharmacy did not answer.');
  }
}

/// Something with this name for a screen reader.
Finder named(Pattern label) => find.bySemanticsLabel(label);

Finder row(String title) =>
    find.byWidgetPredicate((w) => w is PanelRow && w.title == title, description: title);

Finder tab(String label) => named(RegExp('^$label(, [0-9]+)?\$'));

/// Something to do among the details of a ticket. It may say a sum as well: "Refund, ₹112".
Finder action(String label) => named(RegExp('^$label(, .+)?\$'));

extension on TestApp {
  ChatThread ticket(String subject) => all.all(Col.threads).firstWhere((t) => t.subject == subject);

  /// Written about a wrong item, by Harish. Nobody has answered yet.
  ChatThread get wrongItem => ticket('Wrong item in my bag');

  ChatThread get credit => ticket('Credit not showing');

  /// Ananya, the pharmacy and a rider about an order on the road.
  ChatThread get orderChat => all.all(Col.threads).firstWhere((t) => t.kind == ThreadKind.order);

  /// Everything on the screen as one text.
  String get words => [
    for (final e in find.byType(RichText).evaluate())
      (e.widget as RichText).text.toPlainText(includePlaceholders: false),
  ].join('\n');

  bool shows(String text) => words.contains(text);

  void write(String from, ChatThread to, String text) =>
      as(from, 'sendMessage', {'id': to.id, 'text': text});

  /// So much to read that it does not fit on the screen.
  void writeALot(String from, ChatThread to, [int howMany = 30]) {
    for (var i = 1; i <= howMany; i++) {
      write(from, to, 'Message number $i');
    }
  }

  TextEditingController get field => tester.widget<TextField>(find.byType(TextField)).controller!;

  Future<void> press(Finder what) async {
    await tester.tap(what.first);
    await settle();
  }

  /// Scrolls the page until [what] is there, and to the middle.
  Future<void> reveal(Finder what) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    for (var i = 0; i < 16 && what.evaluate().isEmpty; i++) {
      await tester.dragFrom(Offset(size.width / 2, size.height * 0.7), const Offset(0, -260));
      await settle(300);
    }
    if (what.evaluate().isEmpty) fail('$what is not on this page:\n$words');
    final target = tester.element(what.first);
    if (Scrollable.maybeOf(target) != null) {
      Scrollable.ensureVisible(target, alignment: 0.5).ignore();
      await settle(200);
    }
  }

  Future<void> send(String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 100));
    await press(named('Send'));
  }

  Future<void> undo() => press(find.text('Undo'));

  /// What goes back for all packs of the item [name] of an order.
  Money worthOf(Order o, String name) => refundFor(o, [
    for (final l in o.lines)
      if (l.name == name) CartItem(productId: l.productId, qty: l.qty),
  ], shop: container.read(shopProvider));

  /// Until what was done cannot be undone any more.
  Future<void> letGo() => settle(6000);

  Future<_Server> connect(Role role) => connectTo(_Server.new, role);

  /// Lets the people of the demo answer by themselves.
  void bringToLife() => backend.lively = true;

  int get dots => find.byType(TypingCapsule).evaluate().length;

  /// Who the conversation is with, and what stands below the name.
  (String, String) get top {
    final bar = tester.widget<ChatBar>(find.byType(ChatBar).last);
    return (bar.title, bar.typing ?? bar.subtitle);
  }

  /// Whether the top of the page says that somebody is typing.
  bool get saysTyping => top.$2.toLowerCase().contains('typing…');

  /// Looks at the conversation [id] ten times a second until the other side has answered. Returns
  /// for how many tenths they read, for how many they typed, and what they said.
  ///
  /// The dots come once and go in the same picture that has the answer in it. The top of the page
  /// says that somebody is typing for exactly as long.
  Future<({int reads, int types, ChatMessage message})> watchAnswer(String id) async {
    List<ChatMessage> messages() => all.get(Col.threads, id).messages;
    final before = messages().length;
    var reads = 0, types = 0;
    for (var tenth = 0; tenth < 80; tenth++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (messages().length > before) {
        expect(messages(), hasLength(before + 1));
        expect(dots, 0, reason: 'the answer is there');
        expect(shows(messages().last.text), isTrue);
        expect(saysTyping, isFalse);
        expect(types, isPositive, reason: 'nobody answers out of the blue');
        return (reads: reads, types: types, message: messages().last);
      }
      dots == 0 ? reads++ : types++;
      if (types > 0) expect(dots, 1, reason: 'whoever has begun goes on');
      expect(saysTyping, dots == 1);
    }
    fail('No answer to "${messages().last.text}"');
  }

  /// Until somebody types.
  Future<void> untilDots() async {
    for (var tenth = 0; tenth < 40 && dots == 0; tenth++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(dots, 1);
  }

  Order get late => all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
}

Future<TestApp> _support(
  WidgetTester tester, {
  String path = Paths.supportHome,
  void Function(Db db)? prepare,
}) => startApp(tester, role: Role.support, path: path, prepare: prepare);

Future<TestApp> _customer(WidgetTester tester, {bool lessMotion = false}) =>
    startApp(tester, role: Role.customer, path: Paths.customerHome, lessMotion: lessMotion);

/// What was copied from the app.
List<String> _watchClipboard(WidgetTester tester) {
  final copied = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      }
      return null;
    });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}

/// Every link that was opened outside the app.
List<Uri> _watchLinks() {
  final opened = <Uri>[], was = Launch.opener;
  Launch.opener = (uri, _) async {
    opened.add(uri);
    return true;
  };
  addTearDown(() => Launch.opener = was);
  return opened;
}

/// Taps the piece of a message that says [link].
Future<void> _tapLink(TestApp app, String link) async {
  for (final e in find.byType(LinkedText).evaluate()) {
    final text = find.descendant(of: find.byWidget(e.widget), matching: find.byType(RichText));
    TapGestureRecognizer? tap;
    app.tester.widget<RichText>(text).text.visitChildren((span) {
      if (span is TextSpan && span.text == link) tap = span.recognizer as TapGestureRecognizer?;
      return tap == null;
    });
    if (tap == null) continue;
    tap!.onTap!();
    return app.settle();
  }
  fail('Nothing to tap says "$link"');
}

void main() {
  final now = DateTime(2026, 6, 18, 11, 20);

  ChatMessage said(String id, String from, DateTime at, [String text = 'x']) => ChatMessage(
    id: id,
    senderId: from,
    senderName: from,
    senderRole: Role.customer,
    text: text,
    at: at,
  );

  ChatThread asked(
    String id, {
    TicketPriority priority = TicketPriority.normal,
    TicketStatus status = TicketStatus.open,
    String? agent,
    List<ChatMessage> messages = const [],
    DateTime? updated,
  }) => ChatThread(
    id: id,
    kind: ThreadKind.support,
    customerId: 'c$id',
    customerName: 'Person $id',
    members: ['c$id'],
    subject: 'About $id',
    priority: priority,
    status: status,
    agentId: agent,
    agentName: agent,
    messages: messages,
    createdAt: messages.firstOrNull?.at ?? now,
    updatedAt: updated ?? messages.lastOrNull?.at ?? now,
  );

  group('the words of a message', () {
    List<(PartKind, String)> read(String text) => [for (final p in partsOf(text)) (p.kind, p.text)];

    test('links, addresses, phone numbers and orders can be tapped', () {
      expect(read('See https://shop.example/a?b=1, or www.shop.in.'), [
        (PartKind.words, 'See '),
        (PartKind.link, 'https://shop.example/a?b=1'),
        (PartKind.words, ', or '),
        (PartKind.link, 'www.shop.in'),
        (PartKind.words, '.'),
      ]);
      expect(read('Call +91 55501 12345 about P-1435'), [
        (PartKind.words, 'Call '),
        (PartKind.phone, '+91 55501 12345'),
        (PartKind.words, ' about '),
        (PartKind.order, 'P-1435'),
      ]);
      expect(read('Write to help@shop.co.in'), [
        (PartKind.words, 'Write to '),
        (PartKind.email, 'help@shop.co.in'),
      ]);
    });

    test('prices, codes and times are only words', () {
      for (final text in ['₹1,28,450 on 18 June 2026', 'Code 4821', '10:32 to 12:45', 'XP-1435']) {
        expect(read(text), [(PartKind.words, text)]);
      }
    });
  });

  group('the lines of a conversation', () {
    List<Say> says(List<ChatMessage> all) => [for (final m in all) (key: m.id, message: m)];

    test('one person in one minute is one group, and every day has its name', () {
      final before = now.subtract(const Duration(days: 1));
      final (:older, :newer) = chatLines(
        says([
          said('1', 'a', before),
          said('2', 'a', now),
          said('3', 'a', now.add(const Duration(seconds: 20))),
          said('4', 'me', now.add(const Duration(seconds: 30))),
        ]),
        me: 'me',
        aboutWhom: 'a',
        fixed: 4,
      );
      expect(newer, isEmpty);
      expect(
        [for (final l in older) l.runtimeType],
        [DayLine, SaidLine, DayLine, SaidLine, SaidLine, SaidLine],
      );
      final groups = [for (final l in older.whereType<SaidLine>()) (l.first, l.last)];
      expect(groups, [(true, true), (true, false), (false, true), (true, true)]);
      expect(older.whereType<SaidLine>().any((l) => l.named), isFalse, reason: 'only two people');
    });

    test('money that went back stands where it happened', () {
      Refund back(DateTime at) =>
          Refund(at: at, amount: Money.of(31), how: RefundWay.wallet, reason: 'Missing item');
      final morning = now.subtract(const Duration(days: 1));
      final (:older, :newer) = chatLines(
        says([
          said('1', 'a', morning),
          said('2', 'me', now),
          said('3', 'me', now.add(const Duration(seconds: 20))),
        ]),
        me: 'me',
        aboutWhom: 'a',
        fixed: 3,
        refunds: [
          back(now.add(const Duration(seconds: 10))),
          back(now.add(const Duration(days: 1))),
        ],
      );
      // It parts what one person wrote in one minute, and a day has its name for it as well.
      expect(
        [for (final l in older) l.runtimeType],
        [DayLine, SaidLine, DayLine, SaidLine, RefundLine, SaidLine],
      );
      expect(
        [for (final l in older.whereType<SaidLine>()) (l.first, l.last)],
        [(true, true), (true, true), (true, true)],
      );
      expect([for (final l in newer) l.runtimeType], [DayLine, RefundLine]);
      expect({
        for (final l in [...older, ...newer]) l.key,
      }, hasLength(8));
    });

    test('a third person gives everybody a name', () {
      final (:older, newer: _) = chatLines(
        says([said('1', 'a', now), said('2', 'b', now), said('3', 'me', now)]),
        me: 'me',
        aboutWhom: 'a',
        fixed: 3,
      );
      expect([for (final l in older.whereType<SaidLine>()) l.named], [true, true, false]);
    });

    test('what comes in later never changes what was there', () {
      final first = [said('1', 'a', now), said('2', 'a', now)];
      final before = chatLines(says(first), me: 'me', aboutWhom: 'a', fixed: 2);
      final after = chatLines(
        says([...first, said('3', 'a', now), said('4', 'b', now)]),
        me: 'me',
        aboutWhom: 'a',
        fixed: 2,
      );
      expect(after.older.length, before.older.length);
      for (final (i, line) in after.older.indexed) {
        final old = before.older[i];
        if (line is! SaidLine || old is! SaidLine) continue;
        expect((line.first, line.last, line.named), (old.first, old.last, old.named));
      }
      expect(after.newer, hasLength(2));
    });
  });

  group('the time in a bubble', () {
    for (final size in const [0.92, 1.0, 1.3, 2.0]) {
      testWidgets('never touches the words when they are $size times as large', (tester) async {
        final words = find.byKey(const Key('words')), beside = <bool>{};
        for (var many = 1; many <= 30; many++) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(size)),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 310),
                    child: BubbleParts(
                      around: kWordsPadding,
                      corner: const Offset(12, 8),
                      words: Text(List.filled(many, 'so').join(' '), key: const Key('words')),
                      end: const Text('9 am', key: Key('time')),
                    ),
                  ),
                ),
              ),
            ),
          );
          final bubble = tester.getRect(find.byType(BubbleParts));
          final time = tester.getRect(find.byKey(const Key('time')));
          final text = tester.renderObject<RenderParagraph>(
            find.descendant(of: words, matching: find.byType(RichText)),
          );
          final last = text
              .getBoxesForSelection(
                TextSelection(baseOffset: many * 3 - 3, extentOffset: many * 3 - 1),
              )
              .last
              .toRect()
              .shift(tester.getTopLeft(words));
          expect(time.overlaps(last), isFalse, reason: '$many words');
          expect(bubble.expandToInclude(time).expandToInclude(last), bubble, reason: '$many words');
          beside.add(time.top < last.bottom);
        }
        expect(beside, {true, false}, reason: 'beside them where it fits, below them where not');
      });
    }
  });

  group('the desk', () {
    test('urgent ones come first, then whoever has waited longest', () {
      DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
      final early = asked('early', messages: [said('1', 'cearly', ago(50))]);
      final late = asked('late', messages: [said('2', 'clate', ago(5))]);
      final urgent = asked(
        'urgent',
        priority: TicketPriority.high,
        messages: [said('3', 'curgent', ago(1))],
      );
      expect(early.waitingSince, ago(50));
      expect(nextTicket([urgent, early, late], after: 'urgent', me: 'me')!.id, 'early');
      expect(
        nextTicket(
          [asked('taken', agent: 'you'), late],
          after: 'x',
          me: 'me',
        )!.id,
        'late',
        reason: 'a colleague has the other one',
      );
      expect(nextTicket([late], after: 'late', me: 'me'), isNull);
    });

    test('somebody waits from the first question without an answer', () {
      DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
      final t = asked(
        'a',
        messages: [
          said('1', 'ca', ago(90)),
          said('2', 'me', ago(80)),
          said('3', 'ca', ago(30)),
          said('4', 'ca', ago(10)),
        ],
      );
      expect(t.waitingSince, ago(30));
      expect(asked('b', messages: [said('1', 'me', ago(3))]).waitingSince, isNull);
    });

    test('the day counts tickets, not messages, and how long the first answer took', () {
      DateTime at(int hour, [int minute = 0]) => DateTime(2026, 6, 18, hour, minute);
      final day = supportDayOf(
        [
          asked(
            'a',
            messages: [said('1', 'ca', at(9)), said('2', 'me', at(9, 10)), said('3', 'me', at(10))],
          ),
          asked(
            'b',
            status: TicketStatus.resolved,
            agent: 'me',
            messages: [said('4', 'cb', at(10)), said('5', 'me', at(10, 30))],
          ),
          asked('c', messages: [said('6', 'cc', at(8)), said('7', 'you', at(8, 5))]),
          asked(
            'yesterday',
            status: TicketStatus.resolved,
            agent: 'me',
            messages: [
              said('8', 'cyesterday', now.subtract(const Duration(days: 1, hours: 1))),
              said('9', 'me', now.subtract(const Duration(days: 1))),
            ],
          ),
        ],
        me: 'me',
        now: now,
      );
      expect(day.answered, 2);
      expect(day.solved, 1);
      expect(day.firstReply, const Duration(minutes: 20));
    });
  });

  group('a conversation', () {
    testWidgets('carries what was typed into the thread and says when it is seen', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(app.shows('I ordered zinc tablets and got vitamin C instead.'), isTrue);
      expect(app.shows('Today'), isTrue);

      await app.send('  I am sorry. Which item was it?  ');
      expect(app.wrongItem.last!.text, 'I am sorry. Which item was it?');
      expect(app.wrongItem.last!.senderId, _farah);
      expect(app.field.text, isEmpty);
      expect(find.byType(MessageBubble), findsNWidgets(2));
      expect(app.shows('Sent'), isTrue);

      app.as(_harish, 'readThread', {'id': app.wrongItem.id});
      await app.settle();
      expect(app.shows('Seen'), isTrue);
      expect(tester.widget<ReadMark>(find.byType(ReadMark)).state, MessageState.seen);
    });

    testWidgets('a message comes out of the field, also the very first one', (tester) async {
      final app = await _support(tester);
      final order = app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.accepted);
      await app.push(Paths.supportOrder(order.id));
      await app.press(named(RegExp('^Message ')));
      expect(app.shows('No messages yet'), isTrue);
      await tester.enterText(find.byType(TextField), 'Hello, your order is packed soon.');
      await tester.pump();
      final field = tester.getRect(find.byType(TextField));
      await tester.tap(named('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final shape = tester.renderObject<RenderBubbleShape>(find.byType(BubbleShape));
      expect(shape.arrival!.from!.overlaps(field), isTrue);
      await app.settle();
      expect(app.shows('No messages yet'), isFalse);
      expect(app.shows('Hello, your order is packed soon.'), isTrue);
    });

    testWidgets('at a desk Enter sends, and Shift with Enter does not', (tester) async {
      final app = await _customer(tester);
      await app.push(Paths.chat(app.orderChat.id));
      await tester.enterText(find.byType(TextField), 'Almost there');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await app.settle();
      expect(app.orderChat.last!.text, isNot('Almost there'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await app.settle();
      expect(app.orderChat.last!.text, 'Almost there');
      expect(app.field.text, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('on a phone only the button sends', (tester) async {
      final app = await _customer(tester);
      await app.push(Paths.chat(app.orderChat.id));
      await tester.enterText(find.byType(TextField), 'Not yet');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await app.settle();
      expect(app.orderChat.last!.text, isNot('Not yet'));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('has nothing to send while the field is empty', (tester) async {
      final app = await _support(tester);
      final before = app.wrongItem.messages.length;
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.press(named('Send'));
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      await app.press(named('Send'));
      expect(app.wrongItem.messages, hasLength(before));
    });

    testWidgets('puts a quick reply into the field and never sends it by itself', (tester) async {
      final app = await _customer(tester);
      final before = app.orderChat.messages.length;
      await app.push(Paths.chat(app.orderChat.id));
      await app.press(find.text('Where are you?'));
      expect(app.field.text, 'Where are you?');
      expect(app.orderChat.messages, hasLength(before));
      expect(find.text('Please ring the bell'), findsNothing, reason: 'they make room');

      await app.send('Where are you now?');
      expect(app.orderChat.last!.text, 'Where are you now?');
      expect(find.text('Please ring the bell'), findsOne);
    });

    testWidgets('offers a rider the words of a rider', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
      final job = app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
      final id = asJson(app.as(_ravi, 'orderChat', {'id': job.id})).str('id');
      app.as(app.me.id, 'takeJob', {'id': job.id});
      app.as(app.me.id, 'pickUp', {
        'id': job.id,
        'code': app.all.get(Col.orders, job.id).pickupCode,
      });
      await app.settle();
      await app.push(Paths.chat(id));
      expect(find.text('I am outside'), findsOne);
      expect(find.text('Two minutes away'), findsOne);
      expect(app.shows('No messages yet'), isTrue);
      expect(app.shows('${firstNameOf(job.customer.name)} gets a notification'), isTrue);
    });

    testWidgets('keeps a draft for each conversation', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await tester.enterText(find.byType(TextField), 'I will ask the shop about');
      await app.press(named('Back'));
      await app.push(Paths.supportTicket(app.credit.id));
      expect(app.field.text, isEmpty);
      await app.press(named('Back'));
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(app.field.text, 'I will ask the shop about');
      await app.send('I will ask the shop about it.');
      await app.press(named('Back'));
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(app.field.text, isEmpty);
    });

    testWidgets('forgets drafts when somebody signs out of a pharmacy', (tester) async {
      final app = await _customer(tester);
      final server = await app.connect(Role.customer);
      await app.push(Paths.chat(app.orderChat.id));
      await tester.enterText(find.byType(TextField), 'My neighbour can take it');
      await app.press(named('Back'));
      final store = app.container.read(storeProvider);
      Iterable<String> drafts() => store.keys.where((key) => key.contains('draft'));
      expect(drafts(), hasLength(1));
      await server.signOut();
      await app.settle();
      expect(drafts(), isEmpty);
    });

    testWidgets('keeps a message that did not get through, to be sent again', (tester) async {
      final app = await _support(tester);
      final server = await app.connect(Role.support);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      server.offline = true;
      await app.send('One moment please.');
      expect(app.shows('Not sent. No connection.'), isTrue);
      expect(app.wrongItem.last!.senderId, _harish);

      await app.press(find.text('Retry'));
      expect(app.shows('Not sent.'), isTrue, reason: 'there is still no connection');
      server.offline = false;
      await app.press(find.text('Retry'));
      expect(app.shows('Not sent.'), isFalse);
      expect(app.wrongItem.last!.text, 'One moment please.');
      expect(find.byType(MessageBubble), findsNWidgets(2));
    });

    testWidgets('forgets a failed message when told to', (tester) async {
      final app = await _support(tester);
      final server = await app.connect(Role.support);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      server.offline = true;
      await app.send('One moment please.');
      await app.press(find.text('Delete'));
      expect(find.byType(MessageBubble), findsOne);
      server.offline = false;
      await app.settle();
      expect(app.wrongItem.last!.senderId, _harish);
    });

    testWidgets('never sends twice when only the answer got lost', (tester) async {
      final app = await _support(tester);
      final server = await app.connect(Role.support);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      server.mute = true;
      await app.send('One moment please.');
      expect(app.shows('Not sent.'), isFalse, reason: 'it is there');
      expect(app.wrongItem.messages, hasLength(2));
      expect(find.byType(MessageBubble), findsNWidgets(2));
    });

    testWidgets('keeps the order of what was written on a slow connection', (tester) async {
      final app = await _support(tester);
      final server = await app.connect(Role.support);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      server.pause = const Duration(milliseconds: 700);
      for (final words in ['First', 'Second', 'Third']) {
        await tester.enterText(find.byType(TextField), words);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(named('Send'));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await app.settle(100);
      expect(app.shows('Sending'), isTrue);
      expect(find.byType(MessageBubble), findsNWidgets(4));
      await app.settle(3000);
      expect(
        [for (final m in app.wrongItem.messages.skip(1)) m.text],
        ['First', 'Second', 'Third'],
      );
      expect(find.byType(MessageBubble), findsNWidgets(4));
      expect(app.shows('Sent'), isTrue);
    });

    testWidgets('opens at the first new message and leads down to the last', (tester) async {
      final app = await _support(tester);
      app.writeALot(_harish, app.wrongItem);
      await app.settle();
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(find.text('31 new messages'), findsOne);
      expect(find.text('Message number 1'), findsOne);
      expect(find.text('Message number 30'), findsNothing);
      expect(app.wrongItem.unreadFor(_farah), 31, reason: 'nobody has seen the end yet');

      await app.press(named(RegExp('^Go to the latest, 31 new messages')));
      expect(find.text('Message number 30'), findsOne);
      expect(app.wrongItem.unreadFor(_farah), 0);
      expect(named(RegExp('^Go to the latest')).hitTestable(), findsNothing);
    });

    testWidgets('does not move what somebody is reading', (tester) async {
      final app = await _support(tester);
      app.writeALot(_harish, app.wrongItem);
      app.as(_farah, 'readThread', {'id': app.wrongItem.id});
      await app.settle();
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(find.text('Message number 30'), findsOne);
      expect(find.textContaining('new message'), findsNothing);

      await tester.dragFrom(const Offset(195, 420), const Offset(0, 600));
      await app.settle();
      final line = [for (var i = 1; i <= 30; i++) find.text('Message number $i').hitTestable()]
          .firstWhere((f) => f.evaluate().isNotEmpty);
      final place = tester.getTopLeft(line);
      app.write(_harish, app.wrongItem, 'Are you there?');
      await app.settle();
      app.write(_harish, app.wrongItem, 'Hello?');
      await app.settle();
      expect(tester.getTopLeft(line), place);
      expect(app.wrongItem.unreadFor(_farah), 2);

      await app.press(named('Go to the latest, 2 new messages'));
      expect(find.text('Hello?'), findsOne);
      expect(app.wrongItem.unreadFor(_farah), 0);
    });

    testWidgets('counts as read only while it is in sight', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(app.wrongItem.unreadFor(_farah), 0);
      await app.push(Paths.supportPerson(_harish));
      app.write(_harish, app.wrongItem, 'Hello?');
      await app.settle();
      expect(app.wrongItem.unreadFor(_farah), 1);
      app.router.pop();
      await app.settle();
      expect(app.wrongItem.unreadFor(_farah), 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      app.write(_harish, app.wrongItem, 'Anybody there?');
      await app.settle();
      expect(app.wrongItem.unreadFor(_farah), 1, reason: 'the app is not in front');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await app.settle();
      expect(app.wrongItem.unreadFor(_farah), 0);
    });

    testWidgets('says who writes when more than two people do', (tester) async {
      final app = await _customer(tester);
      await app.push(Paths.chat(app.orderChat.id));
      expect(app.shows('Ravi Shenoy, pharmacy'), isTrue);
      expect(app.shows('Kiran Gowda, rider'), isTrue);
      expect(app.shows('Your rider'), isTrue, reason: 'he has the bag');
      expect(find.byType(OrderStrip), findsOne);
      await app.press(find.byType(OrderStrip));
      expect(app.path, Paths.customerOrder(app.orderChat.orderId!));
    });

    testWidgets('names whoever answers on top, and what they do here', (tester) async {
      final app = await _customer(tester);
      Future<(String, String)> topOf(ChatThread t) async {
        await app.push(Paths.chat(t.id));
        return app.top;
      }

      expect(await topOf(app.ticket('One strip is missing')), ('Farah Sheikh', 'Support'));
      expect(await topOf(app.ticket('crocin')), ('Ravi Shenoy', 'Pharmacist'));
      app.as(_ananya, 'openTicket', {
        'subject': 'charged twice',
        'topic': 'Payment',
        'text': 'I see the amount two times.',
      });
      final asked = app.ticket('charged twice');
      expect(await topOf(asked), ('Support', 'Charged twice'), reason: 'nobody has it yet');
      app.write('usr_nandini', asked, 'I am sorry, one of them comes back today.');
      await app.settle();
      expect(app.top, (app.ticket('charged twice').agentName, 'Pharmacy'));

      // Whoever has the bag is the one to ask. Before and after that it is the pharmacy.
      expect(await topOf(app.orderChat), ('Kiran Gowda', 'Your rider'));
      final done = app.all
          .all(Col.orders)
          .lastWhere((o) => o.customer.id == _ananya && o.status == OrderStatus.delivered);
      final chat = asJson(app.as(_ananya, 'orderChat', {'id': done.id})).str('id');
      expect(await topOf(app.all.get(Col.threads, chat)), ('Pharmacy', 'Order ${done.number}'));
    });

    testWidgets('copies on a long press, and asks first when there is more to do', (tester) async {
      final copied = _watchClipboard(tester);
      final app = await _support(tester);
      app.write(_farah, app.wrongItem, 'Which item was it?');
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await tester.longPress(find.text('Which item was it?'));
      await app.settle();
      expect(copied, ['Which item was it?']);
      expect(app.shows('Message copied'), isTrue);

      final theirs = app.wrongItem.messages.first.text;
      await tester.longPress(find.text(theirs));
      await app.settle();
      expect(row('Report'), findsOne);
      await app.press(row('Copy'));
      expect(copied.last, theirs);
      expect(row('Copy'), findsNothing);
    });

    testWidgets('links lead where they say', (tester) async {
      final app = await _support(tester), links = _watchLinks();
      await app.connect(Role.support);
      app.write(_harish, app.wrongItem, 'See www.example.in, write to me@example.in');
      app.write(_harish, app.wrongItem, 'It was P-1435, and not P-9999');
      await app.settle();
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await _tapLink(app, 'www.example.in');
      await _tapLink(app, 'me@example.in');
      expect([for (final l in links) '$l'], ['https://www.example.in', 'mailto:me@example.in']);
      await _tapLink(app, 'P-1435');
      expect(app.path, Paths.supportOrder(app.wrongItem.orderId!));
    });

    testWidgets('takes a photo along and opens it large', (tester) async {
      final real = Photos.picker;
      addTearDown(() => Photos.picker = real);
      Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.press(named('Add photo'));
      await tester.tap(find.text('Camera'));
      await develop(tester);
      await app.settle();
      expect(named('Photo to send'), findsOne);
      await app.press(named('Remove photo'));
      expect(named('Photo to send'), findsNothing);

      await app.press(named('Add photo'));
      await tester.tap(find.text('Gallery'));
      await develop(tester);
      await app.settle();
      await app.send('This one?');
      expect(app.wrongItem.last!.text, 'This one?');
      expect(app.wrongItem.last!.photo, isNotNull);
      expect(named('Photo to send'), findsNothing);
      await app.press(named(RegExp('Your photo')));
      expect(named('Photo viewer'), findsOne);
    });

    testWidgets('closes for a rider once the bag is delivered', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
      await app.push(Paths.chat(app.orderChat.id));
      expect(app.shows('Chat closed'), isTrue);
      expect(app.shows('Chats end when the order is delivered'), isTrue);
      await app.press(find.text('Go back'));
      expect(app.path, Paths.riderHome);
    });

    testWidgets('works without motion', (tester) async {
      final app = await _customer(tester, lessMotion: true);
      await app.push(Paths.chat(app.orderChat.id));
      await app.send('Thank you');
      expect(app.orderChat.last!.text, 'Thank you');
      expect(app.shows('Sent'), isTrue);
    });
  });

  group('the dots of whoever is typing', () {
    /// Opens a conversation in which the person has had the last word, with everybody awake.
    Future<(TestApp, String)> begin(WidgetTester tester, Role role, {String? topic}) async {
      final app = await startApp(tester, role: role);
      final me = app.me.id;
      Object? reply;
      if (topic != null) {
        reply = app.as(me, 'openTicket', {'subject': 'Hi', 'topic': topic, 'text': 'A question'});
      } else if (role == Role.rider) {
        final bag = app.late;
        app
          ..as(me, 'takeJob', {'id': bag.id})
          ..as(me, 'pickUp', {'id': bag.id, 'code': bag.pickupCode});
        reply = app.as(me, 'orderChat', {'id': bag.id});
      }
      final id = switch (role) {
        Role.support => app.wrongItem.id,
        _ => reply == null ? app.orderChat.id : asJson(reply).str('id'),
      };
      await app.push(role == Role.support ? Paths.supportTicket(id) : Paths.chat(id));
      if (topic == null) await app.send('Hello');
      return (app..bringToLife(), id);
    }

    for (final (who, role, topic, other) in const [
      ('a customer and support', Role.customer, 'Order', Role.support),
      ('a customer and the pharmacist', Role.customer, pharmacistTopic, Role.shopkeeper),
      ('a customer and the rider', Role.customer, null, Role.rider),
      ('a rider and the customer', Role.rider, null, Role.customer),
      ('a rider and support', Role.rider, 'Delivery', Role.support),
      ('support and whoever asked', Role.support, null, Role.customer),
    ]) {
      testWidgets('$who: they come after a moment and go with the answer', (tester) async {
        final (app, id) = await begin(tester, role, topic: topic);
        await app.watchAnswer(id);
        for (final words in ['Are you there?', 'Okay', 'Thank you']) {
          await tester.enterText(find.byType(TextField), words);
          await tester.pump();
          await tester.tap(named('Send').first);
          await tester.pump();
          final (:reads, :types, :message) = await app.watchAnswer(id);
          expect(message.senderRole, other);
          expect(reads, inInclusiveRange(9, 31), reason: 'one to three seconds');
          expect(types, inInclusiveRange(19, 35), reason: 'as long as it takes to type it');
        }
        for (var s = 0; s < 10; s++) {
          await app.settle(1000);
          expect(app.dots, 0);
        }
      });

      testWidgets('$who: one more message makes them start over', (tester) async {
        final (app, id) = await begin(tester, role, topic: topic);
        await app.untilDots();
        expect(app.shows('Seen'), isTrue, reason: 'whoever answers has read it');
        final before = app.all.get(Col.threads, id).messages.length;
        await tester.enterText(find.byType(TextField), 'One more thing');
        await tester.pump();
        await tester.tap(named('Send').first);
        await tester.pump();
        expect(app.dots, 0, reason: 'there is something new to read');
        await app.watchAnswer(id);
        await app.settle(8000);
        expect(app.dots, 0);
        expect(app.all.get(Col.threads, id).messages, hasLength(before + 2));
      });

      testWidgets('$who: none are left after the app was away', (tester) async {
        final (app, id) = await begin(tester, role, topic: topic);
        await app.untilDots();
        final before = app.all.get(Col.threads, id).messages.length;
        await app.putAway(const Duration(minutes: 10));
        // Either the answer came in the meantime, or they begin with it now.
        if (app.all.get(Col.threads, id).messages.length == before) await app.watchAnswer(id);
        expect(app.dots, 0);
        await app.settle(8000);
        expect(app.dots, 0);
        expect(app.all.get(Col.threads, id).messages, hasLength(before + 1));
      });
    }

    testWidgets('come again on the way back into the conversation, and go with the answer', (
      tester,
    ) async {
      final (app, id) = await begin(tester, Role.customer, topic: 'Order');
      await app.untilDots();
      app.router.pop();
      await tester.pump(const Duration(milliseconds: 400));
      app.router.push<void>(Paths.chat(id)).ignore();
      await tester.pump(const Duration(milliseconds: 100));
      for (var tenth = 0; tenth < 40 && app.all.get(Col.threads, id).messages.length == 1;) {
        await tester.pump(const Duration(milliseconds: 100));
        tenth++;
      }
      expect(app.all.get(Col.threads, id).messages, hasLength(2));
      expect(app.dots, 0);
    });

    testWidgets('are not shown to somebody who writes there now', (tester) async {
      final (app, id) = await begin(tester, Role.customer, topic: 'Order');
      await app.untilDots();
      await app.backend.enter(Role.support);
      await tester.pump();
      app.router.push<void>(Paths.supportTicket(id)).ignore();
      for (var tenth = 0; tenth < 40; tenth++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(app.dots, 0);
      }
      expect(app.all.get(Col.threads, id).messages, hasLength(1));
    });

    testWidgets('need somebody to play them, and nobody does that for a real pharmacy', (
      tester,
    ) async {
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.send('Which item was it?');
      await app.settle(5000);
      expect(app.dots, 0, reason: 'they rest');

      await app.connect(Role.support);
      app.bringToLife();
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.send('Hello, are you there?');
      for (var i = 0; i < 24; i++) {
        await app.settle(500);
        expect(app.dots, 0);
      }
    });
  });

  group('the inbox', () {
    /// Those that support can answer. The questions for the pharmacist stand below them.
    List<String> names(WidgetTester tester) => [
      for (final TicketCard(:ticket) in tester.widgetList<TicketCard>(find.byType(TicketCard)))
        if (!ticket.isForPharmacist || ticket.status != TicketStatus.open) ticket.customerName,
    ];

    testWidgets('puts the most pressing ticket on top', (tester) async {
      final app = await _support(tester);
      expect(names(tester), ['Harish Murthy', 'Sunita Reddy', 'Faizan Ahmed']);
      expect(named('Open, 3'), findsOne);
      expect(find.text('48 min'), findsOne);
      expect(named(RegExp('^Harish Murthy, Wrong item in my bag, waiting for 48 min')), findsOne);

      // Only of those that wait it matters how many are left.
      await app.press(named('Answered'));
      expect(names(tester), ['Vikram Joshi']);
      await app.press(named('Solved'));
      expect(names(tester), ['Ananya Rao', 'Ananya Rao']);
    });

    testWidgets('a new question appears by itself, and an answer moves it on', (tester) async {
      final app = await _support(tester);
      app.as('usr_rohan', 'openTicket', {
        'subject': 'Card was charged twice',
        'topic': 'Payment',
        'text': 'I see the amount two times.',
      });
      await app.settle();
      expect(named('Open, 4'), findsOne);
      expect(named('Tickets, 4 waiting'), findsOne, reason: 'the bar below says it on every tab');
      app.write(_farah, app.wrongItem, 'I am sorry about that.');
      await app.settle();
      expect(names(tester), isNot(contains('Harish Murthy')));
      await app.press(tab('Answered'));
      expect(names(tester), ['Harish Murthy', 'Vikram Joshi'], reason: 'one of them is urgent');
      expect(app.shows('You: I am sorry about that.'), isTrue);
    });

    testWidgets('a push to the right takes a ticket, and can be undone', (tester) async {
      final app = await _support(tester), card = find.byType(TicketCard);
      await tester.drag(card.first, const Offset(200, 0));
      await app.settle();
      expect(app.shows('Assigned to you'), isTrue);
      expect(find.descendant(of: card.first, matching: find.text('Yours')), findsOne);
      expect(app.wrongItem.agentId, isNull, reason: 'it can still be undone');
      await app.undo();
      expect(find.descendant(of: card.first, matching: find.text('Yours')), findsNothing);
      await app.letGo();
      expect(app.wrongItem.agentId, isNull);

      await tester.drag(card.first, const Offset(200, 0));
      await app.letGo();
      expect(app.wrongItem.agentId, _farah);
      expect(app.wrongItem.status, TicketStatus.open);
    });

    testWidgets('a push to the left solves it, and the customer hears of it later', (tester) async {
      final app = await _support(tester), card = find.byType(TicketCard);
      bool told() => app.all
          .all(Col.notices)
          .any((n) => n.userId == _harish && n.title == 'Solved: Wrong item in my bag');
      await tester.drag(card.first, const Offset(-200, 0));
      await app.settle();
      expect(names(tester), ['Sunita Reddy', 'Faizan Ahmed']);
      expect(app.shows('Marked as solved'), isTrue);
      expect(told(), isFalse);
      await app.undo();
      expect(names(tester).first, 'Harish Murthy');
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.open);

      await tester.drag(card.first, const Offset(-200, 0));
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.resolved);
      expect(told(), isTrue);
      await app.press(tab('Solved'));
      expect(names(tester).take(2), ['Harish Murthy', 'Ananya Rao']);
    });

    testWidgets('solves it also when somebody is already elsewhere', (tester) async {
      final app = await _support(tester);
      await tester.drag(find.byType(TicketCard).first, const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(tab('Answered'));
      await app.settle();
      expect(app.shows('Marked as solved'), isTrue);
      expect(named('Open, 2'), findsOne);
      await app.press(tab('Solved'));
      expect(names(tester), ['Harish Murthy', 'Ananya Rao', 'Ananya Rao']);
      await app.undo();

      await app.press(tab('Open'));
      await tester.drag(find.byType(TicketCard).first, const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 60));
      await app.go(Paths.supportOrders);
      expect(app.shows('Marked as solved'), isTrue);
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.resolved);
    });

    testWidgets('a small push does nothing', (tester) async {
      final app = await _support(tester);
      await tester.timedDrag(
        find.byType(TicketCard).first,
        const Offset(60, 0),
        const Duration(milliseconds: 500),
      );
      await app.letGo();
      expect(app.wrongItem.agentId, isNull);
      expect(app.path, Paths.supportHome);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('screen readers get the same two actions', (tester) async {
      final app = await _support(tester);
      final node = tester.getSemantics(find.byType(TicketCard).first);
      final data = node.getSemanticsData();
      expect(data.label, startsWith('Harish Murthy, Wrong item in my bag, waiting for 48 min'));
      expect(data.hasAction(SemanticsAction.tap), isTrue, reason: 'all in one place');
      final labels = [
        for (final id in data.customSemanticsActionIds ?? const <int>[])
          CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(labels, unorderedEquals(['Assign to me', 'Solve']));
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: CustomSemanticsAction.getIdentifier(
            const CustomSemanticsAction(label: 'Solve'),
          ),
        ),
      );
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.resolved);
    });

    testWidgets('stays open when the customer writes again right away', (tester) async {
      final app = await _support(tester);
      await tester.drag(find.byType(TicketCard).first, const Offset(-200, 0));
      await app.settle();
      app.write(_harish, app.wrongItem, 'Wait, there is one more thing.');
      await app.settle();
      expect(names(tester).first, 'Harish Murthy');
      expect(app.shows('Wait, there is one more thing.'), isTrue);
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.open);

      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.press(named('Mark as solved'));
      app.write(_harish, app.wrongItem, 'I found it.');
      await app.settle();
      expect(app.shows('Harish replied, ticket still open'), isTrue);
      expect(app.shows('Marked as solved'), isFalse);
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.open);
    });

    testWidgets('sends what was done when the app is put away', (tester) async {
      final app = await _support(tester);
      await tester.drag(find.byType(TicketCard).first, const Offset(-200, 0));
      await app.settle(300);
      expect(app.wrongItem.status, TicketStatus.open);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await app.settle(100);
      expect(app.wrongItem.status, TicketStatus.resolved);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await app.settle();
    });

    testWidgets('comes back when the pharmacy cannot be reached', (tester) async {
      final app = await _support(tester);
      final server = await app.connect(Role.support);
      server.offline = true;
      await tester.drag(find.byType(TicketCard).first, const Offset(-200, 0));
      await app.settle();
      expect(names(tester), isNot(contains('Harish Murthy')));
      await app.letGo();
      expect(app.shows('No connection.'), isTrue);
      expect(names(tester).first, 'Harish Murthy');
    });

    testWidgets('finds a ticket by name, order number and words', (tester) async {
      final app = await _support(tester);
      Future<void> look(String typed) async {
        await tester.enterText(find.byType(TextField), typed);
        await app.settle();
      }

      await look('vikram');
      expect(names(tester), ['Vikram Joshi']);
      await look('p-1435');
      expect(names(tester), ['Harish Murthy']);
      await look('strip counter');
      expect(names(tester), ['Ananya Rao'], reason: 'also the solved ones');
      await look('xyzzy');
      expect(app.shows('No results'), isTrue);
      await look('');
      expect(names(tester), hasLength(3));
    });

    testWidgets('rests when everybody has an answer', (tester) async {
      final app = await _support(
        tester,
        prepare: (db) {
          for (final t in db.all(Col.threads).toList()) {
            if (t.kind == ThreadKind.support) db.remove(Col.threads, t.id);
          }
        },
      );
      expect(named('Open'), findsOne, reason: 'without a number, because nobody is waiting');
      expect(app.shows('All caught up'), isTrue);
      await app.press(tab('Answered'));
      expect(app.shows('No answered tickets'), isTrue);
      await app.press(tab('Solved'));
      expect(app.shows('No solved tickets'), isTrue);
    });
  });

  group('a ticket', () {
    Future<TestApp> open(WidgetTester tester, String subject) async {
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.ticket(subject).id));
      return app;
    }

    Future<void> unfold(TestApp app) => app.press(named(RegExp('^Details: ')));

    testWidgets('has everything about the person behind a pull', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      expect(app.shows('P-1435, delivered'), isTrue);
      expect(app.shows('Urgent'), isTrue);
      expect(action('Refund'), findsNothing);

      final handle = tester.getCenter(named(RegExp('^Details: ')));
      await tester.timedDragFrom(handle, const Offset(0, 420), const Duration(milliseconds: 400));
      await app.settle();
      expect(action('Refund'), findsOne);
      expect(action('Add credit'), findsOne);
      expect(row('Harish Murthy'), findsOne);
      expect(find.byType(OrderStrip), findsOne);
      final before = app.all
          .all(Col.orders)
          .lastWhere((o) => o.customer.id == _harish && !o.isCounter && o.number != 'P-1435');
      expect(row(before.number), findsOne, reason: 'what they ordered before');

      await app.press(named('Close the details'));
      expect(action('Refund'), findsNothing);
    });

    testWidgets('is the same page wherever support opens it', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.chat(app.wrongItem.id));
      expect(named('Mark as solved'), findsOne);
      await unfold(app);
      expect(action('Refund'), findsOne);
    });

    testWidgets('makes room again when somebody starts to write', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      await unfold(app);
      expect(action('Refund'), findsOne);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await app.settle();
      expect(action('Refund'), findsNothing);
      expect(app.shows('I ordered zinc tablets'), isTrue);
      expect(tester.getRect(named('Send')).bottom, lessThan(844 - 320));
    });

    testWidgets('gives back what an item cost, and never more than is left', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      Order order() => app.all.get(Col.orders, app.wrongItem.orderId!);
      final total = order().bill.total, zinc = app.worthOf(order(), 'Zinc 20');
      await unfold(app);
      expect(named('Refund, $total'), findsOne, reason: 'as much as can go back');
      await app.press(action('Refund'));

      await tester.enterText(find.byType(MoneyField), '99999');
      await app.press(find.text('Wrong item'));
      await app.press(find.textContaining(RegExp('^Refund ₹')));
      expect(app.shows('Up to $total can be refunded'), isTrue);
      expect(order().refunded, Money.zero);

      await app.press(
        find.descendant(of: find.byType(ChoiceChips<int>).last, matching: find.text('Zinc 20')),
      );
      await app.press(find.textContaining(RegExp('^Refund ₹')));
      expect(order().refunded, zinc);
      expect(Money(balanceOf(app.all, _harish, LedgerKind.wallet)), zinc);
      await app.letGo();
      await unfold(app);
      expect(find.text('$zinc refunded'), findsOne);
      expect(named('Refund, ${total - zinc}'), findsOne, reason: 'as much as is left');
    });

    testWidgets('is dealt with in seven taps', (tester) async {
      final app = await _support(tester);
      var taps = 0;
      Future<void> tap(Finder what) async {
        expect(what.hitTestable(), findsOne, reason: 'in sight after $taps taps');
        await tester.tap(what);
        await app.settle();
        taps++;
      }

      await tap(find.bySemanticsLabel(RegExp('^Harish Murthy')).first);
      await tap(named(RegExp('^Details: ')));
      expect(find.byType(OrderTrack), findsNothing, reason: 'that road is at its end');
      final back = app.worthOf(app.all.get(Col.orders, app.wrongItem.orderId!), 'Zinc 20');
      await tap(find.text('Zinc 20'));
      await tap(find.text('Wrong item'));
      await tap(find.textContaining(RegExp('^Refund ₹')));
      expect(app.all.get(Col.orders, app.wrongItem.orderId!).refunded, back);

      // The panel has made room, and the words are there.
      expect(action('Refund'), findsNothing);
      final words = 'I am sorry, Harish. $back for Zinc 20 is back in your wallet.';
      expect(app.field.text, words);
      await tap(find.text('Send and solve'));
      expect(app.wrongItem.last!.text, words);
      expect(app.shows('Marked as solved'), isTrue);
      expect(find.text('Undo').hitTestable(), findsOne);
      await tap(find.text('Next: Sunita'));
      expect(taps, 7);
      expect(app.path, Paths.supportTicket(app.credit.id));
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.resolved);
      expect(app.wrongItem.agentId, app.me.id);
    });

    testWidgets('money goes back in cash, and the shop hears of it', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      final back = app.worthOf(app.all.get(Col.orders, app.wrongItem.orderId!), 'Zinc 20');
      await unfold(app);
      await app.press(find.text('Zinc 20'));
      // Support is not where the drawer is.
      expect(app.shows('Reaches the wallet at once'), isTrue);
      await app.press(find.text('Cash'));
      expect(app.shows('The shop pays it in cash'), isTrue);
      await app.press(find.text('Wrong item'));
      await app.press(find.textContaining(RegExp('^Refund ₹')));
      expect(balanceOf(app.all, _harish, LedgerKind.wallet), 0);
      expect(app.field.text, 'I am sorry, Harish. You get $back for Zinc 20 back in cash.');
      expect(
        app.all.all(Col.notices).where((n) => n.title.endsWith('refunded P-1435')).single.body,
        contains('$back went back in cash'),
      );
      final order = app.all.get(Col.orders, app.wrongItem.orderId!);
      final done = savedReplies(app.wrongItem, order: order);
      expect(
        done.singleWhere((r) => r.title == 'Refund sent').text,
        'The refund of $back for order P-1435 went back in cash.',
      );

      // That pack is done with. The others are still there.
      await app.letGo();
      await unfold(app);
      expect(
        find.descendant(of: find.byType(OrderStrip), matching: find.text('Zinc 20')),
        findsNothing,
      );
      await app.press(action('Refund'));
      expect(find.text('Zinc 20'), findsNothing);
    });

    testWidgets('leaves words alone that were typed already', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      await tester.enterText(find.byType(TextField), 'One moment, please.');
      await app.settle();
      await unfold(app);
      await app.press(find.text('Zinc 20'));
      await app.press(find.text('Wrong item'));
      await app.press(find.textContaining(RegExp('^Refund ₹')));
      expect(app.field.text, 'One moment, please.');
    });

    testWidgets('stays open when the last word does not get through', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      final line = await app.connect(Role.support);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      line.offline = true;
      await tester.enterText(find.byType(TextField), 'All done.');
      await app.settle();
      await app.press(find.text('Send and solve'));
      expect(app.shows('Marked as solved'), isTrue);
      line.offline = false;
      await app.letGo();
      expect(app.shows('Marked as solved'), isFalse);
      expect(app.wrongItem.status, TicketStatus.open);
      expect(app.shows('Not sent. No connection.'), isTrue);
    });

    testWidgets('puts something into the wallet, with a reason', (tester) async {
      final app = await open(tester, 'Credit not showing');
      final who = app.credit.customerId;
      final before = balanceOf(app.all, who, LedgerKind.wallet);
      await unfold(app);
      await app.press(action('Add credit'));
      await app.press(find.text('₹50'));
      await app.press(find.textContaining(RegExp('^Add ₹')));
      expect(app.shows('Enter a reason'), isTrue);
      await app.press(find.text('Sorry for the delay'));
      await app.press(find.textContaining(RegExp('^Add ₹')));
      expect(balanceOf(app.all, who, LedgerKind.wallet), before + 5000);
    });

    testWidgets('can be taken and given another priority', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      await unfold(app);
      await app.press(action('Assign to me'));
      expect(action('Assign to me'), findsNothing);
      await tester.ensureVisible(tab('Normal'));
      await app.press(tab('Normal'));
      expect(app.wrongItem.priority, TicketPriority.normal);
      await app.letGo();
      expect(app.wrongItem.agentId, _farah);
      expect(app.wrongItem.priority, TicketPriority.normal);
    });

    testWidgets('is solved in one tap, with the way back where it says so', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      final mark = find.byType(SolvedMark), undo = find.text('Undo');
      expect(mark, findsNothing);
      await app.press(named('Mark as solved'));
      expect(find.descendant(of: mark, matching: undo), findsOne);
      expect(undo, findsOne, reason: 'there is no second one in a message above');
      await app.undo();
      expect(mark, findsNothing);
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.open);

      await app.press(named('Mark as solved'));
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.resolved);
      expect(mark, findsOne);
      expect(undo, findsNothing, reason: 'the customer has heard of it');

      await app.press(named('Reopen ticket'));
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.open);
    });

    testWidgets('was never solved when it is opened again in time', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      final notices = app.all.all(Col.notices).length;
      await app.press(named('Mark as solved'));
      await app.press(named('Reopen ticket'));
      await app.letGo();
      expect(app.wrongItem.status, TicketStatus.open);
      expect(app.all.all(Col.notices), hasLength(notices), reason: 'nobody has to hear of it');
    });

    testWidgets('has one conversation, also from the page of its order', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      final threads = app.all.all(Col.threads).length;
      await unfold(app);
      await app.press(find.descendant(of: find.byType(OrderStrip), matching: find.text('P-1435')));
      expect(app.path, Paths.supportOrder(app.wrongItem.orderId!));
      expect(
        tester.getSemantics(find.text('Reply')).getSemanticsData().label,
        'Reply\nwaiting for 48 min',
      );
      await app.press(find.text('Reply'));
      expect(app.path, Paths.supportTicket(app.wrongItem.id));
      await app.press(named('Back'));
      expect(app.path, Paths.supportHome, reason: 'it was the page below, not another one');
      expect(app.all.all(Col.threads), hasLength(threads));

      // From anywhere else it leads there just as well.
      await app.push(Paths.supportOrder(app.wrongItem.orderId!));
      await app.press(find.text('Reply'));
      expect(app.path, Paths.supportTicket(app.wrongItem.id));
      await app.send('I am sorry about that.');
      await app.press(named('Back'));
      expect(find.text('Reply'), findsNothing, reason: 'nobody waits any more');
      await app.press(named(RegExp('^Message Harish Murthy')));
      expect(app.path, Paths.supportTicket(app.wrongItem.id), reason: 'it is not solved yet');
      expect(app.all.all(Col.threads), hasLength(threads));
    });

    testWidgets('leads on to the next person once this one has an answer', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      expect(find.text('Next: Sunita'), findsNothing);
      await app.send('I will refund the zinc.');
      await app.press(find.text('Next: Sunita'));
      expect(app.path, Paths.supportTicket(app.credit.id));
      expect(find.byType(ChatView), findsOne);
      await app.press(named('Back'));
      expect(app.path, Paths.supportHome);
    });

    testWidgets('has saved replies with the name and the order in them', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      final before = app.wrongItem.messages.length;
      await app.press(named('Saved replies'));
      expect(find.text('Missing item'), findsOne);
      await tester.enterText(find.byType(TextField).last, 'refund now');
      await app.settle();
      expect(find.text('Missing item'), findsNothing);
      await app.press(find.text('Refund sent'));
      expect(
        app.field.text,
        'The refund for order P-1435 is in your wallet now. You can use it for your next order.',
      );
      expect(app.wrongItem.messages, hasLength(before));

      await tester.enterText(find.byType(TextField), '');
      await app.settle();
      await app.press(named('Saved replies'));
      await tester.enterText(find.byType(TextField).last, 'xyzzy');
      await app.settle();
      expect(app.shows('No results'), isTrue);
    });

    testWidgets('says when a colleague has it', (tester) async {
      final app = await _support(
        tester,
        prepare: (db) {
          final t = db.all(Col.threads).firstWhere((t) => t.subject == 'Wrong item in my bag');
          db.put(Col.threads, t.copyWith(agentId: () => 'usr_other', agentName: () => 'Meera Das'));
        },
      );
      expect(app.shows('With Meera'), isTrue);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      expect(app.shows('With Meera'), isTrue);
      await unfold(app);
      expect(action('Assign to me'), findsOne);
      expect(app.shows('With Meera'), isTrue, reason: 'whoever takes it still sees from whom');
    });

    testWidgets('stays calm when the account is deleted', (tester) async {
      final app = await open(tester, 'Wrong item in my bag');
      app.as(_harish, 'deleteAccount', {'password': demoPassword});
      await app.settle();
      expect(app.shows('Ticket not found'), isTrue);
      await app.press(find.text('All tickets'));
      expect(app.path, Paths.supportHome);
    });
  });

  group('a report', () {
    /// The way to report a message for whoever does not press long.
    Finder more(String said) => find.descendant(
      of: find.ancestor(of: find.text(said), matching: find.byType(MessageBubble)),
      matching: named('Copy or report'),
    );

    ChatThread report(TestApp app) => app.all.all(Col.threads).lastWhere((t) => t.isReport);

    testWidgets('of a message goes to the owner, whose answer is found there too', (tester) async {
      final app = await _customer(tester);
      await app.push(Paths.chat(app.orderChat.id));
      final said = app.orderChat.last!;
      expect(tester.getSize(more(said.text)), const Size(48, 48));
      await app.press(more(said.text));
      await app.press(row('Report'));
      expect(app.shows('Only the pharmacy owner sees this'), isTrue);
      await app.press(find.text('Rude or hurtful'));
      await app.press(find.text('Send report'));
      expect(app.shows('Report sent'), isTrue);
      expect(report(app).reportedId, said.id);
      expect(report(app).reportedIn, app.orderChat.id);
      expect(report(app).last!.text, 'Rude or hurtful');
      expect(find.text(said.text), findsOne, reason: 'a conversation keeps what was said');

      // Nobody reports the same thing twice. There is a way to what became of it instead.
      await app.settle(5000);
      await app.press(more(said.text));
      expect(row('Report'), findsNothing);
      expect(find.descendant(of: row('Reported'), matching: find.text('Received')), findsOne);
      await app.press(row('Reported'));
      expect(app.path, Paths.chat(report(app).id));
      final next = whatComesNext(report(app), app.container.read(shopProvider), now)!;
      expect(app.shows(next), isTrue);
      app.write('usr_nandini', report(app), 'Thank you. I have talked to him.');
      await app.settle();
      expect(app.shows('I have talked to him.'), isTrue);
      expect(app.shows(next), isFalse, reason: 'the answer is there');
      app.router.pop();
      await app.settle();
      await app.press(more(said.text));
      expect(app.shows('Nandini replied'), isTrue);
    });

    testWidgets('is offered to everybody but the owner, and never for their own words', (
      tester,
    ) async {
      for (final role in [Role.customer, Role.shopkeeper, Role.support, Role.admin]) {
        final app = await startApp(tester, role: role, path: Paths.homeOf(role), lessMotion: true);
        await app.push(Paths.chat(app.orderChat.id));
        final bubbles = tester.widgetList<MessageBubble>(find.byType(MessageBubble));
        expect(bubbles, isNotEmpty);
        for (final bubble in bubbles) {
          final isMine = bubble.line.message.senderId == app.me.id;
          expect(bubble.onMore == null, isMine || role == Role.admin, reason: role.name);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('of support is answered in a chat, and is no ticket of theirs', (tester) async {
      final app = await _support(tester);
      final waiting = app.container.read(ticketsByStatusProvider)[TicketStatus.open]!.length;
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.press(more(app.wrongItem.messages.first.text));
      await app.press(row('Report'));
      await app.press(find.text('Something else'));
      await tester.enterText(find.byType(EditableText).last, 'He writes this every day.');
      await app.press(find.text('Send report'));
      expect(app.container.read(ticketsByStatusProvider)[TicketStatus.open], hasLength(waiting));
      app.write('usr_nandini', report(app), 'Thank you, I will call him.');
      await app.push(Paths.notices);
      await app.press(find.textContaining('Nandini'));
      expect(app.path, Paths.chat(report(app).id));
      expect(app.shows('Thank you, I will call him.'), isTrue);
      expect(named('Mark as solved'), findsNothing);
      expect(named(RegExp('^Details')), findsNothing);
    });

    testWidgets('that did not get through can be sent again', (tester) async {
      final app = await _support(tester);
      final server = await app.connect(Role.support);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.press(more(app.wrongItem.messages.first.text));
      await app.press(row('Report'));
      await app.press(find.text('Advertising'));
      server.offline = true;
      await app.press(find.text('Send report'));
      expect(app.shows(const AppFault.offline().message), isTrue);
      server.offline = false;
      await app.settle(5000);
      await app.press(find.text('Send report'));
      expect(app.shows('Report sent'), isTrue);
      expect(report(app).last!.text, 'Advertising');
    });
  });

  group('a question for the pharmacist', () {
    const paracetamol = 'paracetamol-650';

    /// Asked by Harish, who does not know what it is called here.
    ChatThread ask(TestApp app, {String? productId}) {
      app.as(_harish, 'openTicket', {
        'subject': 'dolo',
        'text': 'Do you have dolo?',
        'topic': pharmacistTopic,
        'productId': ?productId,
      });
      return app.ticket('dolo');
    }

    Finder card(String name) =>
        find.descendant(of: find.byType(ProductCard), matching: find.text(name));

    testWidgets('has the name of whoever answered, and what they showed', (tester) async {
      final app = await _customer(tester);
      await app.push(Paths.chat(app.ticket('crocin').id));
      expect(app.top, ('Ravi Shenoy', 'Pharmacist'));
      final name = app.all.get(Col.products, paracetamol).name;
      expect(card(name), findsOne);
      await app.press(card(name));
      expect(app.path, Paths.product(paracetamol));
    });

    testWidgets('says when the answer comes while the shop is closed', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerHome,
        prepare: (db) => db.put(
          Col.settings,
          db.shop.copyWith(opensAt: 8 * 60, closesAt: 21 * 60, closedDates: [dayOf(now)]),
        ),
      );
      app.as(_ananya, 'openTicket', {
        'subject': 'Vitamin D',
        'text': 'Do you have vitamin D drops?',
        'topic': pharmacistTopic,
      });
      await app.push(Paths.chat(app.ticket('Vitamin D').id));
      expect(app.top, ('Pharmacist', 'Vitamin D'));
      expect(app.shows('tomorrow at 8 am.'), isTrue);
      app.write(_ravi, app.ticket('Vitamin D'), 'Yes, we do.');
      await app.settle();
      expect(app.shows('tomorrow at 8 am.'), isFalse);
      expect(app.top, ('Ravi Shenoy', 'Pharmacist'));
    });

    testWidgets('the shop answers with a product from the shelf', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
      final asked = ask(app), name = app.all.get(Col.products, paracetamol).name;
      await app.push(Paths.chat(asked.id));
      expect(app.shows('Harish Murthy'), isTrue);
      expect(find.text('Saved replies'), findsNothing, reason: 'those are the words of support');
      expect(find.text('I can get it for you'), findsOne);
      expect(find.text('May I call you?'), findsOne);

      await app.press(find.text('We have it'));
      await tester.enterText(find.byType(TextField).last, 'paracetamol');
      await app.settle();
      await app.press(row(name));
      final said = app.ticket('dolo').last!;
      expect((said.text, said.productId), ('Yes, we have $name.', paracetamol));
      expect(card(name), findsOne);
      expect(app.ticket('dolo').agentName, app.me.name);
      expect(app.ticket('dolo').status, TicketStatus.waiting);
      expect(find.text('Show another'), findsOne);
      expect(find.text('I can get it for you'), findsNothing);

      await app.press(card(name));
      expect(app.path, Paths.shopProduct(paracetamol));
      await app.press(named('Back'));
      await app.press(named('Mark as solved'));
      expect(app.shows('Marked as solved'), isTrue);
      await app.letGo();
      expect(app.ticket('dolo').status, TicketStatus.resolved);
    });

    testWidgets('a question about a product shows it on top', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
      final asked = ask(app, productId: paracetamol);
      await app.push(Paths.chat(asked.id));
      expect(find.byType(ProductStrip), findsOne);
      expect(find.text('We have it'), findsNothing, reason: 'nobody asked for that');
      await app.press(find.byType(ProductStrip));
      expect(app.path, Paths.shopProduct(paracetamol));
    });

    test('never says that something is here when it is not', () {
      final shelf = buildDemoWorld(now).db, p = shelf.get(Col.products, paracetamol);
      expect(wordsFor(p, asked: true), 'Yes, we have ${p.name}.');
      expect(wordsFor(p, asked: false), 'We have ${p.name}.');
      final out = p.copyWith(batches: []);
      expect(wordsFor(out, asked: true), '${p.name} is not here right now. I can get it for you.');
      final rx = shelf.all(Col.products).firstWhere((p) => p.needsRx && p.inStock);
      expect(wordsFor(rx, asked: true), endsWith('It needs a prescription.'));
    });

    testWidgets('support hands a ticket over, with a way back', (tester) async {
      final app = await _support(tester);
      final id = app.credit.id, before = app.credit.topic;
      await app.push(Paths.supportTicket(id));
      await app.press(named(RegExp('^Details: ')));
      await app.press(action('Send to pharmacist'));
      expect(app.shows('With pharmacist'), isTrue);
      expect(action('Send to pharmacist'), findsNothing);
      expect(action('Assign to me'), findsNothing, reason: 'the shop answers now');
      await app.undo();
      expect(action('Send to pharmacist'), findsOne);
      await app.letGo();
      expect(app.credit.topic, before);

      await app.press(action('Send to pharmacist'));
      await app.letGo();
      expect(app.credit.isForPharmacist, isTrue);
      expect((app.credit.status, app.credit.agentId), (TicketStatus.open, null));
      // Words of support do not change that, and there is nothing to solve for them.
      expect(find.text('Saved replies'), findsNothing);
      final reply = find.textContaining('I have asked our pharmacist, Sunita');
      await app.reveal(reply);
      await app.press(reply);
      expect(find.text('Send and solve'), findsNothing);
      await app.press(named('Send'));
      expect((app.credit.status, app.credit.agentId), (TicketStatus.open, null));
      expect(find.text('Next: Harish'), findsOne);
    });

    testWidgets('support sees who waits for the shop, below those who wait for support', (
      tester,
    ) async {
      final app = await _support(tester);
      ask(app, productId: paracetamol);
      await app.settle();
      expect(named('Open, 3'), findsOne);
      await app.reveal(find.text('With pharmacist'));
      await app.reveal(find.text('dolo'));
      await app.press(find.text('dolo'));
      expect(app.shows('With pharmacist'), isTrue);
      expect(find.byType(ProductStrip), findsNothing, reason: 'there are no products here');
    });

    testWidgets('a ticket can be given back', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportTicket(app.wrongItem.id));
      await app.press(named(RegExp('^Details: ')));
      await app.press(action('Assign to me'));
      // Nobody has heard of it yet, so nobody hears of this.
      await app.press(action('Unassign'));
      await app.letGo();
      expect(app.wrongItem.agentId, isNull);

      await app.press(action('Assign to me'));
      await app.letGo();
      expect(app.wrongItem.agentId, app.me.id);
      await app.press(action('Unassign'));
      expect(action('Assign to me'), findsOne);
      await app.letGo();
      expect(app.wrongItem.agentId, isNull);
      expect(app.wrongItem.status, TicketStatus.open);
    });
  });

  group('orders', () {
    List<String> numbers(WidgetTester tester) => [
      for (final card in tester.widgetList<SupportOrderCard>(find.byType(SupportOrderCard)))
        card.order.number,
    ];

    test('what needs a look, and why', () {
      final world = buildDemoWorld(now).db;
      Order of(OrderStatus status) =>
          world.all(Col.orders).firstWhere((o) => o.status == status && !o.needsRx && !o.isCounter);
      List<String> words(Order o, DateTime at, [ChatThread? asked]) => [
        for (final t in troubleWith(o, now: at, asked: asked)) t.words,
      ];
      final placed = of(OrderStatus.placed), packed = of(OrderStatus.packed);
      expect(words(placed, placed.createdAt.add(const Duration(minutes: 2))), isEmpty);
      expect(words(placed, placed.createdAt.add(const Duration(minutes: 9))), [
        'Not accepted for 9 min',
      ]);
      final since = packed.timeOf(OrderStatus.packed)!;
      expect(
        words(packed, since.add(const Duration(minutes: 3))),
        isNot(contains('No rider for 3 min')),
      );
      expect(
        words(packed, since.add(const Duration(minutes: 12))),
        contains('No rider for 12 min'),
      );
      final late = packed.slot!.end.add(const Duration(minutes: 5));
      expect(words(packed, late).first, '5 min late');
      final done = of(OrderStatus.delivered);
      expect(words(done, now), isEmpty);
      expect(words(done, now, asked('a')), ['About a']);
    });

    testWidgets('start with those that need a look, and leave out sales at the counter', (
      tester,
    ) async {
      final app = await _support(tester, path: Paths.supportOrders);
      expect(find.text('Needs attention'), findsOne);
      expect(find.text('On track'), findsOne);
      expect(numbers(tester).first, 'P-1435', reason: 'there is a ticket about it');
      expect(app.shows('Wrong item in my bag'), isTrue);
      app.as(_farah, 'updateTicket', {'id': app.wrongItem.id, 'status': 'resolved'});
      await app.settle();
      expect(find.text('Needs attention'), findsNothing);
      expect(find.text('On track'), findsNothing, reason: 'there is nothing to tell it from');
      expect(numbers(tester), isNot(contains('P-1435')));
      final desk = app.container.read(orderDeskProvider(now));
      final all = [...desk.trouble, ...desk.open, ...desk.delivered, ...desk.cancelled];
      expect(all.any((one) => one.order.isCounter), isFalse);
    });

    testWidgets('are sorted by how far they are', (tester) async {
      final app = await _support(tester, path: Paths.supportOrders);
      List<Order> shown() => [
        for (final card in tester.widgetList<SupportOrderCard>(find.byType(SupportOrderCard)))
          card.order,
      ];
      final open = app.all.all(Col.orders).where((o) => o.status.isOpen && !o.isCounter).length;
      // The delivered one with a ticket is there as well.
      expect(named('Open, ${open + 1}'), findsOne);

      await app.press(tab('Late'));
      expect(shown(), isEmpty);
      expect(app.shows('No late orders'), isTrue);

      await app.press(tab('Delivered'));
      expect(shown(), isNotEmpty);
      expect(shown().every((o) => o.status == OrderStatus.delivered), isTrue);
      expect(app.shows('Today'), isTrue);
      expect(app.shows('Wrong item in my bag'), isTrue, reason: 'its ticket is told here, too');

      await app.press(tab('Cancelled'));
      expect(shown(), isNotEmpty);
      expect(shown().every((o) => o.status.isFailed), isTrue);
    });

    testWidgets('the late ones have a place of their own', (tester) async {
      final app = await _support(
        tester,
        path: Paths.supportOrders,
        prepare: (db) {
          final o = db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
          final end = now.subtract(const Duration(minutes: 7));
          final slot = o.slot!.copyWith(start: end.subtract(const Duration(minutes: 30)), end: end);
          db.put(Col.orders, o.copyWith(slot: () => slot));
        },
      );
      expect(app.shows('7 min late'), isTrue);
      expect(numbers(tester).first, app.late.number, reason: 'nothing is worse than that');
      await app.press(tab('Late'));
      expect(numbers(tester), [app.late.number]);
    });

    testWidgets('say so while there are none', (tester) async {
      final app = await _support(
        tester,
        path: Paths.supportOrders,
        prepare: (db) {
          for (final o in db.all(Col.orders).toList()) {
            db.remove(Col.orders, o.id);
          }
        },
      );
      for (final (filter, words) in [
        ('Open', 'No open orders'),
        ('Late', 'No late orders'),
        ('Delivered', 'No delivered orders'),
        ('Cancelled', 'No cancelled orders'),
      ]) {
        await app.press(tab(filter));
        expect(app.shows(words), isTrue);
      }
    });

    testWidgets('can be found by number, name and phone', (tester) async {
      final app = await _support(tester, path: Paths.supportOrders);
      Future<void> look(String typed) async {
        await tester.enterText(find.byType(TextField), typed);
        await app.settle();
      }

      await look('1440');
      expect(numbers(tester), ['P-1440']);
      await look('lalitha');
      final first = tester.widgetList<SupportOrderCard>(find.byType(SupportOrderCard)).first.order;
      expect(first.customer.id, 'usr_lalitha');
      expect(first.status.isOpen, isTrue, reason: 'the open one is what it is about');
      await look(app.all.get(Col.users, _ananya).phone);
      expect(numbers(tester).first, 'P-1440');
      await look('xyzzy');
      expect(app.shows('No results'), isTrue);
    });

    testWidgets('an order shows where it is, who has it and what is in it', (tester) async {
      final app = await _support(tester, path: Paths.supportHome);
      final order = app.all.get(Col.orders, app.orderChat.orderId!);
      await app.push(Paths.supportOrder(order.id));
      expect(find.byType(LiveMap), findsOne);
      expect(app.shows('On the way with Kiran'), isTrue);
      expect(named('Call Ananya Rao'), findsOne);
      expect(named(RegExp('^Call Kiran')), findsOne);
      final seen = StringBuffer(app.words);
      for (var i = 0; i < 4; i++) {
        await tester.dragFrom(const Offset(195, 600), const Offset(0, -420));
        await app.settle(400);
        seen.write(app.words);
      }
      expect('$seen', contains('Order updates'));
      expect('$seen', contains(order.lines.first.name));
      for (final secret in [order.deliveryCode, order.pickupCode]) {
        expect(secret, isNotEmpty);
        expect('$seen', isNot(contains(secret)));
      }

      await tester.fling(find.byType(CustomScrollView).last, const Offset(0, 3000), 5000);
      await app.settle(1500);
      for (final who in ['Ananya', 'Kiran']) {
        await app.press(named(RegExp('^Message $who')));
        expect(app.path, Paths.chat(app.orderChat.id), reason: 'both of them read it');
        await app.press(named('Back'));
      }
    });

    testWidgets('a chat begins with the first word about an order', (tester) async {
      final app = await _support(tester);
      final order = app.late;
      await app.push(Paths.supportOrder(order.id));
      await app.press(named(RegExp('^Message ')));
      expect(app.shows('No messages yet'), isTrue);
      await app.send('A rider will collect it in a minute.');
      final chat = app.all.all(Col.threads).firstWhere((t) => t.orderId == order.id);
      expect(chat.last!.senderId, _farah);
    });

    testWidgets('money goes back from the order as well, but not twice', (tester) async {
      final app = await _support(tester);
      final id = app.wrongItem.orderId!;
      await app.push(Paths.supportOrder(id));
      await app.press(find.text('Refund'));
      await app.press(find.text('Full amount'));
      await app.press(find.text('Wrong item'));
      await app.press(find.textContaining(RegExp('^Refund ₹')));
      final order = app.all.get(Col.orders, id);
      expect(order.refunded, order.bill.total);
      expect(find.text('Refund'), findsNothing);
      expect(find.text('Reply'), findsOne, reason: 'money alone is no answer');
    });

    testWidgets('a sale at the counter stays there, with the name of the patient', (tester) async {
      final app = await _support(tester);
      final sale = app.all.all(Col.orders).firstWhere((o) => o.isCounter);
      await app.push(Paths.supportOrder(sale.id));
      expect(app.shows('Order not found'), isTrue);
    });

    testWidgets('an unknown order leads back to the list', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportOrder('nope'));
      expect(app.shows('Order not found'), isTrue);
      await app.press(find.text('All orders'));
      expect(app.path, Paths.supportOrders);
    });
  });

  group('people', () {
    testWidgets('who waits for something comes first', (tester) async {
      final app = await _support(tester, path: Paths.supportPeople);
      expect(app.shows('Active'), isTrue);
      expect(row('Harish Murthy'), findsOne);
      expect(app.shows('Wrong item in my bag'), isTrue);
      expect(row('Faizan Ahmed'), findsOne, reason: 'a rider asked, too');
    });

    testWidgets('can be found by name and by phone number', (tester) async {
      final app = await _support(tester, path: Paths.supportPeople);
      await tester.enterText(find.byType(TextField), '00015');
      await app.settle();
      expect(find.byType(PanelRow), findsOne);
      expect(row('Harish Murthy'), findsOne);
      await tester.enterText(find.byType(TextField), 'santhosh');
      await app.settle();
      expect(row('Santhosh Naik'), findsOne, reason: 'riders call as well');
      await tester.enterText(find.byType(TextField), 'xyzzy');
      await app.settle();
      expect(app.shows('No results'), isTrue);
      await app.press(find.text('Clear search'));
      expect(app.shows('Active'), isTrue);
    });

    testWidgets('one page has their tickets, orders and money', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportPerson(_ananya));
      expect(app.shows('Ananya Rao'), isTrue);
      await app.reveal(row('One strip is missing'));
      await app.press(row('One strip is missing'));
      expect(app.path, Paths.supportTicket(app.ticket('One strip is missing').id));
      await app.press(named('Back'));
      await app.reveal(find.text('Transactions'));
      await app.reveal(find.textContaining('Refund'));
      await app.reveal(tab('Points'));
      await app.press(tab('Points'));
      expect(app.shows('No transactions yet'), isFalse);
    });

    testWidgets('many tickets fold up, the solved ones last', (tester) async {
      final app = await _support(tester);
      for (var i = 1; i <= 3; i++) {
        app.as(_ananya, 'openTicket', {
          'subject': 'Question $i',
          'topic': 'Order',
          'text': 'Could you tell me more?',
        });
      }
      await app.push(Paths.supportPerson(_ananya));
      expect(row('Question 1'), findsOne);
      expect(row('One strip is missing'), findsNothing);
      await app.reveal(row('Show all 5'));
      await app.press(row('Show all 5'));
      expect(row('One strip is missing'), findsOne);
      await app.reveal(row('Show less'));
      await app.press(row('Show less'));
      expect(row('One strip is missing'), findsNothing);
    });

    testWidgets('the wallet can be topped up from there', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportPerson(_harish));
      await app.press(find.text('Add credit'));
      await app.press(find.text('₹100'));
      await app.press(find.text('Sorry for the mistake'));
      await app.press(find.textContaining(RegExp('^Add ₹')));
      expect(balanceOf(app.all, _harish, LedgerKind.wallet), 10000);
      final entry = app.all.all(Col.ledger).lastWhere((e) => e.userId == _harish);
      expect(entry.title, contains('Sorry for the mistake'));
    });

    testWidgets('a rider has deliveries and no wallet', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportPerson('usr_santhosh'));
      expect(app.shows('Trips'), isTrue);
      expect(app.shows('On time'), isTrue);
      expect(find.text('Add credit'), findsNothing);
      expect(find.text('Call Santhosh'), findsOne);
    });

    testWidgets('a deleted account leaves a calm page', (tester) async {
      final app = await _support(tester);
      await app.push(Paths.supportPerson(_harish));
      app.as(_harish, 'deleteAccount', {'password': demoPassword});
      await app.settle();
      expect(app.shows('Account not found'), isTrue);
      await app.press(find.text('All customers'));
      expect(app.path, Paths.supportPeople);
    });
  });

  group('my account', () {
    testWidgets('tells how the day went, live', (tester) async {
      final app = await _support(tester, path: Paths.supportAccount);
      SupportDay day() => supportDayOf(
        app.container.read(deskProvider),
        me: _farah,
        now: app.container.read(clockProvider)(),
      );
      expect(day().answered, 1);
      expect(day().firstReply, const Duration(minutes: 40));
      expect(app.shows('First\u00A0reply'), isTrue);
      expect(app.shows('40 min'), isTrue);
      app.write(_farah, app.wrongItem, 'I am sorry about that.');
      app.as(_farah, 'updateTicket', {
        'id': app.wrongItem.id,
        'status': 'resolved',
        'assignToMe': true,
      });
      await app.settle();
      expect((day().answered, day().solved), (2, 1));
      expect(app.shows('44 min'), isTrue);
    });

    testWidgets('leads to notifications, settings and my details', (tester) async {
      final app = await _support(tester, path: Paths.supportAccount);
      for (final (what, path) in [
        (row('Notifications'), Paths.notices),
        (row('Settings'), Paths.settings),
        (named(RegExp('^Farah Sheikh')), Paths.profile),
      ]) {
        await app.press(what);
        expect(app.path, path);
        app.router.pop();
        await app.settle();
      }
      await app.press(row('Help'));
      expect(row('Call pharmacy'), findsOne);
      expect(app.path, Paths.supportAccount);
    });

    for (final (how, taps) in [
      ('signing out', () => [row('Sign out')]),
      ('signing out in the settings', () => [row('Settings'), find.text('Sign out')]),
      ('stepping into another role', () => [named('Switch to Customer')]),
    ]) {
      testWidgets('$how sends what could still be undone', (tester) async {
        final app = await _support(tester);
        await tester.drag(find.byType(TicketCard).first, const Offset(-200, 0));
        await app.settle(400);
        await app.go(Paths.supportAccount);
        expect(app.wrongItem.status, TicketStatus.open);
        for (final what in taps()) {
          await app.reveal(what);
          await app.press(what);
        }
        await app.settle(2000);
        expect(app.container.read(roleProvider), isNot(Role.support));
        expect(app.wrongItem.status, TicketStatus.resolved);
        expect(app.shows('Undo'), isFalse);
      });
    }
  });
}
