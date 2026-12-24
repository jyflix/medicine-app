import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/state/reads.dart';
import '../../../core/state/store.dart';
import 'figures.dart';
import 'words.dart';

enum NeedKind { late, waiting, ticket, approval, rating }

/// Something that somebody has to look at.
@immutable
final class Need {
  const Need({
    required this.id,
    required this.kind,
    required this.title,
    required this.note,
    required this.path,
  });

  /// The record it is about.
  final String id;
  final NeedKind kind;
  final String title;
  final String note;

  /// Where it can be dealt with.
  final String path;
}

/// How long the pharmacy may take to accept an order, and how long a packed one may wait for
/// a rider. The shop is reminded after the same times.
const _acceptWithin = Duration(minutes: 5), _riderWithin = Duration(minutes: 10);

/// A packed order for a later slot needs a rider this long before the slot begins.
const _aheadOfSlot = Duration(minutes: 30);

/// How long a low rating stays on the list when nobody looks at it.
const _ratingDays = 7;

/// Everything that waits for a person, the most pressing first and the longest wait on top.
/// [seen] are the orders whose low rating has been looked at.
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
  final tickets =
      threads.where((t) => t.kind == ThreadKind.support && t.status == TicketStatus.open).toList()
        ..sort((a, b) {
          final pressing = _pressing(b) - _pressing(a);
          return pressing != 0 ? pressing : a.updatedAt.compareTo(b.updatedAt);
        });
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
        title: '${o.number} is ${spanLabel(now.difference(o.slot!.end))} late',
        note: '${o.customer.name}, ${whereabouts(o)}',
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
            path: Paths.adminOrder(o.id),
          ),
    for (final t in tickets)
      Need(
        id: t.id,
        kind: NeedKind.ticket,
        title: t.subject,
        note:
            '${_pressing(t) > 0 ? 'Urgent. ' : ''}${t.customerName}, '
            '${agoInside(t.updatedAt, now)}',
        path: Paths.chat(t.id),
      ),
    for (final u in asking)
      Need(
        id: u.id,
        kind: NeedKind.approval,
        title: '${u.name} wants to join',
        note: '${u.role.label}, ${agoInside(u.createdAt, now)}',
        path: Paths.adminPerson(u.id),
      ),
    for (final (:order, :rating) in unhappy)
      Need(
        id: order.id,
        kind: NeedKind.rating,
        title: _verdict(order, rating),
        note: rating.comment.isEmpty
            ? '${order.customer.name}, ${agoInside(rating.at, now)}'
            : '${order.customer.name}: ${rating.comment}',
        path: Paths.adminOrder(order.id),
      ),
  ];
}

int _pressing(ChatThread t) => t.priority == TicketPriority.high ? 1 : 0;

/// What an order waits for and for how long, once that is too long.
(String, Duration)? _waiting(Order o, DateTime now) {
  final waited = now.difference(o.timeOf(o.status) ?? o.createdAt);
  final soon = !o.isScheduled || !now.isBefore(o.slot!.start.subtract(_aheadOfSlot));
  return switch (o.status) {
    OrderStatus.placed when waited >= _acceptWithin => ('${o.number} is not accepted yet', waited),
    OrderStatus.packed when o.rider == null && soon && waited >= _riderWithin => (
      '${o.number} has no rider yet',
      waited,
    ),
    _ => null,
  };
}

String _verdict(Order order, OrderRating rating) => rating.shopStars <= rating.riderStars
    ? '${count(rating.shopStars, 'star')} for ${order.number}'
    : '${count(rating.riderStars, 'star')} for the rider of ${order.number}';

/// Orders whose low rating has been opened. That is all there is to do about one, so it
/// leaves the list for good.
final seenRatingsProvider = NotifierProvider<SeenRatings, Set<String>>(SeenRatings.new);

final class SeenRatings extends Notifier<Set<String>> {
  static const _key = 'admin.seen-ratings';

  @override
  Set<String> build() => {...?ref.watch(storeProvider).read(_key)?.split(' ')};

  void add(String orderId) {
    if (state.contains(orderId)) return;
    // Older ones have long left the list by themselves.
    final all = [...state, orderId];
    state = {...all.skip(all.length > 60 ? all.length - 60 : 0)};
    ref.read(storeProvider).write(_key, state.join(' '));
  }
}

/// See [needsAt]. The key is the time, to the minute.
final needsProvider = Provider.autoDispose.family<List<Need>, DateTime>(
  (ref, now) => needsAt(
    now,
    orders: ref.watch(ordersProvider),
    threads: ref.watch(threadsProvider),
    people: ref.rows(Col.users),
    seen: ref.watch(seenRatingsProvider),
  ),
);
