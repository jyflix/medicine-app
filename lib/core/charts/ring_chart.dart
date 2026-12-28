import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import 'chart_base.dart';

export 'chart_base.dart' show ChartFormat;

/// One part of a [RingChart].
@immutable
final class RingSlice {
  const RingSlice(this.label, this.value, {this.color});

  final String label;

  /// Anything below zero counts as zero.
  final num value;

  /// Leave out to use the role's chart colours in order.
  final Color? color;

  num get _size => math.max(0, ChartPoint.real(value));

  @override
  bool operator ==(Object other) =>
      other is RingSlice && other.label == label && other._size == _size && other.color == color;

  @override
  int get hashCode => Object.hash(label, _size, color);
}

/// Splits a whole into its parts: how people pay, which kinds of medicine sell.
///
/// Each part is a capsule bent round the ring, and the list beside it says the same in
/// words and numbers. Touching either one lifts the part and puts its share in the
/// middle. Best with two to five parts; past six the smallest become "Other". Keep the
/// order of [slices] steady, so a part keeps its colour when the numbers change. It takes
/// the height it needs, so it cannot sit inside an [IntrinsicHeight].
///
/// ```dart
/// RingChart(
///   label: 'How people paid',
///   slices: [RingSlice('Cash', cash.minor), RingSlice('UPI', upi.minor)],
///   format: ChartFormat.money,
/// )
/// ```
class RingChart extends StatefulWidget {
  const RingChart({
    super.key,
    required this.label,
    required this.slices,
    this.center,
    this.format = ChartFormat.count,
    this.size = 176,
    this.empty = 'Nothing to show yet',
  });

  /// What the whole is, for screen readers: "How people paid".
  final String label;
  final List<RingSlice> slices;

  /// Sits in the middle while nothing is lifted. Leave out to show the total.
  final Widget? center;

  /// Writes values in the list. See [ChartFormat] for ready-made ones.
  final String Function(num) format;

  /// Across the ring.
  final double size;

  /// Said in the middle when every part is zero.
  final String empty;

  @override
  State<RingChart> createState() => _RingChartState();
}

typedef _Arc = ({double start, double sweep});

class _RingChartState extends State<RingChart> with TickerProviderStateMixin, Scrubs {
  /// Runs once as the ring unrolls, and again each time the numbers change.
  late final _shift = AnimationController(vsync: this, duration: Motion.slow);
  late List<RingSlice> _slices = _fold(widget.slices);

  /// Every slice on screen by place, with the ones on their way out at the end.
  late List<RingSlice> _drawn = _slices;
  late List<double> _to = _shares(_slices);
  List<double> _from = const [];
  bool _started = false;

  static const _other = 'Other';
  static const _thick = 24.0;

  /// Room around the ring for a part to lift into.
  static const _lift = 7.0;

  /// Past six parts the five largest stay in their order, and "Other" adds up the rest.
  static List<RingSlice> _fold(List<RingSlice> all) {
    if (all.length <= 6) return all;
    final big = ([...all]..sort((a, b) => b._size.compareTo(a._size))).take(5).toSet();
    final rest = all.where((s) => !big.contains(s)).fold<num>(0, (sum, s) => sum + s._size);
    return [...all.where(big.contains), RingSlice(_other, rest)];
  }

  static List<double> _shares(List<RingSlice> slices) {
    final whole = slices.fold(0.0, (sum, s) => sum + s._size);
    return [for (final s in slices) whole == 0 ? 0 : s._size / whole];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(RingChart old) {
    super.didUpdateWidget(old);
    if (listEquals(old.slices, widget.slices)) return;
    _from = _current();
    _slices = _fold(widget.slices);
    _drawn = [..._slices, ..._drawn.skip(_slices.length)];
    _to = _shares(_slices);
    if (picked.value case final at? when at >= _slices.length) pick(null);
    _play();
  }

  void _play() => Motion.reduced(context) ? _shift.value = 1 : _shift.forward(from: 0);

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  /// Shares grow from nothing the first time, which unrolls the ring from the top.
  List<double> _current() {
    final t = Motion.out.transform(_shift.value.clamp(0, 1));
    if (t >= 1) return _to;
    double share(List<double> of, int i) => i < of.length ? of[i] : 0;
    return [
      for (var i = 0; i < math.max(_from.length, _to.length); i++)
        lerpDouble(share(_from, i), share(_to, i), t)!,
    ];
  }

  double get _radius => (widget.size - _thick) / 2 - _lift;

  List<_Arc> _arcs() {
    final shares = _current();
    final whole = shares.fold(0.0, (a, b) => a + b);
    // A sliver stays big enough to see. The others make room for it.
    final seen = [for (final s in shares) math.max(s, math.min(0.02, s * 4))];
    final sum = seen.fold(0.0, (a, b) => a + b);
    final gap = shares.where((s) => s > 0).length < 2 ? 0.0 : 4 / _radius;
    var at = -math.pi / 2;
    return [
      for (final s in seen)
        () {
          final span = sum == 0 ? 0.0 : math.pi * 2 * whole * s / sum;
          final arc = (start: at + gap / 2, sweep: math.max(0.0, span - gap));
          at += span;
          return arc;
        }(),
    ];
  }

  int? _indexAt(Offset spot) {
    final from = spot - Offset(widget.size / 2, widget.size / 2);
    if (from.distance < _radius - _thick || from.distance > _radius + _thick * 1.4) return null;
    final angle = (from.direction + math.pi / 2) % (math.pi * 2) - math.pi / 2;
    for (final (i, arc) in _arcs().indexed) {
      if (i < _slices.length && arc.sweep > 0 && angle <= arc.start + arc.sweep + 0.03) return i;
    }
    return null;
  }

  /// "Other" is always the quiet one, wherever it stands, and takes no colour from the rest.
  Color _color(int i, Pal pal) {
    final own = _drawn[i].color, parts = pal.parts;
    if (own != null) return own;
    if (_drawn[i].label == _other) return parts.last;
    return parts[(i - _drawn.take(i).where((s) => s.label == _other).length) % parts.length];
  }

  String _describe(int i) => [
    _slices[i].label,
    spoken(widget.format(_slices[i]._size)),
    spoken(ChartFormat.percent(_to[i])),
  ].join(', ');

  String _summary() {
    var best = 0;
    for (final (i, share) in _to.indexed) {
      if (share > _to[best]) best = i;
    }
    return '${widget.label}: most is ${_describe(best)}';
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final scaler = MediaQuery.textScalerOf(context);
    final nothing = _to.every((s) => s == 0);
    final ring = SizedBox.square(
      dimension: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _RingPainter(
                arcs: _arcs,
                rest: () => math.max(0, 1 - _current().fold(0.0, (a, b) => a + b)),
                radius: _radius,
                thick: _thick,
                lift: _lift - 1,
                shown: shown,
                near: near,
                colors: [for (var i = 0; i < _drawn.length; i++) _color(i, pal)],
                pal: pal,
                moves: Listenable.merge([_shift, shown, at]),
              ),
            ),
          ),
          SizedBox.square(
            dimension: (_radius - _thick / 2) * 1.5,
            child: ValueListenableBuilder(
              valueListenable: picked,
              builder: (context, at, _) => Center(
                child: Swap(
                  child: switch (at) {
                    _ when nothing => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: scaler.scale(84)),
                        child: Text(
                          widget.empty,
                          textAlign: TextAlign.center,
                          textWidthBasis: TextWidthBasis.longestLine,
                          style: context.text.bodySmall,
                        ),
                      ),
                    ),
                    final i? when i < _slices.length => _Middle(
                      key: ValueKey(i),
                      figure: ChartFormat.percent(_to[i]),
                      words: _slices[i].label,
                    ),
                    _ =>
                      widget.center ??
                          _Middle(
                            key: const ValueKey('total'),
                            figure: ChartFormat.axis(widget.format)(
                              _slices.fold<num>(0, (sum, s) => sum + s._size),
                            ),
                            words: 'Total',
                          ),
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (_slices.isEmpty) {
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: '${widget.label}: ${widget.empty}',
        child: Center(child: ring),
      );
    }

    final touch = Scrubber(
      chart: this,
      count: _slices.length,
      start: 0,
      label: nothing ? '${widget.label}: ${widget.empty}' : _summary(),
      describe: _describe,
      indexAt: nothing ? (_) => null : _indexAt,
      child: ring,
    );
    Widget list(double width) {
      final stacked = _tight(context, width);
      return TapRegion(
        groupId: this,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, slice) in _slices.indexed)
              ValueListenableBuilder(
                valueListenable: picked,
                builder: (context, at, _) => _Row(
                  label: slice.label,
                  value: widget.format(slice._size),
                  part: ChartFormat.percent(_to[i]),
                  words: _describe(i),
                  color: _color(i, pal),
                  stacked: stacked,
                  lifted: at == i,
                  onTap: nothing
                      ? null
                      : () {
                          Haptics.tick();
                          pick(at == i ? null : i);
                        },
                ),
              ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final beside = box.maxWidth - widget.size - Gap.l;
        return beside >= scaler.scale(214)
            ? Row(
                children: [
                  touch,
                  const SizedBox(width: Gap.l),
                  Expanded(child: list(beside)),
                ],
              )
            : Column(
                children: [
                  touch,
                  const SizedBox(height: Gap.s),
                  list(box.maxWidth),
                ],
              );
      },
    );
  }

  /// Whether a name in the list would break inside a word to leave its figures room. All
  /// rows then put the figures underneath, so they still line up.
  bool _tight(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context), name = _Row.name(context);
    return _slices.any((slice) {
      final figure = measureText(widget.format(slice._size), _Row.figure, scaler).width;
      final longest = widestOf(slice.label.split(' '), name, scaler);
      return _Row.edge + longest + Gap.s + figure + scaler.scale(_Row.share) > width;
    });
  }
}

/// A figure with a word under it, for the middle of a ring. Shrinks to fit.
class _Middle extends StatelessWidget {
  const _Middle({super.key, required this.figure, required this.words});

  final String figure;
  final String words;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(figure, style: numberStyle(26, color: context.pal.ink)),
        const SizedBox(height: 2),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 110),
          child: Text(
            words,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.text.bodySmall!.copyWith(height: 1.2),
          ),
        ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    required this.part,
    required this.words,
    required this.color,
    required this.stacked,
    required this.lifted,
    required this.onTap,
  });

  final String label;
  final String value;

  /// Its share of the whole: "33%".
  final String part;
  final String words;
  final Color color;

  /// Figures under the name instead of beside it.
  final bool stacked;
  final bool lifted;
  final VoidCallback? onTap;

  /// Everything beside the words: padding, the mark and the space after it.
  static const edge = 12 + SeriesSwatch.width + 10 + 12;

  /// The width of the column of shares, with standard text.
  static const share = 42.0;
  static final figure = numberStyle(14, weight: FontWeight.w600);
  static TextStyle name(BuildContext context) => context.text.bodyMedium!.copyWith(height: 1.25);

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final scaler = MediaQuery.textScalerOf(context);
    final title = Text(label, style: name(context));
    final figures = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: figure.copyWith(color: pal.ink)),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: scaler.scale(share)),
          child: Text(
            part,
            textAlign: TextAlign.end,
            style: numberStyle(13, weight: FontWeight.w500, color: pal.muted),
          ),
        ),
      ],
    );
    return Pressable(
      onTap: onTap,
      label: words,
      selected: lifted,
      haptic: false,
      depth: 0.98,
      shape: _shape,
      child: AnimatedContainer(
        duration: Motion.quick,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: ShapeDecoration(
          shape: _shape,
          color: lifted ? pal.sunken : pal.sunken.withValues(alpha: 0),
        ),
        child: Row(
          crossAxisAlignment: stacked ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            // Stays beside the name when the figures move below it.
            SizedBox(
              height: stacked ? measureText('0', name(context), scaler).height : null,
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: SeriesSwatch(mark: SeriesMark.bar, color: color),
              ),
            ),
            const SizedBox(width: 10),
            if (stacked)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    FittedBox(fit: BoxFit.scaleDown, child: figures),
                  ],
                ),
              )
            else ...[
              Expanded(child: title),
              const SizedBox(width: Gap.s),
              figures,
            ],
          ],
        ),
      ),
    );
  }

  static const _shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24)));
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.arcs,
    required this.rest,
    required this.radius,
    required this.thick,
    required this.lift,
    required this.shown,
    required this.near,
    required this.colors,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final List<_Arc> Function() arcs;

  /// How much of the ring no slice has reached yet, 0 to 1.
  final double Function() rest;
  final double radius, thick, lift;
  final Animation<double> shown;
  final double Function(int index) near;
  final List<Color> colors;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final now = arcs();
    final open = rest();
    if (open > 0) {
      canvas.drawCircle(
        middle,
        radius,
        Paint()
          ..color = pal.sunken.withValues(alpha: open)
          ..style = PaintingStyle.stroke
          ..strokeWidth = thick,
      );
    }
    final touched = shown.value;
    for (final (i, arc) in now.indexed) {
      if (arc.sweep <= 0) continue;
      final here = near(i);
      final up = touched * here;
      canvas.drawPath(
        bentCapsule(
          middle + Offset.fromDirection(arc.start + arc.sweep / 2, now.length < 2 ? 0 : lift * up),
          radius: radius,
          thick: thick + 3 * up,
          start: arc.start,
          sweep: arc.sweep,
        ),
        Paint()
          ..color = Color.lerp(
            colors[i],
            pal.surface,
            (touched.clamp(0.0, 1.0) * (1 - here) * 0.5).clamp(0.0, 1.0),
          )!,
      );
    }
  }

  // Reads the slices as they are now, so a rebuilt ring always needs a fresh look.
  @override
  bool shouldRepaint(_RingPainter old) => true;
}
