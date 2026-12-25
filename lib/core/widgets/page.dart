import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';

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

  /// Pinned above the keyboard and the home indicator. Usually a CapsuleButton.
  final Widget? bottom;
  final ScrollController? controller;

  /// Replaces going back, for example to ask about unsaved changes.
  final VoidCallback? onBack;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final canPop = onBack != null || (ModalRoute.canPopOf(context) ?? false);
    return Scaffold(
      backgroundColor: pal.bg,
      extendBody: true,
      bottomNavigationBar: bottom == null ? null : PinnedBar(child: bottom!),
      body: LayoutBuilder(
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
                          separatorBuilder: (_, _) => SizedBox(height: gap),
                          itemBuilder: (_, i) => children[i],
                        ),
                      ),
                    ],
                SliverLayoutBuilder(
                  builder: (context, box) {
                    final over = box.precedingScrollExtent + below - box.viewportMainAxisExtent;
                    // A page that is only just too long gets room to tuck its title away.
                    final more = over > 0 ? math.max(0.0, bar.fold - over) : 0.0;
                    return SliverToBoxAdapter(child: SizedBox(height: below + more));
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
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
                    Transform.translate(
                      offset: Offset(0, (shrink - scale) * _titleHeight / 2),
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment.topLeft,
                        // Scaled down, the title has room for more letters than its box.
                        child: SizedBox(
                          height: _titleHeight,
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            minWidth: 0,
                            maxWidth: room / scale,
                            child: Semantics(
                              header: true,
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _titleStyle,
                              ),
                            ),
                          ),
                        ),
                      ),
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
              Positioned(
                left: math.max(12, side - 8),
                top: top + 6,
                child: RoundButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: back),
              ),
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
  final VoidCallback? onTap;
  final Color? color;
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

/// Holds the main action at the bottom of a page, above the bar of the tabs if there is one.
/// Content fades out behind it.
class PinnedBar extends StatelessWidget {
  const PinnedBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context), keyboard = media.viewInsets.bottom;
    final rest = [media.viewPadding.bottom, media.padding.bottom, 12.0].reduce(math.max);
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: CustomPaint(
        painter: _FadeOut(context.pal.bg),
        child: LayoutBuilder(
          builder: (context, box) {
            final side = pageInset(box.maxWidth);
            return Padding(
              padding: EdgeInsets.fromLTRB(side, 22, side, keyboard > 0 ? 12 : rest + 4),
              child: child,
            );
          },
        ),
      ),
    );
  }
}

/// From nothing to the colour of the page, over the first few pixels.
class _FadeOut extends CustomPainter {
  const _FadeOut(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 32), [
        color.withValues(alpha: 0),
        color,
      ]),
  );

  @override
  bool shouldRepaint(_FadeOut old) => old.color != color;
}
