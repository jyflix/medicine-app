// Conversations: the chat of an order, questions to support or to the pharmacist, and reports about
// what somebody else wrote.

part of 'engine.dart';

/// Commands for talking to each other. Who may read a conversation is decided by [viewOf], like
/// everything else.
extension Talk on Engine {
  Map<String, _Command> get _talkCommands => {
    'orderChat': _Command(_everyone, _orderChat),
    'openTicket': _Command(const {Role.customer, Role.rider, Role.shopkeeper}, _openTicket),
    'sendMessage': _Command(_everyone, _sendMessage),
    'readThread': _Command(_everyone, _readThread),
    'report': _Command(_everyone, _report),
  };

  /// The conversation a request is about, if [me] may see it.
  ChatThread _thread(AppUser me, Json args) {
    final t = db.get(Col.threads, args.str('id'));
    if (viewOf((id: me.id, role: me.role), Col.threads, t) == null) {
      throw const AppFault.notFound();
    }
    return t;
  }

  /// The product that somebody asks about or wants to show.
  Product? _shown(AppUser me, Json args) {
    final id = args.strOrNull('productId');
    if (id == null) return null;
    final p = db.get(Col.products, id);
    if (viewOf((id: me.id, role: me.role), Col.products, p) == null) {
      throw const AppFault.notFound();
    }
    if (!p.active) {
      Engine._refuse('bad-input', 'Customers cannot see ${p.name}. Show it in the shop first.');
    }
    return p;
  }

  ChatMessage _message(AppUser from, Json args, {Product? product, int max = 1000}) {
    final typed = Engine._text(args, 'text', or: '', max: max, lines: true);
    // Riders, support and older apps have no picture of it, so the words have to name it.
    final text = typed.isEmpty && product != null ? product.name : typed;
    final photo = ShopWork._photoRef(args.strOrNull('photo'));
    if (text.isEmpty && photo == null) Engine._refuse('bad-input', 'Write a message first.');
    return ChatMessage(
      id: _newId('msg'),
      senderId: from.id,
      senderName: from.name,
      senderRole: from.role,
      text: text,
      photo: photo,
      productId: product?.id,
      at: now,
    );
  }

  /// Who shares an order's chat with the shop: the customer, and the rider while the
  /// delivery lasts. Afterwards people ask about their medicines there, which is not a
  /// rider's business.
  static List<String> _chatMembers(Order o) => [o.customer.id, if (o.status.isOpen) ?o.rider?.id];

  ChatThread? _chatOf(Order o) =>
      db.all(Col.threads).where((t) => t.kind == ThreadKind.order && t.orderId == o.id).firstOrNull;

  /// Lets the right people into an order's chat. Call it whenever a rider or status changes.
  void _refreshChat(Order o) {
    final chat = _chatOf(o);
    final members = _chatMembers(o);
    if (chat == null || chat.members.join(' ') == members.join(' ')) return;
    // Whoever has to leave must not keep a piece of the talk in their news.
    for (final id in chat.members.where((id) => !members.contains(id))) {
      _remove(Col.notices, Engine._onceId(chat.id, id));
    }
    _put(
      Col.threads,
      chat.copyWith(
        members: members,
        joinedAt: {
          for (final id in members)
            if (!chat.members.contains(id))
              id: now.millisecondsSinceEpoch
            else
              id: ?chat.joinedAt[id],
        },
      ),
    );
  }

  /// The chat of an order. It begins when somebody opens it for the first time.
  Object? _orderChat(AppUser me, Json args) {
    final o = _order(args);
    final isStaff = me.role != Role.customer && me.role != Role.rider;
    final mine = isStaff || o.customer.id == me.id || o.rider?.id == me.id;
    if (!mine || o.isCounter) throw const AppFault.notFound();
    if (me.role == Role.rider && !o.status.isOpen) {
      Engine._refuse('closed', 'This delivery is over, so its chat is closed.');
    }
    if (db.find(Col.users, o.customer.id) == null) {
      Engine._refuse(
        'no-account',
        o.customer.id.isEmpty
            ? '${o.customer.name} ordered by phone and has no account. Please call them.'
            : 'This customer has closed their account.',
      );
    }
    if (_chatOf(o) case final old?) {
      return viewOf((id: me.id, role: me.role), Col.threads, old)!.toJson();
    }
    return _put(
      Col.threads,
      ChatThread(
        id: _newId('thr'),
        kind: ThreadKind.order,
        customerId: o.customer.id,
        customerName: o.customer.name,
        members: _chatMembers(o),
        orderId: o.id,
        orderNumber: o.number,
        subject: 'Order ${o.number}',
        createdAt: now,
        updatedAt: now,
      ),
    ).toJson();
  }

  Object? _openTicket(AppUser me, Json args) {
    final orderId = args.strOrNull('orderId');
    final order = orderId == null ? null : db.get(Col.orders, orderId);
    if (order != null && viewOf((id: me.id, role: me.role), Col.orders, order) == null) {
      throw const AppFault.notFound();
    }
    final unsolved = db
        .all(Col.threads)
        .where(
          (t) =>
              t.kind == ThreadKind.support &&
              !t.isReport &&
              t.customerId == me.id &&
              t.status != TicketStatus.resolved,
        );
    if (unsolved.length >= 10) {
      Engine._refuse('too-many', 'You already have 10 open requests. Please reply in one of them.');
    }
    final thread = _put(
      Col.threads,
      ChatThread(
        id: _newId('thr'),
        kind: ThreadKind.support,
        customerId: me.id,
        customerName: me.name,
        members: [me.id],
        orderId: order?.id,
        orderNumber: order?.number,
        productId: _shown(me, args)?.id,
        subject: Engine._text(args, 'subject', max: 80, need: 'What is it about?'),
        topic: Engine._text(args, 'topic', or: '', max: 40),
        // In front of somebody's own words the app writes what they ticked, which can be a whole bag.
        messages: [_message(me, args, max: 10000)],
        readAt: {me.id: now.millisecondsSinceEpoch},
        createdAt: now,
        updatedAt: now,
      ),
    );
    _callTeam(thread, me);
    return thread.toJson();
  }

  /// Tells the admins about a review or a message that does not belong here. They get a ticket for
  /// it, so they can ask back and say what they did.
  Object? _report(AppUser me, Json args) {
    final id = args.str('id');
    final reports = [
      for (final t in db.all(Col.threads))
        if (t.isReport && t.customerId == me.id) t,
    ];
    if (reports.any((t) => t.reportedId == id)) {
      Engine._refuse('done', 'You already reported this.');
    }
    if (reports.where((t) => t.status != TicketStatus.resolved).length >= 10) {
      Engine._refuse(
        'too-many',
        'You already reported 10 things. Please wait until the pharmacy has looked at them.',
      );
    }

    final Actor who = (id: me.id, role: me.role);
    final chatId = args.strOrNull('threadId');
    final String writer, what;
    if (chatId == null) {
      final review = db.get(Col.reviews, id);
      if (viewOf(who, Col.reviews, review) == null) throw const AppFault.notFound();
      _put(Col.reviews, review.copyWith(reportedBy: [...review.reportedBy, me.id]));
      writer = review.userId;
      what = 'Reported review: ${_product(review.productId)?.name ?? 'a product'}';
    } else {
      final chat = db.get(Col.threads, chatId);
      final seen = viewOf(who, Col.threads, chat) as ChatThread?;
      final message = seen?.messages.where((m) => m.id == id).firstOrNull;
      if (message == null) throw const AppFault.notFound();
      // One that rested for months is not on the admins' phones any more. A copy counts as a
      // change, which sends it there.
      _put(Col.threads, chat.copyWith());
      writer = message.senderId;
      what = ['Reported message', if (chat.orderNumber case final n?) 'order $n'].join(': ');
    }
    if (writer == me.id) {
      Engine._refuse('bad-input', 'You can only report what somebody else wrote.');
    }

    final reason = args.pick('reason', ReportReason.values);
    final isOther = reason == ReportReason.other;
    final words = Engine._text(
      args,
      'text',
      or: '',
      need: isOther ? 'Say in a few words what is wrong with it.' : null,
      lines: true,
    );
    final report = _put(
      Col.threads,
      ChatThread(
        id: _newId('thr'),
        kind: ThreadKind.support,
        customerId: me.id,
        customerName: me.name,
        members: [me.id],
        reportedId: id,
        reportedIn: chatId,
        subject: what,
        topic: 'Report',
        messages: [
          _message(me, {
            'text': [if (!isOther) reason.label, if (words.isNotEmpty) words].join('\n'),
          }),
        ],
        readAt: {me.id: now.millisecondsSinceEpoch},
        createdAt: now,
        updatedAt: now,
      ),
    );
    _callTeam(report, me);
    return null;
  }

  /// Tells everybody who could answer [t] that it waits for one of them.
  void _callTeam(ChatThread t, AppUser me) {
    final what = t.isForPharmacist ? 'Question' : 'New ticket';
    for (final u in _answering(t)) {
      if (u.id == me.id) continue;
      final title = t.isReport ? t.subject : '$what: ${t.subject}';
      _notifyChat(u, t, title, 'From ${t.customerName}.');
    }
  }

  /// The people who should answer: a ticket's agent, or the whole team when it has none or
  /// that agent has left. In a small shop nobody may have the role, so the admins step in.
  Iterable<AppUser> _answering(ChatThread t) {
    final agent = db.find(Col.users, t.agentId);
    if (agent != null && agent.isActive) return [agent];
    if (t.isReport) return _activeUsers(Role.admin);
    final isForShop = t.kind == ThreadKind.order || t.isForPharmacist;
    final team = _activeUsers(isForShop ? Role.shopkeeper : Role.support);
    return team.isEmpty ? _activeUsers(Role.admin) : team;
  }

  /// Tells [to] that something happened in [t]. There is one notice for each conversation, or a
  /// long talk would bury all their other news. Support staff open it in their ticket desk, unless
  /// it is their own report, and everyone else in the chat.
  void _notifyChat(AppUser to, ChatThread t, String title, String body) => _notify(
    to.id,
    NoticeKind.chat,
    title,
    body: body,
    route: to.role == Role.support && to.id != t.customerId
        ? Paths.supportTicket(t.id)
        : Paths.chat(t.id),
    instead: t.id,
  );

  Object? _sendMessage(AppUser me, Json args) {
    final t = _thread(me, args);
    final message = _message(me, args, product: _shown(me, args));
    final isTicket = t.kind == ThreadKind.support;
    final helping = isTicket && me.id != t.customerId;
    // What support adds to a question for the pharmacist is not the answer yet.
    final answers = helping && !(me.role == Role.support && t.isForPharmacist);
    // Whoever answers takes the ticket, unless a colleague who still works here has it.
    final takes = answers && !(db.find(Col.users, t.agentId)?.isActive ?? false);
    final next = _put(
      Col.threads,
      t.copyWith(
        messages: _latest([...t.messages, message]),
        readAt: {...t.readAt, me.id: now.millisecondsSinceEpoch},
        // A last word from the helper leaves a solved ticket solved. A reply reopens it.
        status: !isTicket || (helping && (!answers || t.status == TicketStatus.resolved))
            ? null
            : helping
            ? TicketStatus.waiting
            : TicketStatus.open,
        agentId: takes ? () => me.id : null,
        agentName: takes ? () => me.name : null,
        updatedAt: now,
      ),
    );
    if (!t.members.contains(me.id) && (!isTicket || answers)) _markAnswered(t);
    final to = {
      for (final id in t.members) ?db.find(Col.users, id),
      if (isTicket ? !helping : me.role != Role.shopkeeper) ..._answering(next),
    }..removeWhere((u) => u.id == me.id);
    for (final u in to) {
      _notifyChat(u, next, me.name, _preview(message));
    }
    return null;
  }

  /// The part of a long chat that is kept. Everybody in it gets all of it with every message,
  /// so it has to stay small.
  static List<ChatMessage> _latest(List<ChatMessage> all) {
    var from = all.length - 1;
    var length = all[from].text.length;
    while (from > 0 && all.length - from < 300) {
      length += all[from - 1].text.length;
      if (length > 50000) break;
      from--;
    }
    return all.sublist(from);
  }

  /// [m] as one short line, for a notice.
  static String _preview(ChatMessage m) {
    final text = m.text.replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return 'Sent a photo';
    // Counted in whole characters: half an emoji cannot be drawn.
    final runes = text.runes;
    return runes.length > 120 ? '${String.fromCharCodes(runes.take(117))}…' : text;
  }

  Object? _readThread(AppUser me, Json args) {
    final t = _thread(me, args);
    if (t.unreadFor(me.id) > 0) {
      _put(Col.threads, t.copyWith(readAt: {...t.readAt, me.id: now.millisecondsSinceEpoch}));
    }
    // Opening the chat also clears its notification.
    _markSeen(db.find(Col.notices, Engine._onceId(t.id, me.id)));
    return null;
  }

  /// An answer takes a chat off the list of every colleague who could have given it.
  void _markAnswered(ChatThread t) {
    for (final u in db.all(Col.users)) {
      if (u.role == Role.customer || t.members.contains(u.id)) continue;
      _markSeen(db.find(Col.notices, Engine._onceId(t.id, u.id)));
    }
  }

  /// Marks the notices that lead to the record [id] as read for the people [whose] picks. Work
  /// that somebody did must not stay on the list of all their colleagues.
  void _markRead(String id, bool Function(String userId) whose) => db
      .all(Col.notices)
      .where((n) => n.route.endsWith('/$id') && whose(n.userId))
      .toList()
      .forEach(_markSeen);

  void _markSeen(Notice? n) {
    if (n != null && !n.read) _put(Col.notices, n.copyWith(read: true));
  }
}
