import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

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

  /// One quiet line under the title. Fades away on scroll.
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
      body: Builder(
        builder: (context) => CustomScrollView(
          controller: controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _TitleBar(
                title: title,
                subtitle: subtitle,
                actions: actions,
                back: canPop ? onBack ?? () => Navigator.maybePop(context) : null,
                top: MediaQuery.paddingOf(context).top,
                scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
                pal: pal,
                style: context.text.headlineLarge!,
                small: context.text.bodyMedium!,
              ),
            ),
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
            SliverToBoxAdapter(
              child: SizedBox(height: MediaQuery.paddingOf(context).bottom + Gap.xl),
            ),
          ],
        ),
      ),
    );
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
  final TextScaler scaler;
  final Pal pal;
  final TextStyle style;
  final TextStyle small;

  static const _bar = 60.0;

  double get _titleHeight => scaler.scale(style.fontSize!) * 1.2;

  late final _titleStyle = style.copyWith(fontSize: scaler.scale(style.fontSize!));

  /// How wide the title would like to be.
  late final double _titleWidth = () {
    final words = TextPainter(
      text: TextSpan(text: title, style: _titleStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = words.width;
    words.dispose();
    return width + 1;
  }();

  /// Pages with a back button start their title on a second row.
  double get _extra =>
      (back == null || title.isEmpty ? 6 : _titleHeight + 10) +
      (subtitle == null ? 0 : scaler.scale(small.fontSize!) * 1.42 + 4);

  @override
  double get minExtent => top + _bar;
  @override
  double get maxExtent => minExtent + _extra;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / _extra).clamp(0.0, 1.0);
    final secondRow = back != null;
    // The title shrinks by scaling, not by changing font size, so it moves smoothly.
    final shrink = lerpDouble(1, 0.7, t)!;
    final restTop = secondRow ? top + _bar + 2 : top + (_bar - _titleHeight) / 2 + 4;
    final barTop = top + (_bar - _titleHeight * 0.7) / 2;
    return LayoutBuilder(
      builder: (context, box) {
        final side = pageInset(box.maxWidth);
        final left = lerpDouble(side, secondRow ? math.max(side, 68) : side, t)!;
        final right = lerpDouble(
          secondRow ? side : side + actions.length * 52,
          side + actions.length * 52,
          t,
        )!;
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
                        child: Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small.copyWith(
                            color: pal.muted,
                            fontSize: scaler.scale(small.fontSize!),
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
  });

  final IconData icon;

  /// Read by screen readers and shown on a long press.
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final Color? ink;

  /// Things waiting behind this button. Zero hides it.
  final int badge;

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
        label: badge > 0 ? '$label, $badge new' : label,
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
                  child: Icon(icon, size: 22, color: ink ?? pal.ink),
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

/// Holds the main action at the bottom of a page. Content fades out behind it.
class PinnedBar extends StatelessWidget {
  const PinnedBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bg = context.pal.bg;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final rest = math.max(MediaQuery.viewPaddingOf(context).bottom, 12.0);
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.32],
            colors: [bg.withValues(alpha: 0), bg],
          ),
        ),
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
