import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../staff/sales_figures.dart' show salesProvider;
import '../staff/shelves.dart';
import 'bill.dart';

// A sale over the counter, step by step from the first pack to the printed bill, and the products
// that the till offers for it.

/// Where the sale at the counter has got to.
@immutable
sealed class TillStep {
  const TillStep();
}

/// Things are put on the bill.
final class Filling extends TillStep {
  const Filling();
}

/// The bill is ready and the customer pays.
final class Paying extends TillStep {
  const Paying(this.method, {this.given = Money.zero, this.sent});

  final PayMethod method;

  /// Cash put on the counter so far. Zero until somebody says otherwise, and then it counts as
  /// the exact amount.
  final Money given;

  /// The sale as it was sent when no answer came back.
  final Sale? sent;
}

/// Paid. The bill comes out of the printer.
final class Sold extends TillStep {
  const Sold(this.order, {required this.bill, required this.given});

  final Order order;

  /// What was on the counter, to put it all back when the sale was a slip of the finger.
  final CounterBill bill;
  final Money given;
}

/// Everything the shop is told about a sale, and what the customer was asked to pay for it.
typedef Sale = ({
  List<CartItem> items,
  PayMethod method,
  String customerId,
  String patientId,
  String customer,
  String phone,
  bool rxSeen,
  String doctor,
  String doctorAddress,
  Money total,
});

/// The step that the sale at the counter is at.
final tillProvider = NotifierProvider<Till, TillStep>(Till.new);

/// The steps of a sale over the counter. They stay where they are while the person looks at
/// another tab.
final class Till extends Notifier<TillStep> {
  /// How the last bill was paid. The next one begins with the same, because most are paid the same
  /// way again and again.
  PayMethod _method = PayMethod.cash;

  @override
  TillStep build() {
    ref.watch(sessionProvider.select((s) => s?.userId));
    _method = PayMethod.cash;
    return const Filling();
  }

  void takePayment() => state = Paying(_method);

  void backToBill() => state = const Filling();

  void payWith(PayMethod method) => state = Paying(_method = method);

  /// Another note on the counter.
  void give(Money note) {
    if (state case Paying(:final method, :final given, :final sent)) {
      state = Paying(method, given: given + note, sent: sent);
    }
  }

  /// They gave exactly [sum]. Zero starts the counting again.
  void giveExactly(Money sum) {
    if (state case Paying(:final method, :final sent)) {
      state = Paying(method, given: sum, sent: sent);
    }
  }

  /// Rings the sale up. After a lost connection it may already have gone through, so the next
  /// try says exactly the same again and the shop recognises it.
  Future<Order> finish() async {
    final paying = state as Paying;
    final bill = ref.read(counterBillProvider);
    final view = ref.read(billViewProvider);
    final sale =
        paying.sent ??
        (
          items: [
            for (final l in view.lines.reversed) CartItem(productId: l.product.id, qty: l.qty),
          ],
          method: paying.method,
          customerId: bill.customerId,
          patientId: view.needsRx ? bill.patientId : '',
          customer: bill.customer,
          phone: bill.phone,
          rxSeen: bill.rxSeen,
          doctor: view.needsRx ? bill.doctor : '',
          doctorAddress: view.needsRx ? bill.doctorAddress : '',
          total: view.total,
        );
    final Order order;
    try {
      order = await ref
          .read(apiProvider)
          .counterSale(
            items: sale.items,
            method: sale.method,
            customerId: sale.customerId,
            patientId: sale.patientId,
            customerName: sale.customer,
            customerPhone: sale.phone,
            rxChecked: sale.rxSeen,
            doctorName: sale.doctor,
            doctorAddress: sale.doctorAddress,
          );
    } on AppFault catch (fault) {
      if (ref.mounted) {
        final unsure = fault.code == 'offline' || fault.code == 'no-answer';
        state = Paying(paying.method, given: paying.given, sent: unsure ? sale : null);
      }
      rethrow;
    }
    if (ref.mounted) {
      ref.read(counterBillProvider.notifier).clear();
      state = Sold(
        order,
        bill: bill,
        given: paying.method == PayMethod.cash ? paying.given : Money.zero,
      );
    }
    return order;
  }

  /// Starts again with the next customer.
  void next() => state = const Filling();

  /// Opens the bill of an undone sale again.
  void putBack() {
    if (state case Sold(:final bill)) {
      ref.read(counterBillProvider.notifier).restore(bill);
      state = const Filling();
    }
  }
}

/// What the customer has to pay now: the bill, or what was already asked for when nobody knows
/// whether the sale went through.
final dueProvider = Provider<Money>((ref) {
  final step = ref.watch(tillProvider);
  return switch (step) {
    Paying(:final sent?) => sent.total,
    _ => ref.watch(billViewProvider.select((v) => v.total)),
  };
});

/// The products on the quick tiles, at most 16: the best sellers over the counter first, then the
/// best sellers of the whole shop. They are worked out once and keep their places, so that a hand
/// finds them without looking.
final quickPicksProvider = Provider<List<String>>((ref) {
  ref.watch(productsProvider.select((all) => all.length));
  final now = ref.watch(clockProvider)();
  final sales = ref.read(salesProvider);
  final overCounter = unitsSold(sales.where((o) => o.isCounter), now);
  final everywhere = unitsSold(sales, now);
  int rank(Map<String, int> sold, Product a, Product b) =>
      (sold[b.id] ?? 0).compareTo(sold[a.id] ?? 0);
  final all = [...ref.read(productsProvider)]
    ..sort((a, b) {
      final here = rank(overCounter, a, b), lately = rank(everywhere, a, b);
      return here != 0
          ? here
          : lately != 0
          ? lately
          : b.sold.compareTo(a.sold);
    });
  return [for (final p in all.take(16)) p.id];
});

/// Names that more than one product has, because several makers make the same thing.
final sharedNamesProvider = Provider<Set<String>>((ref) => _twice(ref.watch(productsProvider)));

/// The same, but only among the quick tiles.
final quickTwinsProvider = Provider<Set<String>>((ref) {
  final picks = ref.watch(quickPicksProvider).toSet();
  return _twice(ref.watch(productsProvider).where((p) => picks.contains(p.id)));
});

Set<String> _twice(Iterable<Product> products) {
  final once = <String>{};
  return {
    for (final p in products)
      if (!once.add(p.name)) p.name,
  };
}

/// The last sale over this counter that still stands, for an invoice or a second thought.
final lastSaleProvider = Provider<Order?>((ref) {
  for (final o in ref.watch(ordersProvider)) {
    if (o.isCounter && !o.status.isFailed) return o;
  }
  return null;
});
