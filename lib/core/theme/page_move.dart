import 'package:material_ui/material_ui.dart';

import 'palette.dart';
import 'tokens.dart';

/// How one page follows another, everywhere but on Apple's systems, which have a way of their own.
///
/// Going deeper leads to the right and going back to the left. What leaves is gone before the next
/// page begins to show, so nobody ever sees two pages on top of each other. A page that makes
/// something new ([PageRoute.fullscreenDialog]) rises from the bottom edge instead, over the page
/// it belongs to, and drops out of sight again.
///
/// A back swipe keeps the look the phone gives it.
class PageMove extends PredictiveBackPageTransitionsBuilder {
  PageMove(Pal pal)
    : bg = pal.bg,
      scrim = pal.scrim,
      super(fallbackColor: pal.bg, allowSnapshotting: false);

  /// The colour of every page.
  final Color bg;

  /// What lies between a page that rises and the one below.
  final Color scrim;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  /// Moves a page of another kind aside when one of these opens over it: the tabs, which do not
  /// move themselves.
  @override
  DelegatedTransitionBuilder get delegatedTransition =>
      (context, animation, secondaryAnimation, _, child) =>
          Navigator.of(context).userGestureInProgress ? child : _behind(secondaryAnimation, child!);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final swiped = route.popGestureInProgress;
    final rises = route.fullscreenDialog && !Motion.reduced(context);
    Widget front(Animation<double> way, Widget? child, {bool leaving = false}) => rises
        ? _Rising(way: way, leaving: leaving, scrim: scrim, child: child!)
        : _Front(way: way, leaving: leaving, bg: bg, child: child!);
    return IgnorePointer(
      // The page below can be used as soon as this one is on its way out.
      ignoring: animation.status == AnimationStatus.reverse,
      // What listens for the swipe has to be there all the time. Until there is one, it is
      // given nothing to do.
      child: super.buildTransitions(
        route,
        context,
        swiped ? animation : kAlwaysCompleteAnimation,
        swiped ? secondaryAnimation : kAlwaysDismissedAnimation,
        swiped
            ? child
            : DualTransitionBuilder(
                animation: animation,
                forwardBuilder: (_, way, child) => front(way, child),
                reverseBuilder: (_, way, child) => front(way, child, leaving: true),
                child: _behind(secondaryAnimation, child),
              ),
      ),
    );
  }

  /// The page below: it makes way to the left, and comes back from there.
  Widget _behind(Animation<double> covered, Widget child) => DualTransitionBuilder(
    animation: ReverseAnimation(covered),
    forwardBuilder: (_, way, child) => _Aside(way: way, bg: bg, child: child!),
    reverseBuilder: (_, way, child) => _Aside(way: way, leaving: true, bg: bg, child: child!),
    child: child,
  );
}

/// The part of the way in which one page goes, before the other begins to come.
const _handover = 0.17;

/// When the one that comes is all there, though it has not quite settled yet.
const _there = 0.55;

/// How far through leaving, and how far through arriving a page is at [t].
({double gone, double come}) _shares(double t) =>
    (gone: (t / _handover).clamp(0, 1), come: ((t - _handover) / (_there - _handover)).clamp(0, 1));

/// 1 at the start of a move, 0 once the page that comes has settled.
double _left(double t) => 1 - const Interval(_handover, 1, curve: Motion.out).transform(t);

/// The page on top. It is never see-through: the colour of the page closes over what leaves and
/// opens again over what comes, which is also a lot less work for a phone than a page that fades.
class _Front extends StatelessWidget {
  const _Front({required this.way, this.leaving = false, required this.bg, required this.child});

  /// From 0 to 1, in both directions.
  final Animation<double> way;
  final bool leaving;
  final Color bg;
  final Widget child;

  static const _far = 56.0;

  @override
  Widget build(BuildContext context) {
    final still = Motion.reduced(context);
    return AnimatedBuilder(
      animation: way,
      child: child,
      builder: (context, child) {
        final t = way.value;
        final (:gone, :come) = _shares(t);
        final resting = t == (leaving ? 0 : 1);
        final here = resting || (leaving ? gone < 1 : gone == 1);
        final away = still
            ? 0.0
            : leaving
            ? Motion.out.transform(t) * _far
            : _left(t) * _far;
        final over = leaving ? gone : 1 - come;
        // Hides the page below until its turn, and whatever shows beside this one as it moves.
        final around = resting
            ? 0.0
            : leaving
            ? 1 - come
            : gone;
        return ColoredBox(
          color: bg.withValues(alpha: around),
          child: Opacity(
            opacity: here ? 1 : 0,
            child: Transform.translate(
              offset: Offset(away, 0),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(color: resting ? null : bg.withValues(alpha: over)),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The page below, which shows only at the start of a move or at its end.
class _Aside extends StatelessWidget {
  const _Aside({required this.way, this.leaving = false, required this.bg, required this.child});

  final Animation<double> way;
  final bool leaving;
  final Color bg;
  final Widget child;

  static const _near = 28.0;

  @override
  Widget build(BuildContext context) {
    final still = Motion.reduced(context);
    return AnimatedBuilder(
      animation: way,
      child: child,
      builder: (context, child) {
        final t = way.value;
        final aside = still
            ? 0.0
            : leaving
            ? Motion.out.transform(t) * _near
            : _left(t) * _near;
        return ColoredBox(
          color: aside == 0 ? Colors.transparent : bg,
          child: Transform.translate(offset: Offset(-aside, 0), child: child),
        );
      },
    );
  }
}

/// A page that comes up from the bottom edge like a sheet of paper laid on the page below.
class _Rising extends StatelessWidget {
  const _Rising({
    required this.way,
    this.leaving = false,
    required this.scrim,
    required this.child,
  });

  final Animation<double> way;
  final bool leaving;
  final Color scrim;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: way,
    child: child,
    builder: (context, child) {
      final t = way.value;
      final resting = t == (leaving ? 0 : 1);
      // It is let go, and falls.
      final down = leaving ? t * t : 1 - Motion.out.transform(t);
      return ColoredBox(
        color: scrim.withValues(alpha: resting ? 0 : scrim.a * (leaving ? 1 - t : t)),
        child: FractionalTranslation(
          translation: Offset(0, down),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.sheet)) * down,
            clipBehavior: resting ? Clip.none : Clip.antiAlias,
            child: child,
          ),
        ),
      );
    },
  );
}
