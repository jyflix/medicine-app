import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The frame around every step of a job.
///
/// On the road the map lies behind it all. The way back and the strip of the steps float on it,
/// and a sheet over its lower part says what to do now. At the counter and at the door nobody
/// needs a map, so there the sheet goes all the way up.
class JobStage extends StatefulWidget {
  const JobStage({
    super.key,
    required this.step,
    required this.strip,
    required this.onBack,
    this.map,
    this.edge,
    required this.child,
    this.bottom,
  });

  /// What there is to do. Whatever comes next begins at the top of the sheet.
  final Object step;
  final Widget strip;
  final VoidCallback onBack;

  /// Fills the screen behind the sheet, see [covered]. Null for a step without one.
  final Widget? map;

  /// Sits on the upper edge of the sheet, half of it on the map. Only with a [map].
  final Widget? edge;

  /// Runs from one side of the screen to the other.
  final Widget child;

  /// See [AppPage.bottom].
  final Widget? bottom;

  /// How high an [edge] is.
  static const edgeHeight = 52.0;

  /// The bar with the way back and the strip, below the status bar of the phone.
  static const _bar = 64.0;

  /// The map goes on this far below the edge of the sheet, for when that is pulled down.
  static const _spare = 60.0;

  /// Where the sheet begins when there is a map.
  static double _open(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    // Very large letters need the room more.
    return math.max(
      height * (context.roomy ? 0.42 : 0.34),
      MediaQuery.paddingOf(context).top + _bar + (context.roomy ? 150 : 110),
    );
  }

  /// Whether the screen is high enough for a map. On its side a phone only has room for the words.
  static bool hasRoom(BuildContext context) => MediaQuery.sizeOf(context).height >= 480;

  /// The parts of the [map] that lie under the bar and the sheet.
  static EdgeInsets covered(BuildContext context) => EdgeInsets.only(
    top: MediaQuery.paddingOf(context).top + _bar,
    bottom: _spare + edgeHeight / 2,
  );

  @override
  State<JobStage> createState() => _JobStageState();
}

class _JobStageState extends State<JobStage> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(JobStage old) {
    super.didUpdateWidget(old);
    if (old.step == widget.step || !_scroll.hasClients || _scroll.offset <= 0) return;
    final still = Motion.reduced(context);
    // Nothing may move while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      still
          ? _scroll.jumpTo(0)
          : _scroll.animateTo(0, duration: Motion.base, curve: Motion.travel).ignore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final map = JobStage.hasRoom(context) ? widget.map : null;
    final bar = MediaQuery.paddingOf(context).top + JobStage._bar;
    final open = JobStage._open(context);
    return Scaffold(
      backgroundColor: context.pal.bg,
      extendBody: true,
      bottomNavigationBar: FocusTraversalGroup(child: PageFoot(widget.bottom)),
      body: FocusTraversalGroup(
        child: LayoutBuilder(
          builder: (context, box) => Springy(
            target: map == null ? 0 : 1,
            builder: (context, t, _) {
              final edge = lerpDouble(bar, open, t)!;
              return Stack(
                children: [
                  AnimatedBuilder(
                    animation: _scroll,
                    // It slides away slower than the sheet comes up, as if further off.
                    builder: (context, child) => Positioned(
                      top: _scroll.hasClients ? math.min(0, -0.3 * _scroll.offset) : 0,
                      left: 0,
                      right: 0,
                      height: open + JobStage._spare,
                      child: child!,
                    ),
                    child: AnimatedSwitcher(
                      duration: Motion.slow,
                      layoutBuilder: (current, previous) =>
                          Stack(fit: StackFit.expand, children: [...previous, ?current]),
                      child: map ?? const SizedBox.shrink(),
                    ),
                  ),
                  CustomScrollView(
                    controller: _scroll,
                    // What happens above the sheet belongs to the map.
                    hitTestBehavior: HitTestBehavior.deferToChild,
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverToBoxAdapter(child: SizedBox(height: math.max(0, edge))),
                      SliverToBoxAdapter(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - edge)),
                          child: _Sheet(
                            open: t.clamp(0, 1),
                            edge: map == null ? null : widget.edge,
                            child: widget.child,
                          ),
                        ),
                      ),
                    ],
                  ),
                  _Bar(
                    scroll: _scroll,
                    room: edge - bar,
                    strip: widget.strip,
                    onBack: widget.onBack,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// What lies over the map. Without one it is the page itself.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.open, required this.edge, required this.child});

  /// 1 over a map, 0 all the way up, and something in between on the way.
  final double open;
  final Widget? edge;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(Corner.l * open)),
        boxShadow: open < 0.5 ? null : pal.lift,
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: lerpDouble(Gap.m, JobStage.edgeHeight / 2 + Gap.l, open)!,
              bottom: MediaQuery.paddingOf(context).bottom + Gap.xl,
            ),
            child: child,
          ),
          Positioned(
            top: -JobStage.edgeHeight / 2,
            left: Gap.page,
            right: Gap.page,
            height: JobStage.edgeHeight,
            child: Center(child: Swap(child: edge ?? const SizedBox.shrink())),
          ),
        ],
      ),
    );
  }
}

/// The way back and how far the job has come. It floats, until the sheet gets there and needs
/// something solid to go under.
class _Bar extends StatelessWidget {
  const _Bar({required this.scroll, required this.room, required this.strip, required this.onBack});

  final ScrollController scroll;

  /// How far the sheet can go up before it meets the bar.
  final double room;
  final Widget strip;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, top = MediaQuery.paddingOf(context).top;
    return AnimatedBuilder(
      animation: scroll,
      builder: (context, child) {
        final under = (scroll.hasClients ? scroll.offset : 0.0) - math.max(0, room);
        final t = (under / 16).clamp(0.0, 1.0);
        return DecoratedBox(
          decoration: BoxDecoration(
            color: pal.bg.withValues(alpha: t),
            border: Border(
              bottom: BorderSide(color: pal.line.withValues(alpha: t)),
            ),
          ),
          child: child,
        );
      },
      child: SizedBox(
        height: top + JobStage._bar,
        child: LayoutBuilder(
          builder: (context, box) {
            final side = pageInset(box.maxWidth);
            return Padding(
              padding: EdgeInsets.fromLTRB(math.max(12, side - 8), top, side, 0),
              child: Row(
                children: [
                  WayBack(onBack),
                  const SizedBox(width: Gap.s),
                  Expanded(
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: pal.surface,
                        shape: StadiumBorder(side: BorderSide(color: pal.line)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                        child: strip,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
