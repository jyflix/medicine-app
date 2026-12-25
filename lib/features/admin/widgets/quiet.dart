import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/state/reads.dart';

/// The orders and the people of the pharmacy, for everything that counts or lists them.
///
/// A rider on the road tells where they are about once a second, and every time that makes a
/// new record of the rider and of the order. Adding up a hundred days of sales just as often
/// would make the map stutter, so these lists pass on everything but that.

/// Newest first, like [ordersProvider].
final quietOrdersProvider = NotifierProvider<QuietOrders, List<Order>>(QuietOrders.new);

final class QuietOrders extends _Quiet<Order> {
  @override
  List<Order> build() => ref.watch(ordersProvider);

  @override
  Order parked(Order o) => o.copyWith(riderAt: () => null, riderHeading: 0, eta: () => null);
}

/// Everybody with an account, in no particular order.
final quietPeopleProvider = NotifierProvider<QuietPeople, List<AppUser>>(QuietPeople.new);

final class QuietPeople extends _Quiet<AppUser> {
  @override
  List<AppUser> build() => ref.rows(Col.users);

  @override
  AppUser parked(AppUser u) =>
      u.copyWith(rider: () => u.rider?.copyWith(at: () => null, heading: 0));
}

abstract base class _Quiet<T extends Entity> extends Notifier<List<T>> {
  /// The same record without anything that changes while somebody rides.
  T parked(T row);

  @override
  bool updateShouldNotify(List<T> previous, List<T> next) {
    if (previous.length != next.length) return true;
    final other = [
      for (var i = 0; i < next.length; i++)
        if (!identical(previous[i], next[i])) i,
    ];
    // So many at once are a fresh start. Comparing them would take longer than adding up.
    return other.length > 20 || other.any((i) => _text(previous[i]) != _text(next[i]));
  }

  String _text(T row) => jsonEncode(parked(row).toJson());
}
