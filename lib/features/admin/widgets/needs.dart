import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../staff/desk.dart';
import '../../staff/figures.dart';
import '../../staff/order_steps.dart' show answerWithin, customerOf, firstNameOf, riderWithin;
import '../../staff/quiet.dart';
import '../../staff/words.dart';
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
    required this.note,
    required this.brief,
    required this.path,
  });

  /// The record it is about.
  final String id;
  final NeedKind kind;
  final String title;
  final String note;

  /// Who and since when, in as few words as possible.
  final String brief;

  /// Where it can be dealt with.
  final String path;

  /// One order can be late and badly rated, so its record alone is not enough.
  String get key => '${kind.name} $id';
}

/// A packed order for a later slot needs a rider this long before the slot begins.
const _aheadOfSlot = Duration(minutes: 30);

/// How long a low rating stays on the list when nobody looks at it.
const _ratingDays = 7;

/// Everything that waits for a person, the most pressing first and the longest wait on top.
/// Low ratings come at the end, the latest first. [seen] are the orders whose low rating has
/// been looked at, [aside] the people whose approval can wait.
List<Need> needsAt(
  DateTime now, {
  required Iterable<Order> orders,
  required Iterable<ChatThread> threads,
  required Iterable<AppUser> people,
  Set<String> seen = const {},
  Set<String> aside = const {},
}) {
  final open = [...orders.where((o) => o.status.isOpen)]
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final late = open.where((o) => o.lateBy(now)).toList()
    ..sort((a, b) => a.slot!.end.compareTo(b.slot!.end));
  final tickets = [
    for (final t in threads)
      if (t.kind == ThreadKind.support && t.status == TicketStatus.open) t,
  ]..sort(mostPressing);
  final asking =
      people.where((u) => u.status == UserStatus.pending && !aside.contains(u.id)).toList()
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
        title: '${o.number} is ${spanLabel(now.difference(o.slot!.end))} late',
        note: '${o.customer.name}, ${whereabouts(o)}',
        brief: '${customerOf(o)}, ${whereabouts(o)}',
        path: Paths.adminOrder(o.id),
      ),
    for (final o in open)
      if (!late.contains(o))
        if (_waiting(o, now) case (final title, final wait))
          Need(
            id: o.id,
            kind: NeedKind.waiting,
            title: title,
            note: '${o.customer.name}, waiting for ${spanLabel(wait)}',
            brief: '${customerOf(o)}, ${spanLabel(wait)}',
            path: Paths.adminOrder(o.id),
          ),
    for (final t in tickets)
      if (now.difference(t.waitingSince ?? t.updatedAt) case final wait)
        Need(
          id: t.id,
          kind: NeedKind.ticket,
          title: t.subject,
          note:
              '${t.priority == TicketPriority.high ? 'Urgent. ' : ''}${t.customerName}, '
              'waiting for ${spanLabel(wait)}',
          brief: '${firstNameOf(t.customerName)}, ${spanLabel(wait)}',
          path: Paths.chat(t.id),
        ),
    for (final u in asking)
      Need(
        id: u.id,
        kind: NeedKind.approval,
        title: '${u.name} wants to join',
        note: '${u.role.label}, ${midSentence(agoLabel(u.createdAt, now))}',
        brief: '${u.role.label}, ${midSentence(agoLabel(u.createdAt, now))}',
        path: Paths.adminPerson(u.id),
      ),
    for (final (:order, :rating) in unhappy)
      Need(
        id: order.id,
        kind: NeedKind.rating,
        title: _verdict(order, rating),
        note: rating.comment.isEmpty
            ? '${order.customer.name}, ${midSentence(agoLabel(rating.at, now))}'
            : '${order.customer.name}: ${rating.comment}',
        brief: rating.comment.isEmpty ? customerOf(order) : rating.comment,
        path: Paths.adminOrder(order.id),
      ),
  ];
}

/// What an order waits for and for how long, once that is too long.
(String, Duration)? _waiting(Order o, DateTime now) {
  final waited = now.difference(o.timeOf(o.status) ?? o.createdAt);
  final soon = !o.isScheduled || !now.isBefore(o.slot!.start.subtract(_aheadOfSlot));
  return switch (o.status) {
    OrderStatus.placed when waited >= answerWithin => ('${o.number} is not accepted yet', waited),
    OrderStatus.packed when o.rider == null && soon && waited >= riderWithin => (
      '${o.number} has no rider yet',
      waited,
    ),
    _ => null,
  };
}

String _verdict(Order order, OrderRating rating) => rating.shopStars <= rating.riderStars
    ? '${count(rating.shopStars, 'star')} for ${order.number}'
    : '${count(rating.riderStars, 'star')} for the rider of ${order.number}';

/// See [needsAt]. The key is the time, to the minute.
final needsProvider = Provider.autoDispose.family<List<Need>, DateTime>(
  (ref, now) => needsAt(
    now,
    orders: ref.watch(quietOrdersProvider),
    // A ticket leaves the list the moment it is solved, and comes back with "Undo".
    threads: ref.watch(deskProvider),
    people: ref.watch(quietPeopleProvider),
    seen: ref.watch(seenRatingsProvider),
    aside: ref.watch(setAsideProvider),
  ),
);
