import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/admin/admin_paths.dart';
import 'package:pharmacy/features/support/widgets/bubble.dart';
import 'package:pharmacy/features/support/widgets/ticket_card.dart';
import 'package:pharmacy/features/support/widgets/typing.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';

/// Pictures of every page of support and of the conversations of all roles, for looking at
/// them.
void main() {
  setUpAll(loadFonts);

  const farah = 'usr_farah';

  ChatThread orderChat(TestApp app) =>
      app.all.all(Col.threads).firstWhere((t) => t.kind == ThreadKind.order);

  ChatThread ticket(TestApp app, String subject) =>
      app.all.all(Col.threads).firstWhere((t) => t.subject == subject);

  ChatThread wrongItem(TestApp app) => ticket(app, 'Wrong item in my bag');

  Order latest(TestApp app, bool Function(Order) test) => app.all
      .all(Col.orders)
      .where(test)
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  Future<void> tap(TestApp app, Pattern label) async {
    await app.tester.tap(find.bySemanticsLabel(label).first);
    await app.settle();
  }

  Future<void> search(TestApp app, String words) async {
    await app.tester.enterText(find.byType(TextField), words);
    await app.settle();
  }

  /// Every page of support: its name, how to get there, and how many screens of it are worth
  /// a look.
  final pages = <String, (Future<void> Function(TestApp app), int)>{
    'inbox': ((app) => app.go(Paths.supportHome), 2),
    'inbox_waiting': ((app) => tap(app, 'Answered'), 1),
    'inbox_resolved': ((app) => tap(app, 'Solved'), 1),
    'inbox_found': ((app) => search(app, 'strip'), 1),
    'inbox_lost': ((app) => search(app, 'xyzzy'), 1),
    'ticket': ((app) => app.push(Paths.supportTicket(wrongItem(app).id)), 1),
    'ticket_long': (
      (app) => app.push(Paths.supportTicket(ticket(app, 'Credit not showing').id)),
      1,
    ),
    'ticket_solved': (
      (app) => app.push(Paths.supportTicket(ticket(app, 'One strip is missing').id)),
      1,
    ),
    'ticket_rider': (
      (app) async {
        await app.push(Paths.supportTicket(ticket(app, 'Gate closed on 80 Feet Road').id));
        await tap(app, RegExp('^Details'));
      },
      1,
    ),
    'ticket_details': (
      (app) async {
        await app.push(Paths.supportTicket(wrongItem(app).id));
        await tap(app, RegExp('^Details'));
      },
      2,
    ),
    'ticket_next': (
      (app) async {
        app.as(farah, 'sendMessage', {'id': wrongItem(app).id, 'text': 'I will refund the zinc.'});
        await app.push(Paths.supportTicket(wrongItem(app).id));
        await tap(app, 'Mark as solved');
      },
      1,
    ),
    'replies': (
      (app) async {
        await app.push(Paths.supportTicket(wrongItem(app).id));
        await tap(app, 'Saved replies');
      },
      1,
    ),
    'orders': ((app) => app.go(Paths.supportOrders), 3),
    'orders_done': (
      (app) async {
        await app.go(Paths.supportOrders);
        await tap(app, 'Delivered');
      },
      1,
    ),
    'orders_found': (
      (app) async {
        await app.go(Paths.supportOrders);
        await search(app, 'ananya');
      },
      1,
    ),
    'order_road': (
      (app) =>
          app.push(Paths.supportOrder(latest(app, (o) => o.status == OrderStatus.pickedUp).id)),
      3,
    ),
    'order_done': ((app) => app.push(Paths.supportOrder(wrongItem(app).orderId!)), 3),
    'order_sale': ((app) => app.push(Paths.supportOrder(latest(app, (o) => o.isCounter).id)), 1),
    'people': ((app) => app.go(Paths.supportPeople), 2),
    'person': ((app) => app.push(Paths.supportPerson('usr_ananya')), 4),
    'person_rider': ((app) => app.push(Paths.supportPerson('usr_faizan')), 1),
    'account': ((app) => app.go(Paths.supportAccount), 2),
  };

  Future<void> picture(
    WidgetTester tester,
    String name, {
    required String tail,
    bool dark = false,
    double text = 1,
    Size size = phone,
  }) async {
    final (open, screens) = pages[name]!;
    final app = await startApp(
      tester,
      role: Role.support,
      path: Paths.supportHome,
      dark: dark,
      text: text,
      size: size,
    );
    await open(app);
    await app.settle();
    await shot(tester, 'support_${name}_$tail');
    for (var i = 2; i <= screens; i++) {
      final step = size.height * 0.62;
      // The details of a ticket scroll above the conversation.
      final from = size.height * (name.startsWith('ticket') ? 0.5 : 0.72);
      await tester.dragFrom(Offset(size.width / 2, from), Offset(0, -step));
      await tester.pump(const Duration(milliseconds: 700));
      await shot(tester, 'support_${name}_${tail}_$i');
    }
  }

  for (final name in pages.keys) {
    testWidgets('light $name', (t) => picture(t, name, tail: 'light'));
    testWidgets('dark $name', (t) => picture(t, name, tail: 'dark', dark: true));
    testWidgets(
      'large $name',
      (t) => picture(t, name, tail: 'large', text: 2, size: const Size(320, 640)),
    );
    testWidgets(
      'tablet $name',
      (t) => picture(t, name, tail: 'tablet', size: const Size(834, 1112)),
    );
  }

  /// Pages in a state that the demo does not show by itself.
  const longName = 'Venkatanarasimharajuvaripeta Subramaniam Iyer';
  final states = <String, (void Function(Db db)?, Future<void> Function(TestApp app))>{
    'inbox_quiet': (
      (db) {
        for (final t in db.all(Col.threads).toList()) {
          db.remove(Col.threads, t.id);
        }
      },
      (app) => app.go(Paths.supportHome),
    ),
    'inbox_full': (
      null,
      (app) async {
        app.as('usr_lalitha', 'updateProfile', {'name': longName});
        final people = app.all.all(Col.users).where((u) => u.role == Role.customer).toList();
        for (var i = 0; i < 9 * people.length; i++) {
          app.as(people[i % people.length].id, 'openTicket', {
            'subject':
                'The bill has the wrong name and address on it, for the second time this week',
            'topic': 'Payment',
            'text': 'Please correct it, because my office only pays a bill with the full name.',
          });
        }
        final mine = app.all.all(Col.threads).where((t) => t.customerId == 'usr_lalitha');
        app.as(farah, 'updateTicket', {
          'id': mine.first.id,
          'priority': 'high',
          'assignToMe': true,
        });
      },
    ),
    'orders_none': (
      (db) {
        for (final o in db.all(Col.orders).toList()) {
          db.remove(Col.orders, o.id);
        }
      },
      (app) => app.go(Paths.supportOrders),
    ),
    'people_none': (
      (db) {
        for (final u in db.all(Col.users).toList()) {
          if (u.role == Role.customer || u.role == Role.rider) db.remove(Col.users, u.id);
        }
        for (final t in db.all(Col.threads).toList()) {
          db.remove(Col.threads, t.id);
        }
      },
      (app) => app.go(Paths.supportPeople),
    ),
    'person_rich': (
      null,
      (app) async {
        app.as('usr_lalitha', 'updateProfile', {'name': longName});
        for (var i = 0; i < 25; i++) {
          app.as(farah, 'creditWallet', {
            'userId': 'usr_lalitha',
            'amount': 500000,
            'reason': 'To pay for the orders of the whole house this year',
          });
        }
        await app.push(Paths.supportPerson('usr_lalitha'));
      },
    ),
    'account_first_day': (
      (db) {
        for (final t in db.all(Col.threads).toList()) {
          db.remove(Col.threads, t.id);
        }
      },
      (app) => app.go(Paths.supportAccount),
    ),
    'order_gone': (null, (app) => app.push(Paths.supportOrder('nope'))),
    'ticket_gone': (null, (app) => app.push(Paths.supportTicket('nope'))),
    'chat_first': (
      null,
      (app) async {
        final order = app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.accepted);
        await app.push(Paths.supportOrder(order.id));
        await app.tester.tap(find.bySemanticsLabel(RegExp('^Message ')).first);
        await app.settle();
      },
    ),
  };

  for (final MapEntry(key: name, value: (prepare, open)) in states.entries) {
    for (final (look, dark, text, size) in [
      ('light', false, 1.0, phone),
      ('dark', true, 1.0, phone),
      ('large', false, 2.0, const Size(320, 640)),
    ]) {
      testWidgets('$look $name', (tester) async {
        final app = await startApp(
          tester,
          role: Role.support,
          path: Paths.supportHome,
          dark: dark,
          text: text,
          size: size,
          prepare: prepare,
        );
        await open(app);
        await app.settle();
        await shot(tester, 'support_${name}_$look');
      });
    }
  }

  /// A question about a medicine: as the customer gets it back, as the shop answers it, and as
  /// support hands one over.
  for (final (look, dark, text, size) in [
    ('light', false, 1.0, phone),
    ('dark', true, 1.0, phone),
    ('large', false, 2.0, const Size(320, 640)),
    ('tablet', false, 1.0, const Size(834, 1112)),
  ]) {
    Future<TestApp> begin(WidgetTester tester, Role role, [void Function(Db db)? prepare]) =>
        startApp(
          tester,
          role: role,
          path: Paths.homeOf(role),
          dark: dark,
          text: text,
          size: size,
          prepare: prepare,
        );

    testWidgets('an answer of the pharmacist, $look', (tester) async {
      final app = await begin(tester, Role.customer, (db) {
        final closed = [DateTime(2026, 6, 18)];
        db.put(
          Col.settings,
          db.shop.copyWith(opensAt: 8 * 60, closesAt: 21 * 60, closedDates: closed),
        );
      });
      await app.push(Paths.chat(ticket(app, 'crocin').id));
      await shot(tester, 'support_pharmacist_answer_$look');
      app.as('usr_ananya', 'openTicket', {
        'subject': 'On an empty stomach',
        'text': 'I have a question about Paracetamol 650. Can I take it on an empty stomach?',
        'topic': pharmacistTopic,
        'productId': 'paracetamol-650',
      });
      app.router.pop();
      await app.settle();
      await app.push(Paths.chat(ticket(app, 'On an empty stomach').id));
      await shot(tester, 'support_pharmacist_closed_$look');
    });

    testWidgets('the shop answers with a product, $look', (tester) async {
      final app = await begin(tester, Role.shopkeeper);
      app.as('usr_harish', 'openTicket', {
        'subject': 'dolo',
        'text': 'Do you have dolo? My wife has a headache.',
        'topic': pharmacistTopic,
      });
      await app.push(Paths.chat(ticket(app, 'dolo').id));
      await shot(tester, 'support_pharmacist_question_$look');
      await tap(app, 'We have it');
      await tester.enterText(find.byType(TextField).last, 'paracetamol');
      await app.settle();
      await shot(tester, 'support_pharmacist_shelf_$look');
      await tester.tap(find.byType(PanelRow).hitTestable().first);
      await filmstrip(tester, 'support_strip_product_$look', const [
        0,
        120,
        240,
        360,
        480,
        620,
        760,
        1000,
      ], columns: 4);
      await app.settle();
      await shot(tester, 'support_pharmacist_shown_$look');
    });

    testWidgets('support hands a question over, $look', (tester) async {
      final app = await begin(tester, Role.support);
      await app.push(Paths.supportTicket(ticket(app, 'Credit not showing').id));
      await tap(app, RegExp('^Details'));
      final way = find.text('Send to pharmacist');
      Scrollable.ensureVisible(tester.element(way), alignment: 0.5).ignore();
      await app.settle(400);
      await shot(tester, 'support_hand_over_$look');
      await tester.tap(way);
      await app.settle();
      await shot(tester, 'support_handed_over_$look');
      await app.settle(6000);
      app.router.pop();
      await app.settle();
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -900));
      await app.settle();
      await shot(tester, 'support_inbox_pharmacist_$look');
    });
  }

  /// Something that does not belong there: how it is reported, what the owner gets to see of it,
  /// and what becomes of it for whoever reported it.
  for (final (look, dark, text, size) in [
    ('light', false, 1.0, phone),
    ('dark', true, 1.0, phone),
    ('large', false, 2.0, const Size(320, 640)),
    ('tablet', false, 1.0, const Size(834, 1112)),
  ]) {
    Future<TestApp> begin(WidgetTester tester, Role role) =>
        startApp(tester, role: role, path: Paths.homeOf(role), dark: dark, text: text, size: size);

    ChatThread report(TestApp app) => app.all.all(Col.threads).lastWhere((t) => t.isReport);

    /// Large letters leave little room for the conversation, so the message may be out of sight.
    Future<void> menu(TestApp app) async {
      final more = find.bySemanticsLabel('Copy or report').first;
      Scrollable.ensureVisible(app.tester.element(more), alignment: 0.5).ignore();
      await app.settle();
      await app.tester.tap(more);
      await app.settle();
    }

    testWidgets('a message is reported, $look', (tester) async {
      final app = await begin(tester, Role.customer);
      await app.push(Paths.chat(orderChat(app).id));
      await menu(app);
      await shot(tester, 'support_message_menu_$look');
      await tester.tap(find.text('Report'));
      await app.settle();
      await shot(tester, 'support_message_report_$look');
      await tester.ensureVisible(find.text('Private details'));
      await app.settle();
      await tester.tap(find.text('Private details'));
      await tester.ensureVisible(find.text('Send report'));
      await app.settle();
      await tester.tap(find.text('Send report'));
      await app.settle();
      await shot(tester, 'support_message_reported_$look');
      app.as(demoIds[Role.admin]!, 'sendMessage', {
        'id': report(app).id,
        'text': 'Thank you for telling us. I have talked to him.',
      });
      await app.settle(5000);
      await menu(app);
      await shot(tester, 'support_message_known_$look');
      await tester.tap(find.text('Reported'));
      await app.settle();
      await shot(tester, 'support_report_mine_$look');
    });

    testWidgets('the owner looks at a report, $look', (tester) async {
      final app = await begin(tester, Role.admin);
      final review = app.all.all(Col.reviews).firstWhere((r) => r.userId == 'usr_lalitha');
      final chat = orderChat(app);
      app
        ..as('usr_harish', 'report', {'id': review.id, 'reason': 'medicine'})
        ..as(chat.customerId, 'report', {
          'id': chat.messages.lastWhere((m) => m.senderRole == Role.rider).id,
          'threadId': chat.id,
          'reason': 'other',
          'text': 'He asks for my number, and I do not want to give it to him.',
        });
      await app.settle(6000);
      await shot(tester, 'support_report_overview_$look');
      await app.push(AdminPaths.tickets);
      await shot(tester, 'support_report_inbox_$look');
      await app.push(Paths.chat(report(app).id));
      await shot(tester, 'support_report_message_$look');
      app.router.pop();
      await app.settle();
      await app.push(
        Paths.chat(app.all.all(Col.threads).firstWhere((t) => t.reportedId == review.id).id),
      );
      await shot(tester, 'support_report_review_$look');
      app
        ..as(app.me.id, 'setReviewHidden', {'id': review.id, 'hidden': true})
        ..as(app.me.id, 'setUserStatus', {'id': review.userId, 'status': 'blocked'});
      await app.settle();
      await shot(tester, 'support_report_dealt_with_$look');
      app.as(app.me.id, 'setUserStatus', {'id': review.userId, 'status': 'active'});
      await tap(app, 'Close the details');
      await shot(tester, 'support_report_closed_$look');
      app.as(review.userId, 'deleteAccount', {'password': demoPassword});
      await app.settle();
      await tap(app, RegExp('^Details'));
      await shot(tester, 'support_report_gone_$look');
    });
  }

  /// The same order chat as every role sees it.
  for (final role in Role.values) {
    testWidgets('chat of ${role.name}', (tester) async {
      final dark = role.index.isEven;
      final app = await startApp(tester, role: role, path: Paths.homeOf(role), dark: dark);
      var id = orderChat(app).id;
      if (role == Role.rider) {
        final job = app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
        final asks = job.customer.id;
        id = asJson(app.as(asks, 'orderChat', {'id': job.id})).str('id');
        app.as(app.me.id, 'takeJob', {'id': job.id});
        app.as(app.me.id, 'pickUp', {
          'id': job.id,
          'code': app.all.get(Col.orders, job.id).pickupCode,
        });
        app.as(asks, 'sendMessage', {'id': id, 'text': 'The lift is out of order today.'});
        app.as(app.me.id, 'sendMessage', {'id': id, 'text': 'No problem, I take the stairs.'});
        app.as(asks, 'sendMessage', {'id': id, 'text': 'Thank you. Third floor, on the left.'});
        await app.settle(6000);
      }
      await app.push(Paths.chat(id));
      await shot(tester, 'support_chat_of_${role.name}');
    });
  }

  for (final role in [Role.customer, Role.shopkeeper]) {
    testWidgets('large chat of ${role.name}', (tester) async {
      final app = await startApp(
        tester,
        role: role,
        path: Paths.homeOf(role),
        size: const Size(320, 640),
        text: 2,
      );
      await app.push(Paths.chat(orderChat(app).id));
      await shot(tester, 'support_chat_of_${role.name}_large');
    });
  }

  for (final (tail, size, text) in [
    ('phone', phone, 1.0),
    ('small', const Size(320, 640), 1.0),
    ('large', const Size(320, 640), 2.0),
  ]) {
    testWidgets('writing with the keyboard open, $tail', (tester) async {
      final app = await startApp(
        tester,
        role: Role.support,
        path: Paths.supportHome,
        size: size,
        text: text,
      );
      await app.push(Paths.supportTicket(wrongItem(app).id));
      final keyboard = size.height * 0.4;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      tester.view.padding = const FakeViewPadding(top: 47);
      addTearDown(tester.view.resetViewInsets);
      await tester.showKeyboard(find.byType(TextField));
      await app.settle();
      await shot(tester, 'support_keyboard_$tail');
      await tester.enterText(
        find.byType(TextField),
        'I am sorry about the wrong item. Please do not open it. Could you send a photo of the '
        'pack, so that I can show it to the pharmacist?',
      );
      await app.settle();
      await shot(tester, 'support_keyboard_${tail}_typed');
    });
  }

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    const strip = [0, 48, 96, 144, 208, 288, 400, 560, 800, 1200];
    const lower = Rect.fromLTRB(0, 380, 390, 844);

    testWidgets('a photo and a message that got stuck, $look', (tester) async {
      final real = Photos.picker;
      addTearDown(() => Photos.picker = real);
      Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
      final app = await startApp(tester, role: Role.customer, path: Paths.customerHome, dark: dark);
      await app.push(Paths.chat(orderChat(app).id));
      await tap(app, 'Add photo');
      await tester.tap(find.text('Camera'));
      await develop(tester);
      await app.settle();
      await develop(tester);
      await app.settle();
      await shot(tester, 'support_chat_staged_$look');
      await tester.enterText(find.byType(TextField), 'This is the gate. Call 55501 12345.');
      await tester.pump();
      await tap(app, 'Send');
      await develop(tester);
      await app.settle();
      await shot(tester, 'support_chat_photo_$look');
      app.all.put(
        Col.threads,
        orderChat(app).copyWith(members: const ['usr_ravi'], customerId: 'usr_ravi'),
      );
      await tester.enterText(find.byType(TextField), 'Are you close?');
      await tester.pump();
      await tap(app, 'Send');
      await shot(tester, 'support_chat_failed_$look');
    });

    testWidgets('sending, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.supportHome, dark: dark);
      app.backend.lively = true;
      await app.push(Paths.supportTicket(wrongItem(app).id));
      await tester.enterText(find.byType(TextField), 'I am sorry about that. Which item was it?');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.bySemanticsLabel('Send'));
      await filmstrip(tester, 'support_strip_send_$look', strip, columns: 5, crop: lower);
      for (var i = 0; i < 80 && find.byType(TypingCapsule).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await shot(tester, 'support_chat_writing_$look');
      for (var i = 0; i < 600 && wrongItem(app).messages.length < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await filmstrip(tester, 'support_strip_answer_$look', strip, columns: 5, crop: lower);
      await shot(tester, 'support_chat_answered_$look');
    });

    testWidgets('the very first message, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.supportHome, dark: dark);
      await states['chat_first']!.$2(app);
      await tester.enterText(find.byType(TextField), 'Hello, your order is packed soon.');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.bySemanticsLabel('Send'));
      await filmstrip(tester, 'support_strip_first_$look', strip, columns: 5);
    });

    testWidgets('the read mark clicks shut, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.supportHome, dark: dark);
      await app.push(Paths.supportTicket(wrongItem(app).id));
      app.as(farah, 'sendMessage', {'id': wrongItem(app).id, 'text': 'One moment please.'});
      await app.settle();
      app.as('usr_harish', 'readThread', {'id': wrongItem(app).id});
      final mark = tester.getRect(find.byType(MessageBubble).last);
      await filmstrip(
        tester,
        'support_strip_seen_$look',
        strip,
        columns: 2,
        crop: Rect.fromLTRB(150, mark.bottom - 34, 390, mark.bottom + 6),
      );
    });

    testWidgets('pulling the details down, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.supportHome, dark: dark);
      await app.push(Paths.supportTicket(wrongItem(app).id));
      await tester.tap(find.bySemanticsLabel(RegExp('^Details')));
      await filmstrip(tester, 'support_strip_details_$look', const [
        0,
        48,
        96,
        144,
        208,
        288,
        400,
        560,
      ], columns: 4);
    });

    testWidgets('a complaint is dealt with, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.supportHome, dark: dark);
      const film = [16, 80, 160, 240, 320, 440, 600, 900];
      await app.push(Paths.supportTicket(wrongItem(app).id));
      await tap(app, RegExp('^Details'));
      await tester.tap(find.text('Zinc 20'));
      await filmstrip(tester, 'support_refund_open_film_$look', film, columns: 8);
      await tester.tap(find.text('Wrong item'));
      await app.settle();
      await shot(tester, 'support_refund_item_$look');
      await tester.tap(find.textContaining(RegExp('^Refund ₹')));
      await filmstrip(tester, 'support_refund_film_$look', [
        ...film,
        1200,
        1600,
        2000,
        2400,
      ], columns: 12);
      await app.settle(5000);
      await tester.tap(find.text('Send and solve'));
      await filmstrip(tester, 'support_solve_film_$look', film, columns: 8);
    });

    testWidgets('pushing cards, $look', (tester) async {
      final app = await startApp(tester, role: Role.support, path: Paths.supportHome, dark: dark);
      for (final (name, way) in [('take', 1.0), ('solve', -1.0)]) {
        final hand = await tester.startGesture(tester.getCenter(find.byType(TicketCard).first));
        for (final dx in [20, 20, 30, 40, 40, 30]) {
          await hand.moveBy(Offset(dx * way, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 160));
        await shot(tester, 'support_push_${name}_$look');
        await hand.up();
        await filmstrip(
          tester,
          'support_strip_${name}_$look',
          strip,
          columns: 5,
          crop: const Rect.fromLTRB(0, 200, 390, 844),
        );
        await app.settle(7000);
      }
    });
  }
}
