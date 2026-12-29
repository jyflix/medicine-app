import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../staff/desk.dart';
import '../../staff/figures.dart';
import '../../staff/order_steps.dart' show firstNameOf;
import '../../staff/quiet.dart';
import 'remembered.dart';

/// Why something needs a person, the most pressing reason first: an order is past its promised
/// time, an order waits too long for a yes or for a rider, a question has no answer, somebody
/// wants to join, or a rating is low.
enum NeedKind { late, waiting, ticket, approval, rating }

/// Something that somebody has to look at.
@immutable
final class Need {
  const Need({
    required this.id,
    required this.kind,
    required this.title,
    required this.who,
    required this.waits,
    this.urgent = false,
    required this.path,
  });

  /// The record it is about.
  final String id;
  final NeedKind kind;
  final String title;

  /// Whom it is about. The page behind it says so, and screen readers do straight away.
  final String who;

  /// For how long it has been like this.
  final Duration waits;

  /// Cannot wait: somebody is without what they were promised, or said that it is urgent.
  final bool urgent;

  /// Where it can be dealt with.
  final String path;

  /// One order can be late and badly rated, so its record alone is not enough.
  String get key => '${kind.name} $id';

  /// "48 min", "3 h", "2 days": short enough for the end of a row.
  String get since => waits.inHours < 1 || waits.inHours >= 24
      ? spanLabel(waits.inMinutes < 1 ? const Duration(minutes: 1) : waits)
      : '${waits.inHours} h';
}

/// A packed order for a later slot needs a rider this long before the slot begins.
const _aheadOfSlot = Duration(minutes: 30);

/// How long a low rating stays on the list when nobody looks at it.
const _ratingDays = 7;

/// Everything that waits for a person, the most pressing first and the longest wait on top.
/// Low ratings come at the end, the latest first. [seen] are the orders whose low rating has
/// been looked at.
List<Need> needsAt(
  DateTime now, {
  required Iterable<Order> orders,
  required Iterable<ChatThread> threads,
  required Iterable<AppUser> people,
  Set<String> seen = const {},
}) {
  final open = [...orders.where((o) => o.status.isOpen)]
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final late = open.where((o) => o.lateBy(now)).toList()
    ..sort((a, b) => a.slot!.end.compareTo(b.slot!.end));
  final tickets = [
    for (final t in threads)
      if (t.kind == ThreadKind.support && t.status == TicketStatus.open) t,
  ]..sort(mostPressing);
  final asking = people.where((u) => u.status == UserStatus.pending).toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final since = DateTime(now.year, now.month, now.day - _ratingDays);
  final unhappy = [
    for (final o in orders)
      if (o.rating case final rating? when rating.at.isAfter(since) && !seen.contains(o.id))
        if (rating.shopStars <= 2 || rating.riderStars <= 2) (order: o, rating: rating),
  ]..sort((a, b) => b.rating.at.compareTo(a.rating.at));

  return [
    for (final o in late)
      Need(
        id: o.id,
        kind: NeedKind.late,
        title: '${o.number} is late',
        who: o.customer.name,
        waits: now.difference(o.slot!.end),
        urgent: true,
        path: Paths.adminOrder(o.id),
      ),
    for (final o in open)
      if (!late.contains(o))
        if (_waiting(o, now) case (final title, final waits))
          Need(
            id: o.id,
            kind: NeedKind.waiting,
            title: title,
            who: o.customer.name,
            waits: waits,
            path: Paths.adminOrder(o.id),
          ),
    for (final t in tickets)
      Need(
        id: t.id,
        kind: NeedKind.ticket,
        title: t.subject,
        who: t.customerName,
        waits: now.difference(t.waitingSince ?? t.updatedAt),
        urgent: t.priority == TicketPriority.high,
        path: Paths.chat(t.id),
      ),
    for (final u in asking)
      Need(
        id: u.id,
        kind: NeedKind.approval,
        title: 'Approve ${u.name}',
        who: u.role.label,
        waits: now.difference(u.createdAt),
        path: Paths.adminPerson(u.id),
      ),
    for (final (:order, :rating) in unhappy)
      Need(
        id: order.id,
        kind: NeedKind.rating,
        title: _verdict(order, rating),
        who: order.customer.name,
        waits: now.difference(rating.at),
        path: Paths.adminOrder(order.id),
      ),
  ];
}

/// What an order waits for and for how long, once that is too long.
(String, Duration)? _waiting(Order o, DateTime now) {
  final waited = now.difference(o.timeOf(o.status) ?? o.createdAt);
  final soon = !o.isScheduled || !now.isBefore(o.slot!.start.subtract(_aheadOfSlot));
  return switch (o.status) {
    OrderStatus.placed when waited >= answerWithin => ('${o.number} not accepted', waited),
    OrderStatus.packed when o.rider == null && soon && waited >= riderWithin => (
      '${o.number} needs a rider',
      waited,
    ),
    _ => null,
  };
}

String _verdict(Order order, OrderRating rating) => rating.shopStars <= rating.riderStars
    ? '${count(rating.shopStars, 'star')} for ${order.number}'
    : '${count(rating.riderStars, 'star')} for ${firstNameOf(order.rider?.name ?? '', unknown: 'the rider')}';

/// See [needsAt]. The key is the time, to the minute.
final needsProvider = Provider.autoDispose.family<List<Need>, DateTime>(
  (ref, now) => needsAt(
    now,
    orders: ref.watch(quietOrdersProvider),
    // A ticket leaves the list the moment it is solved, and comes back with "Undo".
    threads: ref.watch(deskProvider),
    people: ref.watch(quietPeopleProvider),
    seen: ref.watch(seenRatingsProvider),
  ),
);
