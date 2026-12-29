import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../../../core/kit.dart';
import 'cash_art.dart';

/// What somebody has counted so far: how many of each note and the coins as one sum, or all of it
/// as one sum.
@immutable
final class CashCount {
  const CashCount({this.notes = const {}, this.coins, this.total, this.isTotal = false});

  /// How many, by what one of them is worth. A kind that nobody has looked at yet is not in here.
  final Map<int, int> notes;
  final Money? coins;

  /// All of it, for whoever has counted it already.
  final Money? total;

  /// Whether [total] counts, and not the notes and coins. Each keeps what was typed.
  final bool isTotal;

  bool get isEmpty => isTotal ? total == null : notes.isEmpty && coins == null;

  Money get sum => isTotal
      ? total ?? Money.zero
      : notes.entries.fold(coins ?? Money.zero, (sum, e) => sum + Money.of(e.key) * e.value);

  CashCount by({required bool total}) =>
      CashCount(notes: notes, coins: coins, total: this.total, isTotal: total);

  CashCount withNotes(int worth, int? many) => CashCount(
    notes: {...notes, worth: ?many}..removeWhere((key, _) => key == worth && many == null),
    coins: coins,
    total: total,
    isTotal: isTotal,
  );

  CashCount withCoins(Money? coins) =>
      CashCount(notes: notes, coins: coins, total: total, isTotal: isTotal);

  CashCount withTotal(Money? total) =>
      CashCount(notes: notes, coins: coins, total: total, isTotal: isTotal);
}

/// The trays of a cash drawer, one for each note and one for the coins. What is counted drops in.
class CashTray extends StatelessWidget {
  const CashTray({super.key, required this.count, required this.onChanged});

  final CashCount count;
  final ValueChanged<CashCount> onChanged;

  /// The notes in a drawer, the largest first.
  static List<int> get kinds =>
      Money.symbol == '₹' ? const [500, 200, 100, 50, 20, 10] : const [100, 50, 20, 10, 5, 1];

  /// The room for the picture of a tray, so that all rows line up.
  static const _picture = Size(74, 54);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CapsuleTabs(
        options: const [
          Choice(false, 'Notes', icon: Icons.payments_outlined),
          Choice(true, 'Total', icon: Icons.pin_outlined),
        ],
        value: count.isTotal,
        onChanged: (total) => onChanged(count.by(total: total)),
      ),
      const SizedBox(height: Gap.m),
      Stretch(
        child: Swap(
          alignment: Alignment.topCenter,
          child: count.isTotal
              ? MoneyField(
                  key: const ValueKey('total'),
                  label: 'Total cash',
                  value: count.total,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onChanged: (total) => onChanged(count.withTotal(total)),
                )
              : _byKind(context),
        ),
      ),
    ],
  );

  Widget _byKind(BuildContext context) => Column(
    key: const ValueKey('kinds'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, box) {
          // A tablet has the room for two beside each other.
          final width = box.maxWidth > 560 ? (box.maxWidth - Gap.xxl) / 2 : box.maxWidth;
          return Wrap(
            spacing: Gap.xxl,
            runSpacing: Gap.xs,
            children: [
              for (final worth in kinds)
                SizedBox(
                  width: width.floorToDouble(),
                  child: _Notes(
                    key: ValueKey(worth),
                    worth: worth,
                    many: count.notes[worth],
                    onChanged: (many) => onChanged(count.withNotes(worth, many)),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: Gap.s),
      Row(
        spacing: Gap.m,
        children: [
          ExcludeSemantics(
            child: _Falling(
              layers: CoinArt.layersFor(count.coins ?? Money.zero),
              builder: (context, layers) => CustomPaint(
                size: _picture,
                painter: CoinArt(layers, well: context.pal.sunken),
              ),
            ),
          ),
          Expanded(
            child: MoneyField(
              label: 'Coins',
              value: count.coins,
              textInputAction: TextInputAction.done,
              onChanged: (coins) => onChanged(count.withCoins(coins)),
            ),
          ),
        ],
      ),
    ],
  );
}

/// One kind of notes: their pile, what they come to, and how many. That can be typed as well.
class _Notes extends StatefulWidget {
  const _Notes({super.key, required this.worth, required this.many, required this.onChanged});

  final int worth;
  final int? many;
  final ValueChanged<int?> onChanged;

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  late final _text = TextEditingController(text: _write(widget.many));

  static const _most = 9999;

  static String _write(int? many) => many == null ? '' : '$many';

  @override
  void didUpdateWidget(_Notes old) {
    super.didUpdateWidget(old);
    if (widget.many != int.tryParse(_text.text)) _text.text = _write(widget.many);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// One more or one less. None is the same as not counted.
  void _step(int by) {
    final many = (widget.many ?? 0) + by;
    widget.onChanged(many <= 0 ? null : math.min(many, _most));
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, many = widget.many ?? 0, note = Money.of(widget.worth);
    return Row(
      children: [
        ExcludeSemantics(
          child: _Falling(
            layers: NoteArt.layersFor(many),
            builder: (context, layers) => CustomPaint(
              size: CashTray._picture,
              painter: NoteArt(widget.worth, layers: layers),
            ),
          ),
        ),
        const SizedBox(width: Gap.s),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              many == 0 ? '' : '${note * many}',
              style: numberStyle(13.5, weight: FontWeight.w600, color: pal.muted),
            ),
          ),
        ),
        const SizedBox(width: Gap.xs),
        // "Next" on the keyboard leads from number to number, not to the buttons between them.
        ExcludeFocusTraversal(
          child: RoundButton(
            icon: Icons.remove_rounded,
            label: 'One $note note less',
            color: pal.sunken,
            onTap: many == 0 ? null : () => _step(-1),
          ),
        ),
        _number(context, note),
        ExcludeFocusTraversal(
          child: RoundButton(
            icon: Icons.add_rounded,
            label: 'One $note note more',
            color: pal.soft,
            ink: pal.onSoft,
            onTap: many >= _most ? null : () => _step(1),
          ),
        ),
      ],
    );
  }

  Widget _number(BuildContext context, Money note) {
    final pal = context.pal, style = numberStyle(19, color: pal.ink);
    return SizedBox(
      width: 48 * context.letters.clamp(1.0, 1.12),
      child: MergeSemantics(
        child: Semantics(
          label: '$note notes',
          child: TextField(
            controller: _text,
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
              constraints: const BoxConstraints(minHeight: 48),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 13),
              hintText: '0',
              hintStyle: style.copyWith(color: pal.muted),
            ),
            onChanged: (typed) {
              Haptics.tick();
              widget.onChanged(int.tryParse(typed));
            },
          ),
        ),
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
  const CashDrawer({
    super.key,
    required this.shut,
    this.rings = false,
    required this.tray,
    required this.front,
  });

  final bool shut;

  /// Whether it rings when it falls shut, because the day is closed.
  final bool rings;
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
      if (!mounted || !widget.shut || !widget.rings) return;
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
              child: Padding(padding: const EdgeInsets.all(14), child: widget.tray),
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
