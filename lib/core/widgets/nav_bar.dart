import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'empty.dart' show wholeWords;
import 'motion.dart';
import 'page.dart';

/// One tab in the [CapsuleNavBar].
@immutable
final class NavItem {
  const NavItem(this.icon, this.active, this.label, {this.badge = 0});

  final IconData icon;

  /// The filled version, shown on the current tab.
  final IconData active;
  final String label;

  /// Things waiting on this tab. Zero hides it.
  final int badge;
}

/// The floating tab bar. The marker is a capsule: its front races to the new tab, its
/// tail catches up, and for that moment you see both of its colours.
class CapsuleNavBar extends StatefulWidget {
  const CapsuleNavBar({super.key, required this.items, required this.index, required this.onTap});

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  static const double height = 72;

  /// Room a scrolling page should leave at the bottom so nothing hides behind the bar.
  static double clearance(BuildContext context) =>
      height + math.max(MediaQuery.viewPaddingOf(context).bottom, 12) + 20;

  @override
  State<CapsuleNavBar> createState() => _CapsuleNavBarState();
}

class _CapsuleNavBarState extends State<CapsuleNavBar> with TickerProviderStateMixin {
  // Both ends of the marker, measured in tabs.
  late final _left = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  late final _right = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  bool _rightwards = true;

  static final _front = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 260),
    bounce: 0.12,
  );
  static final _tail = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 460),
    bounce: 0.24,
  );

  @override
  void didUpdateWidget(CapsuleNavBar old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    final to = widget.index.toDouble();
    if (Motion.reduced(context)) {
      _left.value = _right.value = to;
      return;
    }
    _rightwards = widget.index > old.index;
    void send(AnimationController end, SpringDescription spring) =>
        end.animateWith(SpringSimulation(spring, end.value, to, end.velocity, snapToEnd: true));
    send(_left, _rightwards ? _tail : _front);
    send(_right, _rightwards ? _front : _tail);
  }

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  /// All names are equally large, and small enough that the longest one keeps clear of its
  /// neighbours on a tab of this [width].
  TextScaler _namesOn(BuildContext context, double width) => wholeWords(
    context,
    [for (final item in widget.items) item.label.replaceAll(' ', '\u00a0')].join(' '),
    style: context.text.labelSmall!,
    room: width - 8,
    most: 1.25,
  );

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final below = math.max(MediaQuery.viewPaddingOf(context).bottom, 12.0);
    // A page ends behind the tabs. Otherwise slices of its words would look out below them.
    return ButtonGround(
      height: below,
      fade: CapsuleNavBar.height / 2,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, below),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(CapsuleNavBar.height / 2),
                border: Border.all(color: pal.line.withValues(alpha: 0.7)),
                boxShadow: pal.lift,
              ),
              child: SizedBox(
                height: CapsuleNavBar.height,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: CustomPaint(
                    painter: _MarkerPainter(
                      left: _left,
                      right: _right,
                      rightwards: () => _rightwards,
                      count: widget.items.length,
                      a: pal.primary,
                      b: pal.accent,
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final names = _namesOn(context, box.maxWidth / widget.items.length);
                        return Row(
                          children: [
                            for (final (i, item) in widget.items.indexed)
                              Expanded(
                                child: _Tab(
                                  item: item,
                                  names: names,
                                  selected: i == widget.index,
                                  onTap: () {
                                    if (i != widget.index) Haptics.tick();
                                    widget.onTap(i);
                                  },
                                ),
                              ),
                          ],
                        );
                      },
                    ),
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

class _Tab extends StatelessWidget {
  const _Tab({
    required this.item,
    required this.names,
    required this.selected,
    required this.onTap,
  });

  final NavItem item;

  /// The size of the name, the same on all tabs.
  final TextScaler names;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.badge > 0 ? '${item.label}, ${item.badge} waiting' : item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkResponse(
        onTap: onTap,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: _MarkerPainter.thickness,
              child: Springy(
                target: selected ? 1 : 0,
                spring: Motion.bouncy,
                builder: (context, t, _) => Transform.scale(
                  scale: 1 + 0.08 * t,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        selected ? item.active : item.icon,
                        size: 24,
                        color: Color.lerp(pal.muted, pal.onPrimary, t.clamp(0, 1)),
                      ),
                      if (item.badge > 0)
                        Positioned(top: 0, left: 24, child: _Badge(count: item.badge)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: Motion.quick,
              style: context.text.labelSmall!.copyWith(color: selected ? pal.ink : pal.muted),
              // A little smaller is easier to read than a word that is cut off.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(item.label, maxLines: 1, textScaler: names),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: ShapeDecoration(
        color: pal.accent,
        shape: StadiumBorder(side: BorderSide(color: pal.surface, width: 1.5)),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        textScaler: TextScaler.noScaling,
        style: numberStyle(10, color: pal.onAccent),
      ),
    );
  }
}

/// The capsule behind the icon of the current tab. [left] and [right] are its two ends, measured in
/// tabs. While it is longer than at rest, the part that hangs back shows the second colour.
class _MarkerPainter extends CustomPainter {
  _MarkerPainter({
    required this.left,
    required this.right,
    required this.rightwards,
    required this.count,
    required this.a,
    required this.b,
  }) : super(repaint: Listenable.merge([left, right]));

  static const thickness = 34.0;
  static const _rest = 62.0;

  final Animation<double> left, right;
  final bool Function() rightwards;
  final int count;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / count;
    final wide = math.min(_rest, slot - 4);
    // Matches the icon row in _Tab: icon, 4 gap, one line of label.
    final top = (size.height - thickness - 4 - 14) / 2;
    final x0 = (left.value + 0.5) * slot - wide / 2;
    final x1 = (right.value + 0.5) * slot + wide / 2;
    final body = Rect.fromLTRB(math.min(x0, x1 - wide * 0.8), top, x1, top + thickness);
    final shape = RRect.fromRectAndRadius(body, const Radius.circular(thickness / 2));
    canvas.drawRRect(shape, Paint()..color = a);
    final stretch = body.width - wide;
    if (stretch <= 1) return;
    final tail = rightwards()
        ? Rect.fromLTRB(body.left, body.top, body.left + stretch, body.bottom)
        : Rect.fromLTRB(body.right - stretch, body.top, body.right, body.bottom);
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(tail, Paint()..color = b)
      ..restore();
  }

  @override
  bool shouldRepaint(_MarkerPainter old) => a != old.a || b != old.b || count != old.count;
}
