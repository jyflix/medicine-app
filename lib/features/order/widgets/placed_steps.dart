import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/order_words.dart';
import '../../common/tube_steps.dart';

/// What happens with an order that was just placed, while it happens: the step somebody is at
/// breathes, a finished one gets its tick, and the tube fills down to the next.
class PlacedSteps extends StatelessWidget {
  const PlacedSteps(
    this.order, {
    super.key,
    required this.now,
    required this.rx,
    required this.ride,
  });

  final Order order;
  final DateTime now;
  final RxNeed rx;

  /// How much of the road the rider has done, 0 to 1.
  final double ride;

  bool get _waits => order.status == OrderStatus.placed && rx != RxNeed.nothing;

  /// How many steps are done, with the part of the next one.
  double get _done =>
      (order.needsRx ? 1 : 0) +
      switch (order.status) {
        OrderStatus.placed => _waits ? -1 : 0,
        // Every item in the bag moves it on.
        OrderStatus.accepted => order.packedCount / order.lines.length * 0.9,
        OrderStatus.packed => 1,
        OrderStatus.pickedUp => 1 + ride * 0.9,
        OrderStatus.arrived => 2,
        _ => 3,
      };

  List<_Step> get _steps {
    final status = order.status;
    final name = order.rider == null ? null : firstNameOf(order.rider!.name);
    final by = order.checkedBy.isEmpty ? '' : 'By ${order.checkedBy}';
    bool from(OrderStatus other) => status.index >= other.index;
    String at(OrderStatus done, String words) =>
        [words, if (order.timeOf(done) case final t?) 'at ${clockLabel(t)}'].join(' ');
    return [
      if (order.needsRx)
        (
          icon: Icons.fact_check_outlined,
          title: rx == RxNeed.another
              ? 'We need another prescription'
              : _waits
              ? 'The pharmacist checks your prescription'
              : 'Prescription checked',
          body: rx == RxNeed.another ? 'Your order says why.' : (_waits ? '' : by),
        ),
      (
        icon: Icons.shopping_bag_outlined,
        title: from(OrderStatus.packed)
            ? at(OrderStatus.packed, 'Packed')
            : status == OrderStatus.accepted
            ? 'We are packing your bag'
            : 'We pack your bag',
        body: status == OrderStatus.accepted && order.packedCount > 0
            ? '${order.packedCount} of ${count(order.lines.length, 'item')} in it'
            : '',
      ),
      (
        icon: Icons.two_wheeler_rounded,
        title: from(OrderStatus.arrived)
            ? at(OrderStatus.arrived, 'Here')
            : status == OrderStatus.pickedUp
            ? '${name ?? 'The rider'} has your bag'
            : '${name ?? 'A rider'} brings it to you',
        body: '',
      ),
      (
        icon: Icons.pin_outlined,
        title: status == OrderStatus.delivered
            ? at(OrderStatus.delivered, 'Delivered')
            : 'Give ${name ?? 'the rider'} your code at the door',
        body: '',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: _done),
    duration: Motion.reduced(context) ? Duration.zero : Motion.scene,
    curve: Motion.travel,
    builder: (context, line, _) => Column(
      children: [
        for (final (i, step) in _steps.indexed)
          TubeStep(
            title: step.title,
            body: step.body,
            fill: line - i,
            last: i == _steps.length - 1,
            // It begins when the line gets there.
            ahead: _done < i + 1 && line < i - 0.01,
            mark: Swap(
              child: _done >= i + 1
                  ? const StepMark(Icons.check_rounded, key: ValueKey('done'))
                  : line < i - 0.01
                  ? const StepMark(null, key: ValueKey('ahead'))
                  : StepMark(step.icon, waits: true, key: const ValueKey('now')),
            ),
          ),
      ],
    ),
  );
}

typedef _Step = ({IconData icon, String title, String body});
