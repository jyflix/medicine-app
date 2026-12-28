import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import 'bill.dart';

/// Everything the shop is told about an order by phone.
typedef HomeOrder = ({
  List<CartItem> items,
  String customerId,
  String addressId,
  Address? address,
  DeliverySlot slot,
  PayMethod method,
  Money? payWith,
  bool rxSeen,
  String patient,
  String doctor,
  String note,
  bool packed,
});

/// An order by phone as it went out.
typedef SentHomeOrder = ({
  HomeOrder order,

  /// What it was made from.
  CounterBill bill,

  /// The orders by phone there were before, so this one can be told apart when it turns up by
  /// itself.
  Set<String> before,

  /// No answer came back. It may have gone through.
  bool isLost,
});

/// The order by phone that was sent last, until the shop has said yes or no to it.
///
/// When an answer gets lost on the way, the order may still exist. The shop recognises the very
/// same order when it comes again and answers with the first one. So it is kept here and not on
/// the page: whoever leaves that and comes back, also after the next customer, does not send a
/// second one. Another bill is another order.
final sentHomeProvider = NotifierProvider<HomeSender, SentHomeOrder?>(HomeSender.new);

/// Sends an order by phone and remembers it until the shop has answered.
final class HomeSender extends Notifier<SentHomeOrder?> {
  Future<Order>? _going;

  @override
  SentHomeOrder? build() {
    ref.watch(sessionProvider.select((s) => s?.userId));
    _going = null;
    return null;
  }

  /// What went out with [bill] and is still without an answer.
  SentHomeOrder? of(CounterBill bill) => identical(state?.bill, bill) ? state : null;

  /// Something about it was changed, so the next one is a new order.
  void forget() {
    if (_going == null) state = null;
  }

  /// Sends the bill at the counter as [order], or once more as it went out before. The bill goes
  /// as soon as the shop has the order, also when nobody is looking any more.
  Future<Order> send(HomeOrder order) => _going ??= _send(order).whenComplete(() => _going = null);

  Future<Order> _send(HomeOrder order) async {
    final bill = ref.read(counterBillProvider), again = of(bill);
    final before =
        again?.before ??
        {
          for (final o in ref.read(ordersProvider))
            if (o.byPhone) o.id,
        };
    final o = again?.order ?? order;
    state = (order: o, bill: bill, before: before, isLost: false);
    try {
      final placed = await ref
          .read(apiProvider)
          .phoneOrder(
            items: o.items,
            customerId: o.customerId,
            addressId: o.addressId,
            address: o.address,
            slot: o.slot,
            payMethod: o.method,
            payWith: o.payWith,
            rxChecked: o.rxSeen,
            patientName: o.patient,
            doctorName: o.doctor,
            note: o.note,
            packed: o.packed,
          );
      if (ref.mounted) _isThere(bill);
      return placed;
    } on AppFault catch (fault) {
      final isLost = fault.code == 'offline' || fault.code == 'no-answer';
      if (ref.mounted) {
        state = isLost ? (order: o, bill: bill, before: before, isLost: true) : null;
      }
      rethrow;
    }
  }

  /// The order whose answer was lost, if it has turned up among [orders]. Its bill is done with
  /// then, so this also clears it.
  Order? foundIn(Iterable<Order> orders) {
    final sent = state;
    if (sent == null || !sent.isLost) return null;
    final HomeOrder(:items, :customerId, :address) = sent.order;
    final wanted = {for (final i in items) i.productId: i.qty};
    final found = orders
        .where((o) => o.byPhone && !sent.before.contains(o.id) && o.customer.id == customerId)
        .where((o) => address == null || o.address?.line1 == address.line1)
        .where((o) => mapEquals({for (final l in o.lines) l.productId: l.qty}, wanted))
        .firstOrNull;
    if (found != null) _isThere(sent.bill);
    return found;
  }

  void _isThere(CounterBill bill) {
    state = null;
    if (identical(ref.read(counterBillProvider), bill)) {
      ref.read(counterBillProvider.notifier).clear();
    }
    ref.read(asideBillsProvider.notifier).drop(bill);
  }
}
