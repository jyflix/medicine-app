import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';

/// An order as it went out, and the basket it was made from.
typedef SentOrder = ({
  OrderDraft draft,
  Cart cart,
  CartView view,
  Prescription? rx,

  /// The orders there were before, so this one can be told apart when it turns up by itself.
  Set<String> before,
});

/// The order that was sent and has had no answer yet.
///
/// When an answer gets lost on the way, the order may still exist. The server recognises the
/// very same order when it comes again and answers with the first one. So another try sends
/// the same draft, however prices or the clock have moved since. It is kept here and not on
/// the checkout page, so that leaving the page and coming back does not order twice.
/// Changing the basket ends it: that is a new order.
final sentOrderProvider = NotifierProvider<OrderSender, SentOrder?>(OrderSender.new);

/// Sends orders, one at a time. Its state is the order that has had no answer.
final class OrderSender extends Notifier<SentOrder?> {
  /// True while the shop is being asked. Until it answers, a change of the basket does not end the
  /// order.
  bool _waiting = false;

  /// The order on its way. The server only recognises one that comes again after an answer was
  /// lost, so whoever comes back and swipes before that waits for the same answer.
  Future<Order>? _way;

  @override
  SentOrder? build() {
    _waiting = false;
    _way = null;
    ref
      ..watch(sessionProvider.select((s) => s?.userId))
      ..listen(cartProvider, (_, _) {
        if (!_waiting) state = null;
      });
    return null;
  }

  /// Sends [order], or the one before it when that is still without an answer. The basket is
  /// emptied as soon as the shop has the order, also when nobody is looking any more.
  Future<Order> send(SentOrder order) => _way ??= _send(order).whenComplete(() => _way = null);

  Future<Order> _send(SentOrder order) async {
    final sent = state ??= order;
    final basket = ref.read(cartProvider.notifier);
    _waiting = true;
    var lost = false;
    try {
      final placed = await ref.read(apiProvider).placeOrder(sent.draft);
      basket.clear();
      return placed;
    } on Object catch (error) {
      lost = error is! AppFault || const {'offline', 'no-answer'}.contains(error.code);
      rethrow;
    } finally {
      _waiting = false;
      if (ref.mounted && !lost) state = null;
    }
  }

  /// The order whose answer was lost, if it is among [orders] now.
  Order? foundIn(List<Order> orders) {
    final sent = state;
    if (sent == null || _waiting) return null;
    final wanted = {for (final i in sent.draft.items) i.productId: i.qty};
    return orders
        .where((o) => !sent.before.contains(o.id))
        .where((o) => mapEquals({for (final l in o.lines) l.productId: l.qty}, wanted))
        .firstOrNull;
  }
}
