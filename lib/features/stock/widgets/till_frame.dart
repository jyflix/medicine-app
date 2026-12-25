import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../till.dart';

/// The page of the current step, with the one button that leads to the next one under it.
class TillFrame extends StatelessWidget {
  const TillFrame({super.key, required this.step, required this.page, required this.button});

  final TillStep step;
  final Widget page;

  /// Null while something else has to be done first.
  final Widget? button;

  static int _placeOf(TillStep step) => switch (step) {
    Filling() => 0,
    Paying() => 1,
    Sold() => 2,
  };

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: context.pal.bg,
      extendBody: true,
      // The bar of the tabs floats over the end of this page. The button stands above it.
      bottomNavigationBar: MediaQuery(
        data: media.copyWith(
          viewPadding: media.viewPadding.copyWith(bottom: media.padding.bottom + 2),
        ),
        child: Unfold(
          child: button == null ? null : PinnedBar(key: const ValueKey('bar'), child: button!),
        ),
      ),
      body: _Slide(place: _placeOf(step), child: page),
    );
  }
}

/// Moves from step to step: on from the right, back from the left. After a sale it goes on to
/// the next customer, not back to the last one.
class _Slide extends StatefulWidget {
  const _Slide({required this.place, required this.child});

  final int place;
  final Widget child;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: Motion.base, value: 1)
    ..addStatusListener((status) {
      if (status.isCompleted) setState(() => _last = null);
    });

  /// The step before, on its way out. Whoever turns back at once gets the same page again, so
  /// none is ever there twice.
  _Slide? _last;
  double _way = 1;

  @override
  void didUpdateWidget(_Slide old) {
    super.didUpdateWidget(old);
    if (old.place == widget.place) return;
    _way = old.place == 1 && widget.place == 0 ? -1 : 1;
    _last = old;
    _move.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [if (_last case final last?) _page(last), _page(widget)],
  );

  Widget _page(_Slide step) {
    final here = step == widget, way = Motion.reduced(context) ? 0.0 : _way;
    return IgnorePointer(
      key: ValueKey(step.place),
      ignoring: !here,
      child: AnimatedBuilder(
        animation: _move,
        builder: (context, page) {
          final t = here
              ? Motion.out.transform(_move.value)
              : Motion.exit.transform(1 - _move.value);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset((here ? 1 : -1) * way * 44 * (1 - t), 0),
              child: page,
            ),
          );
        },
        child: step.child,
      ),
    );
  }
}
