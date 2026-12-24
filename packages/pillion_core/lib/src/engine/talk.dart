part of 'engine.dart';

extension Talk on Engine {
  Map<String, _Command> get _talkCommands => {
    'orderChat': _Command(const {Role.customer, Role.shopkeeper, Role.rider}, _orderChat),
    'openTicket': _Command(const {Role.customer, Role.rider, Role.shopkeeper}, _openTicket),
    'sendMessage': _Command(_everyone, _sendMessage),
    'readThread': _Command(_everyone, _readThread),
  };

  ChatThread _thread(AppUser me, Json args) {
    final t = db.get(Col.threads, args.str('id'));
    if (viewOf((id: me.id, role: me.role), Col.threads, t) == null) {
      throw const AppFault.notFound();
    }
    return t;
  }

  ChatMessage _message(AppUser from, Json args) {
    final text = Engine._text(args, 'text', or: '', max: 1000);
    final photo = args.strOrNull('photo');
    if (text.isEmpty && photo == null) Engine._refuse('bad-input', 'Write a message first.');
    if ((photo?.length ?? 0) > 100) Engine._refuse('bad-input', 'Upload the photo again.');
    return ChatMessage(
      id: _newId('msg'),
      senderId: from.id,
      senderName: from.name,
      senderRole: from.role,
      text: text,
      photo: photo,
      at: now,
    );
  }

  Object? _orderChat(AppUser me, Json args) {
    final o = _order(args);
    final mine = me.role == Role.shopkeeper || o.customer.id == me.id || o.rider?.id == me.id;
    if (!mine || o.isCounter) throw const AppFault.notFound();
    final old = db
        .all(Col.threads)
        .where((t) => t.kind == ThreadKind.order && t.orderId == o.id)
        .firstOrNull;
    if (old != null) return old.toJson();
    return _put(
      Col.threads,
      ChatThread(
        id: _newId('thr'),
        kind: ThreadKind.order,
        customerId: o.customer.id,
        customerName: o.customer.name,
        members: [o.customer.id, ?o.rider?.id],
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
        subject: Engine._text(args, 'subject', max: 80, need: 'What is it about?'),
        topic: Engine._text(args, 'topic', or: '', max: 40),
        messages: [_message(me, args)],
        readAt: {me.id: now.millisecondsSinceEpoch},
        createdAt: now,
        updatedAt: now,
      ),
    );
    _notifyRole(
      Role.support,
      NoticeKind.chat,
      'New ticket: ${thread.subject}',
      body: 'From ${me.name}.',
      route: Paths.supportTicket(thread.id),
    );
    return thread.toJson();
  }

  Object? _sendMessage(AppUser me, Json args) {
    final t = _thread(me, args);
    final message = _message(me, args);
    final helping = t.kind == ThreadKind.support && me.id != t.customerId;
    // Long chats keep their most recent part so every update stays small.
    final all = [...t.messages, message];
    final kept = all.length > 300 ? all.sublist(all.length - 300) : all;
    _put(
      Col.threads,
      t.copyWith(
        messages: kept,
        readAt: {...t.readAt, me.id: now.millisecondsSinceEpoch},
        status: t.kind == ThreadKind.order
            ? null
            : helping
            ? TicketStatus.waiting
            : TicketStatus.open,
        agentId: helping && t.agentId == null ? () => me.id : null,
        agentName: helping && t.agentId == null ? () => me.name : null,
        updatedAt: now,
      ),
    );
    final preview = message.text.isEmpty ? 'Sent a photo' : message.text;
    final to = {
      ...t.members,
      if (t.kind == ThreadKind.support && !helping) ?t.agentId,
      if (t.kind == ThreadKind.order && me.role != Role.shopkeeper)
        for (final u in _activeUsers(Role.shopkeeper)) u.id,
    }..remove(me.id);
    for (final id in to) {
      final helper = db.find(Col.users, id)?.role == Role.support;
      _notify(
        id,
        NoticeKind.chat,
        me.name,
        body: preview.length > 120 ? '${preview.substring(0, 117)}…' : preview,
        route: helper ? Paths.supportTicket(t.id) : Paths.chat(t.id),
      );
    }
    return null;
  }

  Object? _readThread(AppUser me, Json args) {
    final t = _thread(me, args);
    if (t.unreadFor(me.id) > 0) {
      _put(Col.threads, t.copyWith(readAt: {...t.readAt, me.id: now.millisecondsSinceEpoch}));
    }
    // Opening the chat also clears its notifications.
    for (final n in db.all(Col.notices).toList()) {
      if (n.userId == me.id && !n.read && n.route.endsWith(t.id)) {
        _put(Col.notices, n.copyWith(read: true));
      }
    }
    return null;
  }
}
