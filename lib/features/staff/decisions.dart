import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/unsent.dart';
import 'quiet.dart';

/// A yes at the counter. For a few seconds only this phone knows of it, so that a thumb that
/// was too fast can take it back before the customer hears anything.
@immutable
final class Decision {
  const Decision._({required this.words, required this.tell, this.orderId, this.step, this.paper});

  /// Stands beside "Undo": "P-1440 accepted".
  final String words;

  /// The order that goes on with it, and what happened to it.
  final String? orderId;
  final OrderEvent? step;

  /// The prescription as it is from now on.
  final Prescription? paper;

  /// Tells the shop.
  final Future<void> Function() tell;

  /// [order] with this decision. One that has moved on by itself stays as it is.
  Order _order(Order order) => switch (step) {
    final step? when order.id == orderId && order.status.index < step.status.index =>
      order.copyWith(status: step.status, events: [...order.events, step]),
    _ => order,
  };

  Prescription _rx(Prescription rx) => rx.id == paper?.id ? paper! : rx;
}

/// What this phone has decided and the shop does not know yet, the latest one last.
final decisionsProvider = NotifierProvider<Decisions, List<Decision>>(Decisions.new);

/// Says yes at once on this phone and tells the shop when "Undo" is gone. The next yes, or
/// leaving the counter, sends the one before without waiting.
///
/// Whoever changes something about an order that may just have been decided awaits [send] first.
final class Decisions extends Notifier<List<Decision>> {
  /// How long it can be taken back. The message that offers it stays just as long.
  static Duration get regret => Toast.timeFor(const Duration(seconds: 6));

  /// The one that can still be taken back.
  Decision? _open;
  Timer? _timer;
  OverlayState? _overlay;

  /// Those before it, one after the other.
  Future<void> _telling = Future.value();

  @override
  List<Decision> build() {
    ref.watch(sessionProvider.select((s) => s?.userId));
    // Nobody undoes anything from the home screen, and the phone may close the app there.
    final life = AppLifecycleListener(onHide: send);
    ref.sendsBeforeLeaving(send);
    ref.onDispose(() {
      life.dispose();
      _timer?.cancel();
      _open = null;
    });
    return const [];
  }

  /// Takes [order] on. Admins cannot see whether its prescription is approved, so for them the
  /// shop answers first.
  FutureOr<void> accept(BuildContext context, Order order) {
    if (order.needsRx && ref.read(roleProvider) == Role.admin) {
      return ref.read(apiProvider).acceptOrder(order.id);
    }
    _decide(
      context,
      Decision._(
        words: '${order.number} accepted',
        orderId: order.id,
        step: _step(OrderStatus.accepted),
        tell: () => _move(order.id, OrderStatus.accepted),
      ),
    );
  }

  /// Closes the bag of [order]. From then on riders are asked to collect it. For one who stands
  /// at the counter already it is closed at once, and taking that back opens it again.
  void pack(BuildContext context, Order order) {
    final isAwaited = order.riderHereAt != null, api = ref.read(apiProvider);
    _decide(
      context,
      Decision._(
        words: '${order.number} packed',
        orderId: order.id,
        step: _step(OrderStatus.packed),
        tell: () => _move(order.id, OrderStatus.packed),
      ),
      takeBack: isAwaited ? () => api.reopenBag(order.id) : null,
    );
  }

  /// Approves a prescription, which looks like [paper] from now on, by sending [review]. With
  /// [accepts] the order that waits for it is taken on in the same breath. "Undo" comes after a
  /// [pause], when the stamp has been seen.
  void approve(
    BuildContext context,
    Prescription paper, {
    Order? accepts,
    required Future<void> Function(Rpc api) review,
    Duration pause = Duration.zero,
    VoidCallback? onUndo,
  }) => _decide(
    context,
    Decision._(
      words: accepts == null ? 'Approved' : '${accepts.number} accepted',
      paper: paper,
      orderId: accepts?.id,
      step: accepts == null ? null : _step(OrderStatus.accepted),
      tell: () async {
        await review(ref.read(apiProvider));
        if (accepts != null) await _move(accepts.id, OrderStatus.accepted);
      },
    ),
    pause: pause,
    onUndo: onUndo,
  );

  /// Notes that something ordered on a prescription is not on it, by sending [review]. The paper
  /// looks like [paper] from now on, and stays good for all the rest.
  void misses(
    BuildContext context,
    Prescription paper, {
    required Future<void> Function(Rpc api) review,
    Duration pause = Duration.zero,
    VoidCallback? onUndo,
  }) => _decide(
    context,
    Decision._(
      words: 'Not on the prescription',
      paper: paper,
      tell: () => review(ref.read(apiProvider)),
    ),
    pause: pause,
    onUndo: onUndo,
  );

  OrderEvent _step(OrderStatus status) => OrderEvent(
    status: status,
    at: ref.read(clockProvider)(),
    byUserId: ref.read(sessionProvider)?.userId ?? '',
  );

  /// With a way to [takeBack] something that the shop knows of, it is told at once.
  void _decide(
    BuildContext context,
    Decision decision, {
    Duration pause = Duration.zero,
    Future<void> Function()? takeBack,
    VoidCallback? onUndo,
  }) {
    send().ignore();
    final overlay = _overlay = Overlay.of(context, rootOverlay: true);
    state = [...state, decision];
    if (takeBack != null) {
      _telling = _telling.then((_) => _tell(decision));
      return Toast.show(
        overlay.context,
        decision.words,
        tone: Tone.good,
        action: 'Undo',
        onAction: () => attempt(overlay.context, () => _telling.then((_) => takeBack())).ignore(),
        stay: regret,
        on: overlay,
      );
    }
    _open = decision;
    pause == Duration.zero
        ? _offer(decision, onUndo)
        : _timer = Timer(pause, () => _offer(decision, onUndo));
  }

  /// Shows for as long as it can be taken back that it can.
  void _offer(Decision decision, VoidCallback? onUndo) {
    _timer = Timer(regret, send);
    final overlay = _overlay!;
    if (!overlay.mounted) return;
    Toast.show(
      overlay.context,
      decision.words,
      tone: Tone.good,
      action: 'Undo',
      onAction: () {
        if (_open != decision) return;
        _open = null;
        _timer?.cancel();
        _forget(decision);
        onUndo?.call();
      },
      stay: regret,
      on: overlay,
      about: decision,
    );
  }

  /// Tells the shop now. Completes once it knows everything that was decided on this phone.
  Future<void> send() {
    if (_open case final decision?) {
      _open = null;
      _timer?.cancel();
      Toast.settled(decision);
      _telling = _telling.then((_) => _tell(decision));
    }
    return _telling;
  }

  Future<void> _tell(Decision decision) async {
    try {
      await decision.tell();
    } on Object catch (error) {
      // The page it was decided on may be gone by now.
      if (_overlay case final overlay? when overlay.mounted) {
        Haptics.error();
        Toast.show(
          overlay.context,
          error is AppFault ? error.message : 'Something went wrong. Please try again.',
          tone: Tone.bad,
          on: overlay,
        );
      }
    }
    if (ref.mounted) _forget(decision);
  }

  void _forget(Decision decision) => state = [
    for (final d in state)
      if (d != decision) d,
  ];

  Future<void> _move(String orderId, OrderStatus to) async {
    final now = ref.read(backendProvider).db.find(Col.orders, orderId);
    // Somebody else at the counter was faster.
    if (now != null && !now.status.isFailed && now.status.index >= to.index) return;
    final api = ref.read(apiProvider);
    await (to == OrderStatus.packed ? api.packOrder(orderId) : api.acceptOrder(orderId));
  }
}

// ── The records as they are with it ─────────────────────────────────────────

/// Every order, newest first, with what was decided here a moment ago. It keeps still while a
/// rider is only on the road. Where they are is known to [orderNowProvider].
final ordersNowProvider = Provider<List<Order>>((ref) {
  final all = ref.watch(quietOrdersProvider), decided = ref.watch(decisionsProvider);
  return decided.isEmpty ? all : [for (final o in all) decided.fold(o, (o, d) => d._order(o))];
});

/// Those of [ordersNowProvider] that are still open.
final openOrdersNowProvider = Provider<List<Order>>(
  (ref) => [...ref.watch(ordersNowProvider).where((o) => o.status.isOpen)],
);

/// One order by its id, with what was decided here a moment ago. Unlike the lists it follows the
/// rider on the road. Null when this phone does not have it.
final orderNowProvider = Provider.family<Order?, String>((ref, id) {
  final order = ref.row(Col.orders, id);
  if (order == null) return null;
  return ref.watch(decisionsProvider).fold<Order>(order, (o, d) => d._order(o));
});

/// Every prescription, newest first, with what was decided here a moment ago.
final prescriptionsNowProvider = Provider<List<Prescription>>((ref) {
  final all = ref.watch(prescriptionsProvider), decided = ref.watch(decisionsProvider);
  return decided.isEmpty ? all : [for (final rx in all) decided.fold(rx, (rx, d) => d._rx(rx))];
});

/// One prescription by its id, with what was decided here a moment ago. Null when this phone does
/// not have it, and without an id.
final prescriptionNowProvider = Provider.family<Prescription?, String?>((ref, id) {
  final rx = ref.row(Col.prescriptions, id);
  if (rx == null) return null;
  return ref.watch(decisionsProvider).fold<Prescription>(rx, (rx, d) => d._rx(rx));
});
