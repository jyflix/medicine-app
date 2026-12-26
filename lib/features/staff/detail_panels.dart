import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import 'figures.dart';

/// How far orders from the app got, and how long each step usually takes. Shows at a glance
/// where they get stuck.
class StepsPanel extends StatelessWidget {
  const StepsPanel({super.key, required this.steps});

  final List<OrderStep> steps;

  static const _names = {
    OrderStatus.placed: 'Placed',
    OrderStatus.accepted: 'Accepted',
    OrderStatus.packed: 'Packed',
    OrderStatus.pickedUp: 'Collected',
    OrderStatus.delivered: 'Delivered',
  };

  @override
  Widget build(BuildContext context) {
    final all = steps.first.reached;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Order steps', style: context.text.titleMedium),
          const SizedBox(height: 2),
          Text(
            all == 0
                ? 'No orders from the app in this time yet'
                : 'How far ${all == 1 ? 'the order' : '$all orders'} from the app got',
            style: context.text.bodySmall,
          ),
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _StepBar(
                name: _names[step.status]!,
                step: step,
                share: all == 0 ? 0 : step.reached / all,
              ),
            ),
        ],
      ),
    );
  }
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.name, required this.step, required this.share});

  final String name;
  final OrderStep step;
  final double share;

  @override
  Widget build(BuildContext context) {
    final here = step.here == 0 ? null : '${step.here} there now';
    final usual = step.usual == null ? null : 'usually ${spanLabel(step.usual!)}';
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: name,
                    style: context.text.titleSmall,
                    children: [
                      if (usual ?? here case final _?)
                        TextSpan(
                          text: '  ${[?usual, ?here].join(', ')}',
                          style: context.text.bodySmall!.copyWith(fontSize: 13),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Gap.m),
              RollingNumber(
                value: step.reached,
                style: numberStyle(16, color: context.pal.ink),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ShareBar(share: share),
        ],
      ),
    );
  }
}

/// A capsule filled as far as [share], which glides to its new length when that changes.
class ShareBar extends StatelessWidget {
  const ShareBar({super.key, required this.share, this.height = 12});

  final double share;
  final double height;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.sunken),
          child: TweenAnimationBuilder(
            tween: Tween(begin: 0.0, end: share.clamp(0, 1).toDouble()),
            duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
            curve: Motion.out,
            builder: (context, filled, _) => LayoutBuilder(
              builder: (context, box) => Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  // Short, but never a sliver: a capsule is at least as wide as it is high.
                  width: filled == 0 ? 0 : height + (box.maxWidth - height) * filled,
                  height: height,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.primary),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
