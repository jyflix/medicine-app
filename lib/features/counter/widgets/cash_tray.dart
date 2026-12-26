import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../../../core/kit.dart';
import '../../staff/large_text.dart';
import 'cash_art.dart';

/// What somebody has counted so far: how many of each note, and the rest as one sum.
@immutable
final class CashCount {
  const CashCount({this.notes = const {}, this.coins});

  /// How many, by what one of them is worth. A kind that nobody has looked at yet is not in here.
  final Map<int, int> notes;
  final Money? coins;

  bool get isEmpty => notes.isEmpty && coins == null;

  Money get sum =>
      notes.entries.fold(coins ?? Money.zero, (sum, e) => sum + Money.of(e.key) * e.value);

  CashCount withNotes(int worth, int? many) => CashCount(
    notes: {...notes, worth: ?many}..removeWhere((key, _) => key == worth && many == null),
    coins: coins,
  );
}

/// The trays of a cash drawer, one for each note and one for the coins. What is typed into them
/// drops in.
class CashTray extends StatelessWidget {
  const CashTray({super.key, required this.count, required this.first, required this.onChanged});

  final CashCount count;

  /// The tray to start with.
  final FocusNode first;
  final ValueChanged<CashCount> onChanged;

  /// The notes in a drawer, the largest first.
  static List<int> get kinds =>
      Money.symbol == '₹' ? const [500, 200, 100, 50, 20, 10] : const [100, 50, 20, 10, 5, 1];

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final large = isLargeText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final across = box.maxWidth > 560 ? 6 : (large && box.maxWidth < 400 ? 2 : 3);
            final width = (box.maxWidth - _gap * (across - 1)) / across;
            return Wrap(
              spacing: _gap,
              runSpacing: _gap,
              children: [
                for (final worth in kinds)
                  SizedBox(
                    width: width.floorToDouble(),
                    child: _Notes(
                      key: ValueKey(worth),
                      worth: worth,
                      many: count.notes[worth],
                      focus: worth == kinds.first ? first : null,
                      onChanged: (many) => onChanged(count.withNotes(worth, many)),
                    ),
                  ),
              ],
            );
          },
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: _gap,
          children: [
            if (!large)
              ExcludeSemantics(
                child: _Falling(
                  layers: CoinArt.layersFor(count.coins ?? Money.zero),
                  builder: (context, layers) => CustomPaint(
                    size: const Size(76, 56),
                    painter: CoinArt(layers, well: context.pal.sunken),
                  ),
                ),
              ),
            Expanded(
              child: MoneyField(
                label: 'Coins',
                helper: 'Or all of it as one sum',
                value: count.coins,
                textInputAction: TextInputAction.done,
                onChanged: (coins) => onChanged(CashCount(notes: count.notes, coins: coins)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One tray: its notes, and below them how many. All of it is the field to type into.
class _Notes extends StatefulWidget {
  const _Notes({
    super.key,
    required this.worth,
    required this.many,
    required this.focus,
    required this.onChanged,
  });

  final int worth;
  final int? many;
  final FocusNode? focus;
  final ValueChanged<int?> onChanged;

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  late final _text = TextEditingController(text: widget.many == null ? '' : '${widget.many}');
  late final _focus = widget.focus ?? FocusNode();

  static const _above = 62.0;

  @override
  void dispose() {
    _text.dispose();
    if (widget.focus == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, many = widget.many ?? 0;
    final style = numberStyle(24, weight: FontWeight.w700, color: pal.ink);
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, field) => AnimatedContainer(
        duration: Motion.quick,
        decoration: ShapeDecoration(
          color: pal.sunken,
          shape: RoundedSuperellipseBorder(
            borderRadius: Corner.medium,
            side: BorderSide(
              color: _focus.hasFocus ? pal.primaryText : pal.primaryText.withValues(alpha: 0),
              width: 2,
            ),
          ),
        ),
        child: field,
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _above,
            child: ExcludeSemantics(
              child: _Falling(
                layers: NoteArt.layersFor(many),
                builder: (context, layers) => CustomPaint(
                  painter: NoteArt(widget.worth, layers: layers, empty: pal.muted),
                ),
              ),
            ),
          ),
          MergeSemantics(
            child: Semantics(
              label: 'How many ${Money.of(widget.worth)} notes',
              child: TextField(
                controller: _text,
                focusNode: _focus,
                style: style,
                textAlign: TextAlign.center,
                // With a sign, because an iPhone shows digits without a "next" otherwise.
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                scrollPadding: EdgeInsets.fromLTRB(
                  20,
                  80,
                  20,
                  MediaQuery.paddingOf(context).bottom + 100,
                ),
                decoration: InputDecoration(
                  filled: false,
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(6, _above, 6, 8),
                  hintText: '0',
                  hintStyle: style.copyWith(color: pal.muted.withValues(alpha: 0.55)),
                ),
                onChanged: (typed) {
                  Haptics.tick();
                  widget.onChanged(int.tryParse(typed));
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lets [layers] follow what was typed: more fall in one after the other, fewer lift off.
class _Falling extends StatefulWidget {
  const _Falling({required this.layers, required this.builder});

  final int layers;
  final Widget Function(BuildContext context, double layers) builder;

  @override
  State<_Falling> createState() => _FallingState();
}

class _FallingState extends State<_Falling> with SingleTickerProviderStateMixin {
  late final _now = AnimationController.unbounded(vsync: this, value: widget.layers.toDouble());

  @override
  void didUpdateWidget(_Falling old) {
    super.didUpdateWidget(old);
    final to = widget.layers.toDouble();
    if (old.layers == widget.layers) return;
    if (Motion.reduced(context)) {
      _now.value = to;
      return;
    }
    final spring = SpringDescription.withDurationAndBounce(
      duration: Duration(milliseconds: 360 + 40 * (to - _now.value).abs().round()),
      bounce: 0,
    );
    _now.animateWith(SpringSimulation(spring, _now.value, to, 0, snapToEnd: true)).ignore();
  }

  @override
  void dispose() {
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _now,
    builder: (context, _) => widget.builder(context, math.max(0, _now.value)),
  );
}

/// A drawer that slides out from under the counter, and back in when it is [shut]. On its [front]
/// stands what is in it.
class CashDrawer extends StatefulWidget {
  const CashDrawer({super.key, required this.shut, required this.tray, required this.front});

  final bool shut;
  final Widget tray;
  final Widget front;

  @override
  State<CashDrawer> createState() => _CashDrawerState();
}

class _CashDrawerState extends State<CashDrawer> with TickerProviderStateMixin {
  /// 1 is all the way out.
  late final _open = AnimationController(vsync: this);
  late final _ring = AnimationController(vsync: this, duration: Motion.scene);
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    if (widget.shut || Motion.reduced(context)) {
      _open.value = widget.shut ? 0 : 1;
    } else {
      _slide(out: true).ignore();
    }
  }

  @override
  void didUpdateWidget(CashDrawer old) {
    super.didUpdateWidget(old);
    if (old.shut == widget.shut) return;
    _slide(out: !widget.shut).then((_) {
      if (!mounted || !widget.shut) return;
      Haptics.success();
      if (!Motion.reduced(context)) _ring.forward(from: 0).ignore();
    }).ignore();
  }

  Future<void> _slide({required bool out}) async {
    if (Motion.reduced(context)) {
      _open.value = out ? 1 : 0;
    } else {
      await _open
          .animateTo(
            out ? 1 : 0,
            duration: Motion.slow,
            // Out with a push, and shut the way a heavy thing goes: slowly first.
            curve: out ? Motion.out : Curves.easeInCubic,
          )
          .orCancel;
    }
  }

  @override
  void dispose() {
    _open.dispose();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return CustomPaint(
      foregroundPainter: _Rings(_ring, pal.primary),
      child: Panel(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedBuilder(
              animation: _open,
              child: Padding(padding: const EdgeInsets.all(12), child: widget.tray),
              builder: (context, tray) => Visibility(
                visible: _open.value > 0,
                maintainState: true,
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: _open.value,
                    child: Stack(
                      children: [
                        tray!,
                        // The counter throws its shadow on what comes out from under it.
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: 200,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: 1 - _open.value,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [pal.shadow, pal.shadow.withValues(alpha: 0)],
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
              ),
            ),
            _Front(child: widget.front),
          ],
        ),
      ),
    );
  }
}

/// The front of the drawer, with the handle to pull it by.
class _Front extends StatelessWidget {
  const _Front({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: pal.primary,
        shape: const RoundedSuperellipseBorder(borderRadius: Corner.large),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Center(
              child: Container(
                width: 56,
                height: 6,
                decoration: ShapeDecoration(
                  color: pal.onPrimary.withValues(alpha: 0.32),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Two rings that run out from the shut drawer, like the bell of an old till.
class _Rings extends CustomPainter {
  _Rings(this.time, this.color) : super(repaint: time);

  final Animation<double> time;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (time.value <= 0 || time.value >= 1) return;
    final box = Offset.zero & size;
    for (final late in const [0.0, 0.22]) {
      final t = ((time.value - late) / (1 - late)).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final far = Motion.out.transform(t) * 26;
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.inflate(far), Radius.circular(Corner.l + far)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - t)
          ..color = color.withValues(alpha: 0.5 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.color != color;
}
