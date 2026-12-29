// Controls for choosing between given answers: tabs, chips, the on and off switch and the stars.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';
import 'panel.dart';
import 'pressable.dart';
import 'toast.dart';

/// One option in [CapsuleTabs] or [ChoiceChips].
@immutable
final class Choice<T> {
  const Choice(this.value, this.label, {this.icon, this.art, this.badge, this.off = false});

  final T value;
  final String label;
  final IconData? icon;

  /// A small picture in front of the words of a chip. It brings its own size.
  final Widget? art;

  /// A live count, such as orders waiting. Pops when it changes. Zero hides it.
  final int? badge;

  /// A chip that is only there to say why it cannot be chosen, such as "Tomorrow, closed".
  final bool off;

  String get _spoken => (badge ?? 0) == 0 ? label : '$label, $badge';
}

/// Switches between 2 to 4 views of the same thing. The marker is a capsule: its front
/// races to the new tab, its tail catches up, and for that moment you see both colours.
///
/// The tabs share the width by the length of their words. When large text needs more room
/// than there is, the bar scrolls.
///
/// ```dart
/// CapsuleTabs(
///   options: [
///     Choice(_Stage.fresh, 'New', badge: fresh.length),
///     Choice(_Stage.packing, 'Packing', badge: packing.length),
///   ],
///   value: _stage,
///   onChanged: (stage) => setState(() => _stage = stage),
/// )
/// ```
class CapsuleTabs<T> extends StatefulWidget {
  const CapsuleTabs({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<Choice<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  State<CapsuleTabs<T>> createState() => _CapsuleTabsState<T>();
}

class _CapsuleTabsState<T> extends State<CapsuleTabs<T>> with TickerProviderStateMixin {
  static const _inset = 4.0;

  late final _ends = _Ends(this, _index.toDouble());
  final _scroll = ScrollController();

  /// Where the tabs meet, from the left edge of the first to the right edge of the last.
  List<double> _edges = const [];
  (double room, TextScaler scaler)? _fit;
  int? _pressed;

  int get _index => math.max(widget.options.indexWhere((o) => o.value == widget.value), 0);

  @override
  void didUpdateWidget(CapsuleTabs<T> old) {
    super.didUpdateWidget(old);
    if (_index == _ends.target) return;
    _ends.go(_index.toDouble(), still: Motion.reduced(context));
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(Motion.base));
  }

  @override
  void dispose() {
    _ends.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the current tab to the middle when the bar is too long to show all of them.
  void _reveal(Duration duration) {
    if (!mounted || !_scroll.hasClients || _scroll.position.maxScrollExtent == 0) return;
    final position = _scroll.position;
    final middle = (_edges[_index] + _edges[_index + 1]) / 2 + _inset;
    final to = (middle - position.viewportDimension / 2).clamp(0.0, position.maxScrollExtent);
    if (duration == Duration.zero || Motion.reduced(context)) {
      position.jumpTo(to);
    } else {
      unawaited(position.animateTo(to, duration: duration, curve: Motion.out));
    }
  }

  void _tap(T value) {
    if (value == widget.value) return;
    Haptics.tick();
    widget.onChanged(value);
  }

  /// Every tab gets room for its words. What is left is shared, evenly if that works out.
  List<double> _share(List<double> words, double room) {
    final n = words.length, longest = words.reduce(math.max);
    final spare = room - words.reduce((a, b) => a + b);
    final slots = longest * n <= room
        ? List.filled(n, room / n)
        : [for (final w in words) w + math.max(spare, 0) / n];
    return [for (var i = 0; i <= n; i++) slots.take(i).fold<double>(0, (sum, slot) => sum + slot)];
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.options.length > 3 ? context.text.labelMedium! : context.text.labelLarge!;
    return DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.sunken),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(100),
        child: LayoutBuilder(
          builder: (context, box) {
            final many = widget.options.length;
            List<double> measure({required bool icons}) => [
              for (final o in widget.options) _Words.widthOf(context, o, style, icon: icons),
            ];
            double sum(List<double> widths) => widths.reduce((a, b) => a + b);
            // Where there is little room the words come closer together. Then the pictures in front
            // of them go, and then all words get a little smaller. The large letters of the settings
            // can give up what they have gained. Only after that the bar scrolls.
            final full = measure(icons: true);
            final icons =
                !box.hasBoundedWidth || sum(full) + 12 * many <= box.maxWidth - _inset * 2;
            final words = icons ? full : measure(icons: false), wanted = sum(words);
            final room = box.hasBoundedWidth ? box.maxWidth - _inset * 2 : wanted + 24 * many;
            final air = ((room - wanted) / many).clamp(12.0, 24.0);
            final least = math.min(0.86, 0.96 / math.min(context.letters, 1.42));
            final shrink = ((room - air * many) / wanted).clamp(least, 1.0);
            final edges = _share([for (final w in words) w * shrink + air], room);
            // The same list as before means nothing has to move.
            if (!listEquals(edges, _edges)) _edges = edges;
            final fit = (room, MediaQuery.textScalerOf(context));
            if (fit != _fit) {
              _fit = fit;
              WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(Duration.zero));
            }
            return SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: _edges.last > room + 1 ? null : const NeverScrollableScrollPhysics(),
              child: TweenAnimationBuilder(
                // Neighbours make way when a count gets longer, but not when the phone turns.
                key: ValueKey(fit),
                tween: _EdgesTween(end: _edges),
                duration: Motion.reduced(context) ? Duration.zero : Motion.base,
                curve: Motion.out,
                builder: (context, edges, _) => _bar(
                  context,
                  edges,
                  style.copyWith(fontSize: style.fontSize! * shrink),
                  shrink: shrink,
                  icons: icons,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    List<double> edges,
    TextStyle style, {
    required double shrink,
    required bool icons,
  }) {
    final pal = context.pal;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;

    Widget row(Widget Function(int i, Choice<T> option) build) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, option) in widget.options.indexed)
          SizedBox(width: edges[i + 1] - edges[i], child: build(i, option)),
      ],
    );
    // The same words three times over, so they change colour right at the marker's edge.
    Widget words(Color ink) => row(
      (i, option) => Springy(
        target: i == _pressed ? 0.92 : 1,
        builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _Words(option, ink: ink, style: style, shrink: shrink, icon: icons),
          ),
        ),
      ),
    );
    Widget half(Color color, Color ink, {required bool tail}) => ClipRect(
      clipper: _HalfClip(_ends, edges, tail: tail),
      child: ColoredBox(color: color, child: words(ink)),
    );

    return RepaintBoundary(
      child: SizedBox(
        width: edges.last + _inset * 2,
        height: math.max(48, line + 28),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.all(_inset),
              child: ExcludeSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    words(pal.muted),
                    ClipRRect(
                      clipper: _MarkerClip(_ends, edges),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          half(pal.primary, pal.onPrimary, tail: false),
                          half(pal.accent, pal.onAccent, tail: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _inset),
              child: row(
                (i, option) => Listener(
                  onPointerDown: (_) => setState(() => _pressed = i),
                  onPointerUp: (_) => setState(() => _pressed = null),
                  onPointerCancel: (_) => setState(() => _pressed = null),
                  child: Pressable(
                    onTap: () => _tap(option.value),
                    label: option._spoken,
                    selected: i == _index,
                    haptic: false,
                    shape: const StadiumBorder(),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EdgesTween extends Tween<List<double>> {
  _EdgesTween({super.end});

  @override
  List<double> lerp(double t) => begin!.length != end!.length
      ? end!
      : [for (final (i, to) in end!.indexed) lerpDouble(begin![i], to, t)!];
}

/// The two ends of something that travels. The front one races and the other catches up,
/// so it stretches on the way.
class _Ends {
  _Ends(TickerProvider vsync, this.target)
    : left = AnimationController.unbounded(vsync: vsync, value: target),
      right = AnimationController.unbounded(vsync: vsync, value: target);

  final AnimationController left, right;
  double target;
  bool rightwards = true;

  static final _front = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 260),
    bounce: 0.12,
  );
  static final _tail = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 460),
    bounce: 0.24,
  );

  late final Listenable moving = Listenable.merge([left, right]);

  /// Done when both ends are there. Never, when it is sent somewhere else on the way.
  Future<void> go(double to, {required bool still}) {
    target = to;
    if (still) {
      left.value = right.value = to;
      return Future.value();
    }
    rightwards = to > (left.value + right.value) / 2;
    TickerFuture send(AnimationController end, SpringDescription spring) =>
        end.animateWith(SpringSimulation(spring, end.value, to, end.velocity, snapToEnd: true));
    return Future.wait([
      send(left, rightwards ? _tail : _front),
      send(right, rightwards ? _front : _tail),
    ]);
  }

  void dispose() {
    left.dispose();
    right.dispose();
  }
}

/// Where the marker is, measured along the tabs in [edges].
mixin _OnTabs {
  _Ends get ends;
  List<double> get edges;

  /// The left or right edge of a place that may lie between two tabs or past the last one.
  double _edge(double place, int side) {
    final last = edges.length - 2;
    final i = place.floor().clamp(0, last > 0 ? last - 1 : 0);
    final j = math.min(i + 1, last);
    return edges[i + side] + (edges[j + side] - edges[i + side]) * (place - i);
  }

  double get _from => _edge(ends.left.value, 0);
  double get _to => _edge(ends.right.value, 1);
}

class _MarkerClip extends CustomClipper<RRect> with _OnTabs {
  _MarkerClip(this.ends, this.edges) : super(reclip: ends.moving);

  @override
  final _Ends ends;
  @override
  final List<double> edges;

  @override
  RRect getClip(Size size) => RRect.fromLTRBR(
    // Never thinner than a dot, however fast someone taps back and forth.
    math.min(_from, _to - size.height),
    0,
    _to,
    size.height,
    Radius.circular(size.height / 2),
  );

  @override
  bool shouldReclip(_MarkerClip old) => edges != old.edges || ends != old.ends;
}

/// The marker without the part that has not caught up yet, or only that part: the [tail].
class _HalfClip extends CustomClipper<Rect> with _OnTabs {
  _HalfClip(this.ends, this.edges, {required this.tail}) : super(reclip: ends.moving);

  @override
  final _Ends ends;
  @override
  final List<double> edges;
  final bool tail;

  @override
  Rect getClip(Size size) {
    final right = ends.rightwards;
    final seam = right ? _edge(ends.right.value, 0) : _edge(ends.left.value, 1);
    final late = right ? seam - _from : _to - seam;
    if (late <= 1) return tail ? Rect.zero : Offset.zero & size;
    // The halves overlap by a hair, so nothing shines through between them.
    return tail == right
        ? Rect.fromLTRB(0, 0, tail ? seam : seam + 0.5, size.height)
        : Rect.fromLTRB(tail ? seam : seam - 0.5, 0, size.width, size.height);
  }

  @override
  bool shouldReclip(_HalfClip old) => edges != old.edges || ends != old.ends || tail != old.tail;
}

/// What an option says, all in one colour.
class _Words extends StatelessWidget {
  const _Words(
    this.option, {
    required this.ink,
    required this.style,
    this.shrink = 1,
    this.icon = true,
  });

  final Choice<Object?> option;
  final Color ink;
  final TextStyle style;

  /// How much smaller the words became to find room, already part of [style]. The count and the
  /// gaps follow, or they would eat up the air between the tabs.
  final double shrink;

  /// Whether the icon of the option is there, if it has one.
  final bool icon;

  static const _gap = 6.0;

  static TextScaler _scaler(BuildContext context) => MediaQuery.textScalerOf(context);

  /// The width this will take up, for sharing out room before it is built.
  static double widthOf(
    BuildContext context,
    Choice<Object?> option,
    TextStyle style, {
    bool icon = true,
  }) {
    final scaler = _scaler(context);
    final bold = MediaQuery.boldTextOf(context) ? FontWeight.bold : null;
    double measure(String text, TextStyle style) => TextPainter.computeWidth(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontWeight: bold),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    );
    return [
      if (icon && option.icon != null) scaler.scale(style.fontSize! * 1.25) + _gap,
      measure(option.label, style),
      if (option.badge case final badge? when badge > 0)
        _gap + _Count.widthFor(measure(_Count.write(badge), _Count.style), scaler),
    ].fold(0, (sum, part) => sum + part.ceilToDouble());
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon && option.icon != null) ...[
        Icon(option.icon, size: style.fontSize! * 1.25, color: ink, applyTextScaling: true),
        SizedBox(width: _gap * shrink),
      ],
      if (option.art case final art?) ...[art, SizedBox(width: _gap * shrink)],
      Flexible(
        child: Text(option.label, style: style.copyWith(color: ink)),
      ),
      if (option.badge case final badge?) _Count(badge, ink: ink, shrink: shrink),
    ],
  );
}

/// The number on an option. Pops when it changes, not when it first appears.
class _Count extends StatefulWidget {
  const _Count(this.count, {required this.ink, required this.shrink});

  final int count;
  final Color ink;

  /// How much smaller than usual it is, together with the word in front of it.
  final double shrink;

  static final style = numberStyle(11);

  static String write(int count) => count > 999 ? '999+' : '$count';

  static double widthFor(double digits, TextScaler scaler) =>
      math.max(digits + scaler.scale(11), scaler.scale(18));

  @override
  State<_Count> createState() => _CountState();
}

class _CountState extends State<_Count> {
  bool _changed = false;

  @override
  void didUpdateWidget(_Count old) {
    super.didUpdateWidget(old);
    if (widget.count != old.count) _changed = true;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.count == 0) return const SizedBox.shrink();
    final shrink = widget.shrink, scaler = MediaQuery.textScalerOf(context);
    final style = _Count.style;
    return Springy(
      key: ValueKey(widget.count),
      from: _changed ? 0.6 : null,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        margin: EdgeInsets.only(left: _Words._gap * shrink),
        height: scaler.scale(18) * shrink,
        constraints: BoxConstraints(minWidth: scaler.scale(18) * shrink),
        padding: EdgeInsets.symmetric(horizontal: scaler.scale(5.5) * shrink),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: widget.ink.withValues(alpha: 0.14),
        ),
        alignment: Alignment.center,
        child: Text(
          _Count.write(widget.count),
          maxLines: 1,
          style: style.copyWith(color: widget.ink, fontSize: style.fontSize! * shrink),
        ),
      ),
    );
  }
}

/// Options as small capsules, for filters, reasons and labels. The chosen one fills with
/// colour from the point where it was touched.
///
/// Pick one with [ChoiceChips.new] or any number with [ChoiceChips.multi]. On a page they
/// sit in one row that scrolls and runs on into the page margins. Inside a card or a
/// sheet use [wraps], which shows all of them at once.
///
/// ```dart
/// ChoiceChips(options: filters, value: _filter, onChanged: (f) => setState(() => _filter = f))
/// ChoiceChips.multi(options: days, values: _days, wraps: true, onChanged: _setDays)
/// ```
class ChoiceChips<T> extends StatefulWidget {
  /// Picks one. A null `value` means that nothing is chosen yet.
  const ChoiceChips({
    super.key,
    required this.options,
    required this._value,
    required ValueChanged<T>? onChanged,
    this.wraps = false,
  }) : _onPick = onChanged,
       _values = null,
       _onPickAny = null;

  /// [onChanged] gets a new set each time, never the one you passed in.
  const ChoiceChips.multi({
    super.key,
    required this.options,
    required Set<T> this._values,
    required ValueChanged<Set<T>>? onChanged,
    this.wraps = false,
  }) : _value = null,
       _onPick = null,
       _onPickAny = onChanged;

  final List<Choice<T>> options;

  /// Uses as many lines as it takes instead of one that scrolls.
  final bool wraps;

  final T? _value;
  final Set<T>? _values;

  /// Both null when disabled.
  final ValueChanged<T>? _onPick;
  final ValueChanged<Set<T>>? _onPickAny;

  bool _has(T value) => _values?.contains(value) ?? value == _value;

  @override
  State<ChoiceChips<T>> createState() => _ChoiceChipsState<T>();
}

class _ChoiceChipsState<T> extends State<ChoiceChips<T>> {
  final _scroll = ScrollController();
  final _chips = <Object?, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(Duration.zero));
  }

  @override
  void didUpdateWidget(ChoiceChips<T> old) {
    super.didUpdateWidget(old);
    if (widget._value == old._value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(Motion.base));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Slides the chosen chip to the middle, so its neighbours are in reach.
  void _reveal(Duration duration) {
    final chip = _chips[widget._value]?.currentContext?.findRenderObject();
    if (!mounted || chip == null || !_scroll.hasClients) return;
    unawaited(
      _scroll.position.ensureVisible(
        chip,
        alignment: 0.5,
        duration: Motion.reduced(context) ? Duration.zero : duration,
        curve: Motion.out,
      ),
    );
  }

  void _tap(T value) {
    if (widget._values case final values?) {
      Haptics.tick();
      final all = {...values};
      if (!all.remove(value)) all.add(value);
      widget._onPickAny!(all);
    } else if (value != widget._value) {
      Haptics.tick();
      widget._onPick!(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget._onPick != null || widget._onPickAny != null;
    final chips = [
      for (final option in widget.options)
        _Chip(
          key: _chips[option.value] ??= GlobalKey(),
          option: option,
          chosen: widget._has(option.value),
          onTap: on && !option.off ? () => _tap(option.value) : null,
        ),
    ];
    if (widget.wraps) return Wrap(spacing: Gap.s, children: chips);
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(spacing: Gap.s, children: chips),
    );
  }
}

class _Chip extends StatefulWidget {
  const _Chip({super.key, required this.option, required this.chosen, required this.onTap});

  final Choice<Object?> option;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  /// What the finger hits beyond what the eye sees.
  static const _margin = 4.0;

  Offset? _touch;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = widget.onTap != null;
    final (fill, onFill) = on ? (pal.primary, pal.onPrimary) : (pal.line, pal.muted);
    Widget face(Color color, Color ink, {Color? line}) => DecoratedBox(
      decoration: ShapeDecoration(
        // A capsule for one line, and a small card when long words need more.
        shape: RoundedRectangleBorder(
          borderRadius: Corner.large,
          side: line == null ? BorderSide.none : BorderSide(color: line),
        ),
        color: color,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: _Words(widget.option, ink: ink, style: context.text.titleSmall!),
        ),
      ),
    );
    return Listener(
      onPointerDown: (e) => _touch = e.localPosition.translate(0, -_margin),
      child: Pressable(
        onTap: widget.onTap,
        label: widget.option._spoken,
        selected: widget.chosen,
        haptic: false,
        depth: 0.94,
        shape: const RoundedRectangleBorder(borderRadius: Corner.large),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: _margin),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Springy(
              target: widget.chosen ? 1 : 0,
              builder: (context, t, _) {
                // The last bit is only the corners, which are round anyway.
                final full = t > 0.97;
                return Stack(
                  fit: StackFit.passthrough,
                  children: [
                    if (full)
                      face(fill, onFill)
                    else
                      face(on ? pal.surface : pal.sunken, on ? pal.ink : pal.muted, line: pal.line),
                    if (t > 0 && !full)
                      Positioned.fill(
                        child: ClipOval(clipper: _Spot(_touch, t), child: face(fill, onFill)),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A round hole that grows from [from] until it shows everything at [t] 1.
class _Spot extends CustomClipper<Rect> {
  const _Spot(this.from, this.t);

  /// Null for the middle.
  final Offset? from;
  final double t;

  @override
  Rect getClip(Size size) {
    final middle = from ?? size.center(Offset.zero);
    final reach = Offset(
      math.max(middle.dx, size.width - middle.dx),
      math.max(middle.dy, size.height - middle.dy),
    ).distance;
    return Rect.fromCircle(center: middle, radius: reach * t);
  }

  @override
  bool shouldReclip(_Spot old) => t != old.t || from != old.from;
}

/// An on and off switch. The thumb is one half of a capsule: it stretches as it crosses,
/// and clicks onto the other half when it is on. Tap it or drag it.
///
/// In a list of settings use [SwitchRow], which makes the whole line work.
class CapsuleSwitch extends StatefulWidget {
  const CapsuleSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.height = 34,
  });

  final bool value;

  /// Null disables it. The thumb crosses at once. It comes back when [value] has not
  /// followed by the time this is done, or when the returned future fails, which also says
  /// why in a toast.
  final FutureOr<void> Function(bool on)? onChanged;

  /// What it turns on, read aloud.
  final String label;

  /// The width follows. Larger for the one switch a screen is about.
  final double height;

  @override
  State<CapsuleSwitch> createState() => _CapsuleSwitchState();
}

class _CapsuleSwitchState extends State<CapsuleSwitch> with TickerProviderStateMixin {
  late final _ends = _Ends(this, widget.value ? 1 : 0)..left.addListener(_click);

  /// How far a finger has pulled it, from 0 to 1.
  double _pull = 0;

  /// Goes up with every touch, so an old answer cannot undo a newer one.
  int _asked = 0;
  bool _joined = true;
  bool _touched = false;

  double get _width => widget.height * 1.76;

  @override
  void didUpdateWidget(CapsuleSwitch old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) unawaited(_send(widget.value));
  }

  @override
  void dispose() {
    _ends.dispose();
    super.dispose();
  }

  Future<void> _send(bool on) => _ends.go(on ? 1 : 0, still: Motion.reduced(context));

  /// Away from where it is heading now, which may be ahead of [CapsuleSwitch.value].
  void _flip() => unawaited(_turn(_ends.target == 0));

  Future<void> _turn(bool on) async {
    final ask = ++_asked;
    _touched = on;
    final arrived = _send(on);
    if (on != widget.value) {
      try {
        await widget.onChanged!(on);
      } on Object catch (error) {
        if (mounted) showFault(context, error);
      }
    }
    await arrived;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && ask == _asked) unawaited(_send(widget.value));
  }

  /// You feel the halves meet, not only the tap that sent them.
  void _click() {
    final joined = _ends.left.value > 0.96;
    if (joined && !_joined && _touched) {
      _touched = false;
      Haptics.snap();
    }
    _joined = joined;
  }

  void _hold(DragStartDetails drag) =>
      _pull = ((_ends.left.value + _ends.right.value) / 2).clamp(0.0, 1.0);

  void _drag(DragUpdateDetails drag) {
    _pull = (_pull + drag.delta.dx / (_width / 2)).clamp(0.0, 1.0);
    // One end runs ahead of the finger and the other hangs back.
    _ends.left.value = math.pow(_pull, 1.5).toDouble();
    _ends.right.value = math.pow(_pull, 0.7).toDouble();
  }

  void _drop(DragEndDetails drag) {
    final speed = drag.primaryVelocity ?? 0;
    unawaited(_turn(speed.abs() > 250 ? speed > 0 : _pull > 0.5));
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onChanged != null;
    return MergeSemantics(
      child: Semantics(
        toggled: widget.value,
        child: GestureDetector(
          excludeFromSemantics: true,
          onHorizontalDragStart: on ? _hold : null,
          onHorizontalDragUpdate: on ? _drag : null,
          onHorizontalDragEnd: on ? _drop : null,
          child: Pressable(
            onTap: on ? _flip : null,
            label: widget.label,
            depth: 0.94,
            shape: const StadiumBorder(),
            child: SizedBox(
              width: math.max(_width, 48),
              height: math.max(widget.height, 48),
              child: Center(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(_width, widget.height),
                    painter: _SwitchPainter(ends: _ends, on: on, pal: context.pal),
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

/// The track, and the thumb that crosses it. All sizes are shares of the height.
///
/// Off, the thumb rests in the left half of an empty track. On its way it leaves the first colour
/// behind, takes on the second one and grows until it is one half of a capsule that fills the
/// track.
class _SwitchPainter extends CustomPainter {
  _SwitchPainter({required this.ends, required this.on, required this.pal})
    : super(repaint: ends.moving);

  final _Ends ends;
  final bool on;
  final Pal pal;

  static final _shade = Paint()..color = Colors.black.withValues(alpha: 0.1);

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final l = ends.left.value, r = ends.right.value;
    final joined = l.clamp(0.0, 1.0);
    final colour = ((l + r) / 2).clamp(0.0, 1.0);
    Color wash(Color color) => on ? color : Color.lerp(color, pal.surface, 0.6)!;
    final off = wash(Color.lerp(pal.line, pal.muted, 0.4)!);
    final a = wash(pal.primary), b = wash(pal.accent);
    final rest = pal.isDark ? wash(Color.lerp(pal.line, pal.ink, 0.72)!) : pal.surface;

    final track = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2));
    canvas
      ..save()
      ..clipRRect(track);
    if (joined < 1) {
      canvas
        ..drawColor(off, BlendMode.srcOver)
        // The rim throws a little shade into the empty track.
        ..drawPath(_outside(track, Offset(0, h * 0.08)), _shade);
    }

    // Resting in the track there is room around the thumb. Joined, it fills the track, and
    // a little more so that no edge shines through.
    final inset = lerpDouble(h * 0.095, -1, joined)!;
    final body = Rect.fromLTRB(
      lerpDouble(h * 0.095, w / 2, l)!,
      inset,
      lerpDouble(w / 2 + h * 0.095, w + 1, r)!,
      h - inset,
    );
    if (l > 0) {
      final other = Rect.fromLTRB(0, 0, body.left + body.height * 0.3 * (1 - joined) + 0.5, h);
      canvas
        ..save()
        ..clipRect(other)
        ..drawColor(a, BlendMode.srcOver)
        ..drawPath(_outside(track, Offset(0, -h * 0.12)), _shade);
      _gloss(canvas, h * 0.4, math.min(body.left - h * 0.14, w / 2 - h * 0.14), h, joined);
      canvas.restore();
    }

    final cap = body.height / 2, lip = h * 0.13 * (1 - joined);
    final thumb = RRect.fromRectAndCorners(
      body,
      topLeft: Radius.circular(lerpDouble(cap, lip, l.clamp(0, 1))!),
      bottomLeft: Radius.circular(lerpDouble(cap, lip, l.clamp(0, 1))!),
      topRight: Radius.circular(lerpDouble(h * 0.13, cap, r.clamp(0, 1))!),
      bottomRight: Radius.circular(lerpDouble(h * 0.13, cap, r.clamp(0, 1))!),
    );
    canvas
      ..clipRRect(thumb)
      ..drawColor(Color.lerp(rest, b, colour)!, BlendMode.srcOver)
      ..drawPath(_outside(thumb, Offset(0, -h * 0.12 - joined)), _shade);
    _gloss(canvas, body.left + h * 0.4 - h * 0.26 * l, body.right - h * 0.14 - h * 0.26 * r, h, 1);
    canvas.restore();
  }

  void _gloss(Canvas canvas, double from, double to, double h, double strength) {
    if (to <= from || !on) return;
    canvas.drawLine(
      Offset(from, h * 0.25),
      Offset(to, h * 0.25),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.42 * strength)
        ..strokeWidth = h * 0.09
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Everything that [shape] no longer covers when it is moved by [by].
  static Path _outside(RRect shape, Offset by) => Path()
    ..addRect(shape.outerRect.inflate(4))
    ..addRRect(shape.shift(by))
    ..fillType = PathFillType.evenOdd;

  @override
  bool shouldRepaint(_SwitchPainter old) => on != old.on || pal != old.pal || ends != old.ends;
}

/// One setting that is on or off, as a line in a [PanelGroup]. Tapping anywhere on the line
/// turns it.
///
/// ```dart
/// SwitchRow(
///   title: 'Vibration',
///   icon: Icons.vibration_rounded,
///   value: settings.haptics,
///   onChanged: (on) => change((s) => s.copyWith(haptics: on)),
/// )
/// ```
class SwitchRow extends StatefulWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Replaces [icon] with any small widget, such as an avatar.
  final Widget? leading;
  final bool value;

  /// Null disables it. See [CapsuleSwitch.onChanged].
  final FutureOr<void> Function(bool on)? onChanged;

  @override
  State<SwitchRow> createState() => _SwitchRowState();
}

class _SwitchRowState extends State<SwitchRow> {
  final _switch = GlobalKey<_CapsuleSwitchState>();

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      toggled: widget.value,
      enabled: widget.onChanged != null,
      child: PanelRow(
        title: widget.title,
        subtitle: widget.subtitle,
        icon: widget.icon,
        leading: widget.leading,
        enabled: widget.onChanged != null,
        onTap: widget.onChanged == null ? null : () => _switch.currentState!._flip(),
        // Read and reached as one line, but the switch itself can still be dragged.
        trailing: ExcludeFocus(
          child: ExcludeSemantics(
            child: CapsuleSwitch(
              key: _switch,
              value: widget.value,
              onChanged: widget.onChanged,
              label: widget.title,
            ),
          ),
        ),
      ),
    ),
  );
}

/// How well something is liked, in stars. With [count] it also says so in numbers.
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, this.size = 16, this.count});

  /// From 0 to 5. Stars fill in part.
  final double value;
  final double size;

  /// How many people rated it. Zero says that nobody has.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    if (count == 0) return Text('No ratings yet', style: context.text.bodySmall);
    final words = context.text.bodySmall!;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        '${_number(value)} out of 5 stars',
        if (count != null) count == 1 ? '1 rating' : '$count ratings',
      ].join(', '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: Size(size * 5 + size * 0.14 * 4, size),
            painter: _StarsPainter(value: value, on: _litStar(pal), off: _unlitStar(pal)),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text(
              _number(value),
              style: numberStyle(words.fontSize! - 0.5, weight: FontWeight.w600, color: pal.ink),
            ),
            Flexible(
              child: Text(' ($count)', maxLines: 1, overflow: TextOverflow.fade, style: words),
            ),
          ],
        ],
      ),
    );
  }

  static String _number(double value) => value.toStringAsFixed(1).replaceFirst('.0', '');
}

/// The accent, deep enough to stand out on white.
Color _litStar(Pal pal) {
  if (pal.isDark) return pal.accent;
  final accent = HSLColor.fromColor(pal.accent);
  return accent.withLightness(accent.lightness - 0.11).toColor();
}

Color _unlitStar(Pal pal) => Color.lerp(pal.line, pal.muted, 0.18)!;

/// A plump star in a box of 100 by 100, a little lower than its circle so it looks centred.
final _star = const StarBorder(
  innerRadiusRatio: 0.54,
  pointRounding: 0.42,
  valleyRounding: 0.12,
).getOuterPath(const Rect.fromLTWH(-2, 1, 104, 104));

class _StarsPainter extends CustomPainter {
  const _StarsPainter({required this.value, required this.on, required this.off});

  final double value;
  final Color on, off;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.height * 1.14;
    final full = Paint()..color = on, empty = Paint()..color = off;
    for (var i = 0; i < 5; i++) {
      final part = (value - i).clamp(0.0, 1.0);
      canvas
        ..save()
        ..translate(i * step, 0)
        ..scale(size.height / 100);
      if (part < 1) canvas.drawPath(_star, empty);
      if (part > 0) {
        if (part < 1) canvas.clipRect(Rect.fromLTRB(0, 0, 100 * part, 100));
        canvas.drawPath(_star, full);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) => value != old.value || on != old.on || off != old.off;
}

/// Asks for a rating. Tap a star and all of them up to your finger pop in one after
/// another, or run a finger across them.
class StarPicker extends StatefulWidget {
  const StarPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 44,
    this.arrives = false,
    this.label = 'Rating',
  });

  /// 0 when nothing is chosen yet, up to 5.
  final int value;
  final ValueChanged<int> onChanged;

  /// Whether the stars pop up one after another when they are first shown.
  final bool arrives;

  /// Of one star. The room around it makes it easy to hit.
  final double size;

  /// Read aloud. Say what is rated when there is more than one: "Rating for the rider".
  final String label;

  @override
  State<StarPicker> createState() => _StarPickerState();
}

class _StarPickerState extends State<StarPicker> {
  /// How many are lit by now, on the way to [StarPicker.value].
  late int _lit = widget.value;
  Timer? _next;

  /// How many stars have popped up so far, when they arrive one after another.
  late int _there = widget.arrives ? 0 : 5;
  Timer? _coming;

  double get _slot => math.max(widget.size * 1.18, 48);

  @override
  void initState() {
    super.initState();
    if (widget.arrives) _coming = Timer(Motion.quick, _come);
  }

  void _come() {
    setState(() => _there++);
    if (_there < 5) _coming = Timer(const Duration(milliseconds: 70), _come);
  }

  @override
  void didUpdateWidget(StarPicker old) {
    super.didUpdateWidget(old);
    if (widget.value == old.value) return;
    _next?.cancel();
    if (Motion.reduced(context)) {
      _lit = widget.value;
      Haptics.tick();
    } else {
      _step();
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _coming?.cancel();
    super.dispose();
  }

  void _step() {
    if (_lit == widget.value) return;
    final up = widget.value > _lit;
    setState(() => _lit += up ? 1 : -1);
    if (up) Haptics.tick();
    _next = Timer(Duration(milliseconds: up ? 55 : 25), _step);
  }

  void _pick(int value) {
    final stars = value.clamp(1, 5);
    if (stars != widget.value) widget.onChanged(stars);
  }

  void _pickAt(Offset finger) => _pick((finger.dx / _slot).floor() + 1);

  static String _say(int stars) => switch (stars) {
    0 => 'No stars yet',
    1 => '1 star out of 5',
    _ => '$stars stars out of 5',
  };

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final value = widget.value;
    return Semantics(
      container: true,
      slider: true,
      excludeSemantics: true,
      label: widget.label,
      value: _say(value),
      increasedValue: _say(math.min(value + 1, 5)),
      decreasedValue: _say(math.max(value - 1, 1)),
      onIncrease: value < 5 ? () => _pick(value + 1) : null,
      onDecrease: value > 1 ? () => _pick(value - 1) : null,
      // Five easy targets need 260 points. On a narrow card they all get a bit smaller.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: GestureDetector(
          onHorizontalDragStart: (drag) => _pickAt(drag.localPosition),
          onHorizontalDragUpdate: (drag) => _pickAt(drag.localPosition),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 1; i <= 5; i++)
                Pressable(
                  onTap: () => _pick(i),
                  haptic: false,
                  depth: 0.86,
                  shape: const CircleBorder(),
                  child: SizedBox(
                    width: _slot,
                    height: _slot,
                    child: Center(
                      child: Springy(
                        target: i <= _there ? 1 : 0,
                        spring: Motion.bouncy,
                        builder: (context, t, star) =>
                            Transform.scale(scale: math.max(t, 0), child: star),
                        child: Springy(
                          target: i <= _lit ? 1 : 0,
                          spring: i <= _lit ? Motion.bouncy : Motion.snappy,
                          builder: (context, t, _) => CustomPaint(
                            size: Size.square(widget.size),
                            painter: _BigStarPainter(t: t, on: _litStar(pal), off: _unlitStar(pal)),
                          ),
                        ),
                      ),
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

/// One star. [t] grows the lit one out of the middle of the unlit one, past it and back.
class _BigStarPainter extends CustomPainter {
  const _BigStarPainter({required this.t, required this.on, required this.off});

  final double t;
  final Color on, off;

  static final _shade = Path.combine(
    PathOperation.difference,
    _star,
    _star.shift(const Offset(-7, -10)),
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 100);
    void star(Color color) => canvas
      ..translate(-50, -50)
      ..drawPath(_star, Paint()..color = color)
      ..drawPath(_shade, Paint()..color = Colors.black.withValues(alpha: 0.06));
    if (t < 1) {
      canvas.save();
      star(off);
      canvas.restore();
    }
    if (t <= 0) return;
    canvas
      ..rotate((1 - t) * -0.7)
      ..scale(t);
    star(on);
    canvas.drawLine(
      const Offset(40, 27),
      const Offset(35, 36),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BigStarPainter old) => t != old.t || on != old.on || off != old.off;
}
