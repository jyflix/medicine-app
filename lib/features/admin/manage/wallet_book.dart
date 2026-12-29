import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/state/reads.dart';

/// What one customer has: money in the wallet, and points.
typedef Wallet = ({String userId, Money money, int points});

/// The wallets of all customers at the end of a month, or as they are now, and what happened
/// to them in that month. Everything in them belongs to the customers until they spend it.
@immutable
final class WalletBook {
  const WalletBook._({
    required this.wallets,
    required this.before,
    required this.back,
    required this.credits,
    required this.spent,
    required this.closed,
  });

  /// [month] is its first day.
  factory WalletBook.of(Iterable<LedgerEntry> entries, DateTime month) {
    final next = DateTime(month.year, month.month + 1);
    final money = <String, int>{}, points = <String, int>{};
    var before = 0, back = 0, credits = 0, spent = 0, closed = 0;
    for (final e in entries) {
      if (!e.at.isBefore(next)) continue;
      if (e.kind == LedgerKind.points) {
        points.update(e.userId, (sum) => sum + e.amount, ifAbsent: () => e.amount);
      }
      if (e.kind != LedgerKind.wallet) continue;
      money.update(e.userId, (sum) => sum + e.amount, ifAbsent: () => e.amount);
      if (e.at.isBefore(month)) {
        before += e.amount;
      } else if (e.orderId != null) {
        e.amount > 0 ? back += e.amount : spent -= e.amount;
      } else {
        // Nothing but closing an account empties a wallet without an order.
        e.amount > 0 ? credits += e.amount : closed -= e.amount;
      }
    }
    final wallets = [
      for (final id in {...money.keys, ...points.keys})
        if ((money[id] ?? 0) != 0 || (points[id] ?? 0) != 0)
          (userId: id, money: Money(money[id] ?? 0), points: points[id] ?? 0),
    ];
    wallets.sort((a, b) {
      final more = b.money.compareTo(a.money);
      return more != 0 ? more : b.points - a.points;
    });
    return WalletBook._(
      wallets: wallets,
      before: Money(before),
      back: Money(back),
      credits: Money(credits),
      spent: Money(spent),
      closed: Money(closed),
    );
  }

  /// Everybody who has something, the most money first.
  final List<Wallet> wallets;

  /// What was in them on the first day. Then what came back from orders, what the shop put in,
  /// what was spent on orders, and what was lost with a closed account.
  final Money before, back, credits, spent, closed;

  Money get total => Money.sum(wallets.map((w) => w.money));
  int get points => wallets.fold(0, (sum, w) => sum + w.points);

  /// Those with money in them.
  List<Wallet> get filled => [...wallets.where((w) => !w.money.isZero)];

  /// The first month of which this phone knows every entry. What lies before the first entries
  /// it carries reaches it as one sum for each customer.
  static DateTime? firstMonth(Iterable<LedgerEntry> entries) {
    DateTime? first, carried;
    for (final e in entries) {
      if (e.id.startsWith('led_before_')) carried = e.at;
      if (first == null || e.at.isBefore(first)) first = e.at;
    }
    if (first == null) return null;
    return carried == null
        ? DateTime(first.year, first.month)
        : DateTime(carried.year, carried.month + 1);
  }
}

/// The [WalletBook] of a month. The key is its first day.
final walletBookProvider = Provider.autoDispose.family<WalletBook, DateTime>(
  (ref, month) => WalletBook.of(ref.rows(Col.ledger), month),
);

/// The first month that can be shown, see [WalletBook.firstMonth]. Null while nothing has been
/// booked at all.
final firstWalletMonthProvider = Provider.autoDispose<DateTime?>(
  (ref) => WalletBook.firstMonth([
    // Riders' cash and pay are in the same ledger.
    for (final e in ref.rows(Col.ledger))
      if (e.kind == LedgerKind.wallet || e.kind == LedgerKind.points) e,
  ]),
);
