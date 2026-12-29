// Conversations with the shop and support, and the notices that people get.

import '../enums.dart';
import '../json.dart';

/// One message in a [ChatThread]: words, a photo or both.
final class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    this.text = '',
    this.photo,
    this.productId,
    required this.at,
  });

  factory ChatMessage.fromJson(Json j) => ChatMessage(
    id: j.str('id'),
    senderId: j.str('senderId'),
    senderName: j.str('senderName'),
    senderRole: j.pick('senderRole', Role.values),
    text: j.str('text', or: ''),
    photo: j.strOrNull('photo'),
    productId: j.strOrNull('productId'),
    at: j.date('at'),
  );

  final String id;
  final String senderId;

  /// What they were called when they wrote it.
  final String senderName;
  final Role senderRole;
  final String text;

  /// Blob reference of a photo. Null without one.
  final String? photo;

  /// A product to show as a card. The words say what it is, for whoever cannot see products.
  final String? productId;
  final DateTime at;

  Json toJson() => {
    'id': id,
    'senderId': senderId,
    'senderName': senderName,
    'senderRole': senderRole.name,
    'text': text,
    if (photo != null) 'photo': photo,
    if (productId != null) 'productId': productId,
    'at': at.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(photo: () => null)`.
  ChatMessage copyWith({
    String? id,
    String? senderId,
    String? senderName,
    Role? senderRole,
    String? text,
    String? Function()? photo,
    String? Function()? productId,
    DateTime? at,
  }) => ChatMessage(
    id: id ?? this.id,
    senderId: senderId ?? this.senderId,
    senderName: senderName ?? this.senderName,
    senderRole: senderRole ?? this.senderRole,
    text: text ?? this.text,
    photo: photo == null ? this.photo : photo(),
    productId: productId == null ? this.productId : productId(),
    at: at ?? this.at,
  );
}

/// A conversation about an order, or a ticket: a question for support or for the pharmacist.
final class ChatThread implements Entity {
  const ChatThread({
    required this.id,
    required this.kind,
    required this.customerId,
    required this.customerName,
    required this.members,
    this.orderId,
    this.orderNumber,
    this.productId,
    this.reportedId,
    this.reportedIn,
    required this.subject,
    this.topic = '',
    this.status = TicketStatus.open,
    this.priority = TicketPriority.normal,
    this.agentId,
    this.agentName,
    this.messages = const [],
    this.readAt = const {},
    this.joinedAt = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory ChatThread.fromJson(Json j) => ChatThread(
    id: j.str('id'),
    kind: j.pick('kind', ThreadKind.values),
    customerId: j.str('customerId'),
    customerName: j.str('customerName'),
    members: j.strings('members'),
    orderId: j.strOrNull('orderId'),
    orderNumber: j.strOrNull('orderNumber'),
    productId: j.strOrNull('productId'),
    reportedId: j.strOrNull('reportedId'),
    reportedIn: j.strOrNull('reportedIn'),
    subject: j.str('subject'),
    topic: j.str('topic', or: ''),
    status: j.pick('status', TicketStatus.values, or: TicketStatus.open),
    priority: j.pick('priority', TicketPriority.values, or: TicketPriority.normal),
    agentId: j.strOrNull('agentId'),
    agentName: j.strOrNull('agentName'),
    messages: j.list('messages', ChatMessage.fromJson),
    readAt: j.intMap('readAt'),
    joinedAt: j.intMap('joinedAt'),
    createdAt: j.date('createdAt'),
    updatedAt: j.date('updatedAt'),
  );

  @override
  final String id;
  final ThreadKind kind;

  /// The customer of the order, or whoever opened the ticket. That can also be a rider or a
  /// shopkeeper.
  final String customerId;
  final String customerName;

  /// Ids of everyone who may read and write, besides the team. Support and admins see every
  /// conversation, shopkeepers those about orders and the questions for the pharmacist.
  final List<String> members;

  /// The order it is about, if there is one.
  final String? orderId;
  final String? orderNumber;

  /// The product that a question was asked about.
  final String? productId;

  /// The review or the message that a ticket reports. All other conversations have none.
  final String? reportedId;

  /// The conversation that the reported message is in. Null when it is a review.
  final String? reportedIn;
  final String subject;

  /// What kind of question it is, such as "Payment". `pharmacistTopic` sends a ticket to the shop
  /// instead of to support. Empty in the chat of an order.
  final String topic;

  /// Only for tickets, like [priority] and [agentId].
  final TicketStatus status;

  /// How urgent the team finds it. Whoever opened the ticket always sees [TicketPriority.normal].
  final TicketPriority priority;

  /// Who looks after the ticket. Null until somebody has taken it.
  final String? agentId;
  final String? agentName;

  /// Oldest first. The engine keeps the latest 300, or fewer when those would be longer than 50,000
  /// characters.
  final List<ChatMessage> messages;

  /// Last time each user opened the thread, as milliseconds since epoch.
  final Map<String, int> readAt;

  /// When somebody was let in later on, as milliseconds since epoch. They see what was said
  /// from then on. A customer may have talked to the shop about their medicines before that.
  final Map<String, int> joinedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  Json toJson() => {
    'id': id,
    'kind': kind.name,
    'customerId': customerId,
    'customerName': customerName,
    'members': members,
    if (orderId != null) 'orderId': orderId,
    if (orderNumber != null) 'orderNumber': orderNumber,
    if (productId != null) 'productId': productId,
    if (reportedId != null) 'reportedId': reportedId,
    if (reportedIn != null) 'reportedIn': reportedIn,
    'subject': subject,
    'topic': topic,
    'status': status.name,
    'priority': priority.name,
    if (agentId != null) 'agentId': agentId,
    if (agentName != null) 'agentName': agentName,
    'messages': [for (final e in messages) e.toJson()],
    'readAt': readAt,
    if (joinedAt.isNotEmpty) 'joinedAt': joinedAt,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(orderId: () => null)`.
  ChatThread copyWith({
    String? id,
    ThreadKind? kind,
    String? customerId,
    String? customerName,
    List<String>? members,
    String? Function()? orderId,
    String? Function()? orderNumber,
    String? Function()? productId,
    String? Function()? reportedId,
    String? Function()? reportedIn,
    String? subject,
    String? topic,
    TicketStatus? status,
    TicketPriority? priority,
    String? Function()? agentId,
    String? Function()? agentName,
    List<ChatMessage>? messages,
    Map<String, int>? readAt,
    Map<String, int>? joinedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => ChatThread(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    customerId: customerId ?? this.customerId,
    customerName: customerName ?? this.customerName,
    members: members ?? this.members,
    orderId: orderId == null ? this.orderId : orderId(),
    orderNumber: orderNumber == null ? this.orderNumber : orderNumber(),
    productId: productId == null ? this.productId : productId(),
    reportedId: reportedId == null ? this.reportedId : reportedId(),
    reportedIn: reportedIn == null ? this.reportedIn : reportedIn(),
    subject: subject ?? this.subject,
    topic: topic ?? this.topic,
    status: status ?? this.status,
    priority: priority ?? this.priority,
    agentId: agentId == null ? this.agentId : agentId(),
    agentName: agentName == null ? this.agentName : agentName(),
    messages: messages ?? this.messages,
    readAt: readAt ?? this.readAt,
    joinedAt: joinedAt ?? this.joinedAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// An entry in someone's notification list.
final class Notice implements Entity {
  const Notice({
    required this.id,
    required this.userId,
    required this.kind,
    required this.title,
    this.body = '',
    this.route = '',
    this.read = false,
    required this.at,
  });

  factory Notice.fromJson(Json j) => Notice(
    id: j.str('id'),
    userId: j.str('userId'),
    kind: j.pick('kind', NoticeKind.values),
    title: j.str('title'),
    body: j.str('body', or: ''),
    route: j.str('route', or: ''),
    read: j.flag('read', or: false),
    at: j.date('at'),
  );

  @override
  final String id;
  final String userId;
  final NoticeKind kind;
  final String title;
  final String body;

  /// In-app path to open on tap.
  final String route;
  final bool read;
  final DateTime at;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'kind': kind.name,
    'title': title,
    'body': body,
    'route': route,
    'read': read,
    'at': at.millisecondsSinceEpoch,
  };

  Notice copyWith({
    String? id,
    String? userId,
    NoticeKind? kind,
    String? title,
    String? body,
    String? route,
    bool? read,
    DateTime? at,
  }) => Notice(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    body: body ?? this.body,
    route: route ?? this.route,
    read: read ?? this.read,
    at: at ?? this.at,
  );
}
