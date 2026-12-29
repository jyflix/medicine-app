import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/rendering.dart'
    show
        RenderSliverMultiBoxAdaptor,
        RenderSliverPersistentHeader,
        RenderViewport,
        ScrollDirection,
        SliverMultiBoxAdaptorParentData;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';
import 'toast.dart';

/// Widest a column of content gets, so tablets stay readable.
const double kReadable = 640;

/// Left and right page margin at this width.
double pageInset(double width) => math.max(Gap.page, (width - kReadable) / 2);

/// The frame of every full screen: a large title that tucks into the bar as you
/// scroll, the content, and an optional main action pinned to the bottom.
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    this.title = '',
    this.subtitle,
    this.actions = const [],
    this.children = const [],
    this.slivers,
    this.hero,
    this.bottom,
    this.controller,
    this.onBack,
    this.gap = Gap.l,
  });

  final String title;

  /// One quiet line under the title, or two if it has to be. Fades away on scroll.
  final String? subtitle;

  /// Up to two [RoundButton]s on the right.
  final List<Widget> actions;

  /// The content, top to bottom, with page margins and [gap] between.
  final List<Widget> children;

  /// Replaces [children] when a screen needs lazy lists or grids. Wrap each in
  /// [PageSliver] to get the page margins.
  final List<Widget>? slivers;

  /// Sits edge to edge under the title and scrolls away.
  final Widget? hero;

  /// Pinned above the keyboard and the home indicator. Usually a CapsuleButton. While the page
  /// is open it may come and go: it rises from the edge and sinks back.
  final Widget? bottom;
  final ScrollController? controller;

  /// Replaces going back, for example to ask about unsaved changes.
  final VoidCallback? onBack;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final canPop = onBack != null || (ModalRoute.canPopOf(context) ?? false);
    // With a keyboard the page comes first and then its button, wherever that covers the page.
    return Scaffold(
      backgroundColor: pal.bg,
      extendBody: true,
      bottomNavigationBar: FocusTraversalGroup(child: PageFoot(bottom)),
      body: FocusTraversalGroup(
        policy: _PageOrder(),
        child: LayoutBuilder(
          builder: (context, box) {
            final bar = _TitleBar(
              title: title,
              subtitle: subtitle,
              actions: actions,
              back: canPop ? onBack ?? () => Navigator.maybePop(context) : null,
              top: MediaQuery.paddingOf(context).top,
              width: box.maxWidth,
              scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
              pal: pal,
              style: context.text.headlineLarge!,
              small: context.text.bodyMedium!,
            );
            final below = MediaQuery.paddingOf(context).bottom + Gap.xl;
            return NotificationListener<UserScrollNotification>(
              onNotification: (note) => _settle(note, bar.fold),
              child: CustomScrollView(
                controller: controller,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPersistentHeader(pinned: true, delegate: bar),
                  if (hero != null) SliverToBoxAdapter(child: hero),
                  ...slivers ??
                      [
                        PageSliver(
                          child: SliverList.separated(
                            itemCount: children.length,
                            // With a number each of them would be one thing to a screen reader,
                            // with all its plain words read before the first of its fields.
                            addSemanticIndexes: false,
                            separatorBuilder: (_, _) => SizedBox(height: gap),
                            itemBuilder: (_, i) => children[i],
                          ),
                        ),
                      ],
                  SliverLayoutBuilder(
                    builder: (context, box) {
                      final over = box.precedingScrollExtent + below - box.viewportMainAxisExtent;
                      // A page that is a little too long gets room to tuck its title away.
                      final more = over > 0 ? math.max(0.0, bar.fold - over) : 0.0;
                      return SliverToBoxAdapter(child: SizedBox(height: below + more));
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Where a page that scrolls by itself stops when it has to go as far as [offset]: with its
  /// title open or in the bar, never halfway.
  static double stopAt(BuildContext context, double offset) {
    final bar = context.findAncestorRenderObjectOfType<RenderViewport>()?.firstChild;
    final fold = bar is RenderSliverPersistentHeader ? bar.maxExtent - bar.minExtent : 0.0;
    return offset > 0 ? math.max(offset, fold) : offset;
  }

  /// A title that was let go halfway into the bar goes on to the nearer end by itself.
  static bool _settle(UserScrollNotification note, double fold) {
    final context = note.context;
    final at = note.metrics.pixels;
    if (note.depth > 0 || note.direction != ScrollDirection.idle || context == null) return false;
    if (at <= 0 || at >= fold) return false;
    final position = Scrollable.of(context).position;
    final to = at < fold / 2 ? 0.0 : fold;
    // Until this has been told to everybody, the page is still busy stopping.
    scheduleMicrotask(() {
      if (!context.mounted) return;
      Motion.reduced(context)
          ? position.jumpTo(to)
          : position.animateTo(to, duration: Motion.quick, curve: Motion.out).ignore();
    });
    return false;
  }
}

/// Reading order for a keyboard, also through fields far out of sight. A list keeps those with
/// what was typed in them, but without a place on the screen they would come after all others.
class _PageOrder extends ReadingOrderTraversalPolicy {
  @override
  Iterable<FocusNode> sortDescendants(Iterable<FocusNode> descendants, FocusNode currentNode) {
    final above = <(int, FocusNode)>[], below = <(int, FocusNode)>[], placed = <FocusNode>[];
    for (final node in descendants) {
      switch (_keptIn(node)) {
        case (final list, final index)?:
          final first = list.firstChild;
          final isAbove = first == null
              ? list.constraints.scrollOffset > 0
              : index < list.indexOf(first);
          (isAbove ? above : below).add((index, node));
        case null:
          placed.add(node);
      }
    }
    for (final kept in [above, below]) {
      mergeSort(kept, compare: (a, b) => a.$1.compareTo(b.$1));
    }
    return [
      for (final (_, node) in above) node,
      ...super.sortDescendants(placed, currentNode),
      for (final (_, node) in below) node,
    ];
  }

  /// The list that keeps [node] out of sight, and which of its children that is in.
  static (RenderSliverMultiBoxAdaptor, int)? _keptIn(FocusNode node) {
    for (var box = node.context?.findRenderObject(); box != null; box = box.parent) {
      if ((box.parentData, box.parent) case (
        SliverMultiBoxAdaptorParentData(keptAlive: true, :final index?),
        final RenderSliverMultiBoxAdaptor list,
      )) {
        return (list, index);
      }
    }
    return null;
  }
}

/// The button that leads back, at the top left of every page that has a page before it. Messages
/// stay below it.
class WayBack extends StatelessWidget {
  const WayBack(this.onTap, {super.key});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KeepClear(
    child: RoundButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: onTap),
  );
}

/// Page margins for a sliver.
class PageSliver extends StatelessWidget {
  const PageSliver({super.key, required this.child, this.top = Gap.s, this.bottom = 0});

  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, box) {
      final side = pageInset(box.crossAxisExtent);
      return SliverPadding(padding: EdgeInsets.fromLTRB(side, top, side, bottom), sliver: child);
    },
  );
}

/// The top of an [AppPage]: the way back, the actions, and the title, which gets smaller and moves
/// up between them as the page scrolls.
class _TitleBar extends SliverPersistentHeaderDelegate {
  _TitleBar({
    required this.title,
    required this.subtitle,
    required this.actions,
    required this.back,
    required this.top,
    required this.width,
    required this.scaler,
    required this.pal,
    required this.style,
    required this.small,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final VoidCallback? back;
  final double top;
  final double width;
  final TextScaler scaler;
  final Pal pal;
  final TextStyle style;
  final TextStyle small;

  static const _bar = 60.0;

  double get _titleHeight => scaler.scale(style.fontSize!) * 1.2;

  late final _titleStyle = style.copyWith(fontSize: scaler.scale(style.fontSize!));

  late final _subtitleStyle = small.copyWith(
    color: pal.muted,
    fontSize: scaler.scale(small.fontSize!),
  );

  /// How wide the title would like to be.
  late final double _titleWidth = _measure(title, _titleStyle, 1, double.infinity).width + 1;

  /// Room at the right of an open title, which stands beside the actions without a back button.
  double get _openRight => pageInset(width) + (back == null ? actions.length * 52 : 0);

  late final Size _subtitleSize = subtitle == null
      ? Size.zero
      : _measure(subtitle!, _subtitleStyle, 2, width - pageInset(width) - _openRight);

  static Size _measure(String text, TextStyle style, int lines, double width) {
    final words = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: lines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1, width));
    final size = words.size;
    words.dispose();
    return size;
  }

  /// How far the page scrolls until the title is all in the bar. With a back button the open
  /// title has a second row.
  double get fold =>
      (back == null || title.isEmpty ? 6 : _titleHeight + 10) +
      (subtitle == null ? 0 : _subtitleSize.height + 4);

  @override
  double get minExtent => top + _bar;
  @override
  double get maxExtent => minExtent + fold;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / fold).clamp(0.0, 1.0);
    final secondRow = back != null;
    // The title shrinks by scaling, not by changing font size, so it moves smoothly.
    final shrink = lerpDouble(1, 0.7, t)!;
    final restTop = secondRow ? top + _bar + 2 : top + (_bar - _titleHeight) / 2 + 4;
    final barTop = top + (_bar - _titleHeight * 0.7) / 2;
    return LayoutBuilder(
      builder: (context, box) {
        final side = pageInset(box.maxWidth);
        final left = lerpDouble(side, secondRow ? math.max(side, 68) : side, t)!;
        final right = lerpDouble(_openRight, side + actions.length * 52, t)!;
        final room = math.max(1.0, box.maxWidth - left - right);
        // A long title gets smaller before it loses letters, but never hard to read.
        final scale = math.min(shrink, math.max(room / _titleWidth, 18 / _titleStyle.fontSize!));
        return Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: pal.bg,
                  border: Border(
                    bottom: BorderSide(color: pal.line.withValues(alpha: t > 0.95 ? 0.9 : 0)),
                  ),
                ),
              ),
            ),
            Positioned(
              left: left,
              right: right,
              top: lerpDouble(restTop, barTop, t),
              child: MediaQuery.withNoTextScaling(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TitleWords(
                      title,
                      style: _titleStyle,
                      height: _titleHeight,
                      scale: scale,
                      drop: (shrink - scale) * _titleHeight / 2,
                      // Scaled down, the title has room for more letters than its box.
                      room: room / scale,
                    ),
                    if (subtitle != null)
                      Opacity(
                        opacity: (1 - t * 2.4).clamp(0, 1),
                        // Keeps its lines while the title moves aside.
                        child: SizedBox(
                          height: _subtitleSize.height,
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            minWidth: 0,
                            maxWidth: math.max(1, width - side - _openRight),
                            child: Text(
                              subtitle!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _subtitleStyle,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (back != null)
              Positioned(left: math.max(12, side - 8), top: top + 6, child: WayBack(back!)),
            if (actions.isNotEmpty)
              Positioned(
                right: math.max(12, side - 8),
                top: top + 6,
                child: Row(spacing: 4, children: actions),
              ),
          ],
        );
      },
    );
  }

  @override
  bool shouldRebuild(_TitleBar old) => true;
}

/// The words of the title. When a page changes them, the old ones go to the left before the new
/// ones come from the right, the way the steps of a job go.
class _TitleWords extends StatefulWidget {
  const _TitleWords(
    this.title, {
    required this.style,
    required this.height,
    required this.scale,
    required this.drop,
    required this.room,
  });

  final String title;
  final TextStyle style;
  final double height;
  final double scale;

  /// How far a title that had to get smaller moves down to stay in the middle.
  final double drop;
  final double room;

  @override
  State<_TitleWords> createState() => _TitleWordsState();
}

class _TitleWordsState extends State<_TitleWords> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: Motion.base, value: 1);
  _TitleWords? _before;

  static const _gone = Interval(0, 0.34, curve: Motion.exit);
  static const _come = Interval(0.34, 1, curve: Motion.out);

  @override
  void didUpdateWidget(_TitleWords old) {
    super.didUpdateWidget(old);
    if (old.title == widget.title || old.title.isEmpty || Motion.reduced(context)) return;
    // Changing again before the last one could be read, the first one is still on its way out.
    if (_turn.value < _come.begin) return;
    _before = old;
    _turn.forward(from: 0);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _turn,
    builder: (context, child) {
      final t = _turn.value, gone = _gone.transform(t), come = _come.transform(t);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (_before case final before? when gone < 1)
            Positioned.fill(
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: 1 - gone,
                  child: Transform.translate(offset: Offset(-12 * gone, 0), child: _words(before)),
                ),
              ),
            ),
          Opacity(
            opacity: come,
            alwaysIncludeSemantics: true,
            child: Transform.translate(offset: Offset(20 * (1 - come), 0), child: child),
          ),
        ],
      );
    },
    child: _words(widget),
  );

  static Widget _words(_TitleWords it) => Transform.translate(
    offset: Offset(0, it.drop),
    child: Transform.scale(
      scale: it.scale,
      alignment: Alignment.topLeft,
      child: SizedBox(
        height: it.height,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 0,
          maxWidth: it.room,
          child: Semantics(
            header: true,
            child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: it.style),
          ),
        ),
      ),
    ),
  );
}

/// A round icon button for bars and corners.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.ink,
    this.badge = 0,
    this.badgeWords,
  });

  final IconData icon;

  /// Read by screen readers and shown on a long press.
  final String label;

  /// Null disables it and turns the icon grey.
  final VoidCallback? onTap;

  /// Of the circle. Null uses the colour of cards.
  final Color? color;

  /// Of the icon. Null uses the colour of text.
  final Color? ink;

  /// Things waiting behind this button. Zero hides it.
  final int badge;

  /// What the badge says to a screen reader. "3 new" unless it counts something else, such as
  /// "3 items".
  final String? badgeWords;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        depth: 0.9,
        shape: const CircleBorder(),
        label: [label, if (badge > 0 || badgeWords != null) badgeWords ?? '$badge new'].join(', '),
        child: SizedBox.square(
          dimension: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  shape: CircleBorder(side: BorderSide(color: pal.line)),
                  color: color ?? pal.surface,
                ),
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    icon,
                    size: 22,
                    color: onTap == null ? pal.muted.withValues(alpha: 0.5) : ink ?? pal.ink,
                  ),
                ),
              ),
              if (badge > 0)
                Positioned(
                  top: 1,
                  right: 1,
                  child: Container(
                    height: 18,
                    constraints: const BoxConstraints(minWidth: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: pal.accent,
                      shape: StadiumBorder(side: BorderSide(color: pal.bg, width: 1.5)),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      textScaler: TextScaler.noScaling,
                      style: numberStyle(10, color: pal.onAccent),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps a place for the main action. What the page opens with is there at once; later one rises
/// from the edge, and one that is no longer wanted sinks below it before the next one comes.
class PageFoot extends StatefulWidget {
  const PageFoot(this.action, {super.key});

  /// Null while there is nothing to do.
  final Widget? action;

  @override
  State<PageFoot> createState() => _PageFootState();
}

class _PageFootState extends State<PageFoot> with SingleTickerProviderStateMixin {
  Widget? _action;
  late final AnimationController _run;
  late final CurvedAnimation _up;

  @override
  void initState() {
    super.initState();
    _action = widget.action;
    _run = AnimationController(
      vsync: this,
      duration: Motion.base,
      reverseDuration: Motion.quick,
      value: _action == null ? 0 : 1,
    )..addStatusListener(_onStatus);
    _up = CurvedAnimation(parent: _run, curve: Motion.out, reverseCurve: Motion.exit.flipped);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed) return;
    setState(() => _action = widget.action);
    if (_action != null) _run.forward();
  }

  /// Whether what is on the screen has to go before what the page wants now can come.
  bool get _leaves {
    final now = _action, next = widget.action;
    return now != null && (next == null || !Widget.canUpdate(now, next));
  }

  @override
  void didUpdateWidget(PageFoot old) {
    super.didUpdateWidget(old);
    if (Motion.reduced(context)) {
      _action = widget.action;
      _run.value = _action == null ? 0 : 1;
    } else if (_leaves) {
      _run.reverse();
    } else if (widget.action != null) {
      _action = widget.action;
      _run.forward();
    }
  }

  @override
  void dispose() {
    _up.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Without an action the page still has to end above the edge of the phone or the tabs.
    final edge = SizedBox(height: MediaQuery.paddingOf(context).bottom);
    final action = _action;
    if (action == null) return ButtonGround(child: edge);
    final bar = IgnorePointer(
      ignoring: _leaves,
      child: ExcludeSemantics(
        excluding: _leaves,
        child: PinnedBar(child: action),
      ),
    );
    return ButtonGround(
      child: AnimatedBuilder(
        animation: _up,
        builder: (context, child) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: edge.height!),
          child: Align(alignment: Alignment.topCenter, heightFactor: _up.value, child: child),
        ),
        child: bar,
      ),
    );
  }
}

/// Holds the main action at the bottom of a page, above the bar of the tabs if there is one.
/// Content fades out behind it.
class PinnedBar extends StatelessWidget {
  const PinnedBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context), keyboard = media.viewInsets.bottom;
    final rest = [media.viewPadding.bottom, media.padding.bottom, 12.0].reduce(math.max);
    // The bar of the tabs is a neighbour that it must not touch.
    final gap = media.padding.bottom > media.viewPadding.bottom ? Gap.m : 4;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: CustomPaint(
        painter: _FadeOut(context.pal.bg),
        child: LayoutBuilder(
          builder: (context, box) {
            final side = pageInset(box.maxWidth);
            return Padding(
              padding: EdgeInsets.fromLTRB(side, 22, side, keyboard > 0 ? 12 : rest + gap),
              child: child,
            );
          },
        ),
      ),
    );
  }
}

/// Calm ground at the lower end of a page for the phone's own row of buttons, which would be lost
/// among words and pictures. The page fades out above it.
///
/// Phones that are steered with gestures only have a thin line there and get nothing.
class ButtonGround extends StatelessWidget {
  const ButtonGround({super.key, this.height, this.fade = 16, this.child});

  /// For a place that wants the ground on every phone. Null for as much as the buttons take.
  final double? height;

  /// How far above the ground the page begins to fade.
  final double fade;
  final Widget? child;

  /// How much of the page the buttons take, less what a keyboard already covers. The line for
  /// gestures takes 34 at most.
  static double heightOf(BuildContext context) {
    final row = MediaQuery.viewPaddingOf(context).bottom;
    return row > 40 ? math.max(0, row - MediaQuery.viewInsetsOf(context).bottom) : 0;
  }

  @override
  Widget build(BuildContext context) {
    final row = height ?? heightOf(context);
    return CustomPaint(
      painter: row == 0 ? null : _FadeOut(context.pal.bg, over: fade, height: row + fade),
      child: child,
    );
  }
}

/// From nothing to the colour of the page, over the first few pixels.
class _FadeOut extends CustomPainter {
  const _FadeOut(this.color, {this.over = 32, this.height});

  final Color color;
  final double over;

  /// Counts from the lower end, and touches go through. Null for all there is.
  final double? height;

  @override
  void paint(Canvas canvas, Size size) {
    final top = height == null ? 0.0 : size.height - height!;
    canvas.drawRect(
      Rect.fromLTRB(0, top, size.width, size.height),
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, top + over), [
          color.withValues(alpha: 0),
          color,
        ]),
    );
  }

  @override
  bool? hitTest(Offset position) => height == null ? null : false;

  @override
  bool shouldRepaint(_FadeOut old) =>
      old.color != color || old.over != over || old.height != height;
}
