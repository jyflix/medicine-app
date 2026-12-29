// Codes that pass between two people, such as the one a customer gives the rider at the door:
// typing one in with [CodeInput], and showing one's own with [CodeBlister]. Both are drawn as the
// same strip of capsules.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';
import 'pressable.dart';
import 'toast.dart';

/// Where someone types a code they were given, such as the rider at the counter or at the
/// door. It is a strip of capsules, and each digit pops one open.
///
/// Return the future from [onCompleted] and the strip waits for the answer. When the code
/// is refused it shakes, says why in a toast and closes up for another try:
///
/// ```dart
/// CodeInput(autofocus: true, onCompleted: (code) => api.pickUp(order.id, code))
/// ```
///
/// With a `GlobalKey<CodeInputState>` the strip can also [CodeInputState.type] a code itself.
class CodeInput extends StatefulWidget {
  const CodeInput({
    super.key,
    this.length = 4,
    required this.onCompleted,
    this.enabled = true,
    this.wrong = false,
    this.autofocus = false,
    this.label = 'Code',
  });

  final int length;

  /// Called with all the digits as soon as the last one is in.
  final FutureOr<void> Function(String code) onCompleted;
  final bool enabled;

  /// For codes that are checked on the spot instead of with a future. Turning true shakes
  /// the strip and clears it.
  final bool wrong;
  final bool autofocus;

  /// Read aloud, followed by the number of digits.
  final String label;

  @override
  State<CodeInput> createState() => CodeInputState();
}

enum _Answer { none, waiting, right, wrong }

/// Takes in the digits, hands the code over when the last one is in, and shows the answer. Reach
/// it through a [GlobalKey] to [type] a code from outside.
class CodeInputState extends State<CodeInput> with SingleTickerProviderStateMixin {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _shaker = GlobalKey<ShakerState>();

  /// Runs while the last digit lands. The answer waits for it, so nobody is told that a
  /// code is wrong before they have seen all of it.
  late final _landing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  TickerFuture _landed = TickerFuture.complete();

  /// The digits on show. The same as in [_text], except while a wrong code is shaken off.
  String _shown = '';
  _Answer _answer = _Answer.none;

  /// Handed over to someone who answers with [CodeInput.wrong].
  bool _sent = false;

  /// How many capsules have filled up after the right code.
  int _filled = 0;
  Timer? _next;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onText);
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(CodeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.wrong && (!oldWidget.wrong || _sent) && _answer == _Answer.none) {
      unawaited(_refuse());
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _landing.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Types [code] one digit after the other, for a code that already stands on the page.
  Future<void> type(String code) async {
    for (var i = 1; i <= code.length; i++) {
      if (!mounted || !widget.enabled || _isClosed) return;
      _text.text = code.substring(0, i);
      await Future<void>.delayed(const Duration(milliseconds: 90));
    }
  }

  /// Nothing can be typed while the code is being checked or once it was right.
  bool get _isClosed => _answer == _Answer.waiting || _answer == _Answer.right;

  void _onFocus() => setState(() {});

  void _onText() {
    final typed = _text.text;
    // New digits always go at the end, wherever the strip was touched.
    if (_text.selection.isValid && _text.selection.baseOffset != typed.length) {
      _text.selection = TextSelection.collapsed(offset: typed.length);
      return;
    }
    if (typed == _shown || _answer == _Answer.wrong && typed.isEmpty) return;
    if (typed.isNotEmpty) Haptics.tick();
    _next?.cancel();
    _sent = false;
    setState(() {
      _shown = typed;
      _answer = _Answer.none;
    });
    if (typed.length < widget.length) return;
    _landed = _landing.forward(from: 0);
    unawaited(_send(typed));
  }

  Future<void> _send(String code) async {
    Object? problem;
    try {
      final work = widget.onCompleted(code);
      if (work is! Future<void>) {
        _sent = true;
        return;
      }
      setState(() => _answer = _Answer.waiting);
      await work;
    } on Object catch (error) {
      problem = error;
    }
    await _landed;
    if (!mounted) return;
    if (problem != null || widget.wrong) return _refuse(problem);
    Haptics.success();
    _focus.unfocus();
    setState(() => _answer = _Answer.right);
    _fill();
  }

  Future<void> _refuse([Object? problem]) async {
    final code = _shown;
    _sent = false;
    await _landed;
    // They may have started correcting it by now.
    if (!mounted || _shown != code) return;
    problem == null ? Haptics.error() : showFault(context, problem);
    _shaker.currentState?.play();
    setState(() => _answer = _Answer.wrong);
    // Free for another try at once. The wrong digits stay on show until the shaking stops.
    _text.clear();
    _next = Timer(const Duration(milliseconds: 480), _close);
  }

  /// Closes the last open capsule, then the one before it, and is then ready again.
  void _close() {
    if (_shown.isEmpty) {
      setState(() => _answer = _Answer.none);
      return;
    }
    setState(() => _shown = _shown.substring(0, _shown.length - 1));
    _next = Timer(Duration(milliseconds: _shown.isEmpty ? 240 : 55), _close);
  }

  /// Fills the first capsule, then the one after it.
  void _fill() {
    setState(() => _filled++);
    if (_filled < widget.length) _next = Timer(const Duration(milliseconds: 60), _fill);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = widget.enabled;
    final next = on && _answer == _Answer.none ? _shown.length : -1;
    _Look look(int i) => switch (_answer) {
      _Answer.wrong => _Look.quiet(pal).copyWith(well: pal.badSoft, ink: pal.bad),
      _Answer.waiting => _Look.bright(pal).copyWith(ink: pal.muted),
      _ when !on => _Look.off(pal),
      _ when i <= _shown.length => _Look.bright(pal),
      _ => _Look.quiet(pal),
    };
    return Shaker(
      key: _shaker,
      child: Stack(
        children: [
          _Foil(
            spoken: switch (_answer) {
              _Answer.waiting => 'Checking the code',
              _Answer.wrong => 'That code is not right. Type it again.',
              _ => null,
            },
            pockets: [
              for (var i = 0; i < widget.length; i++)
                _Pocket(
                  digit: i < _shown.length ? _shown[i] : '',
                  look: look(i),
                  lift: i == next && _focus.hasFocus ? 1 : 0,
                  wave: _answer == _Answer.waiting ? i : null,
                  filled: i < _filled,
                ),
            ],
          ),
          Positioned.fill(
            child: Semantics(
              label: '${widget.label}, ${widget.length} digits',
              // Nothing of this field is seen. It brings the keyboard, paste and autofill.
              child: DefaultSelectionStyle(
                selectionColor: Colors.transparent,
                cursorColor: Colors.transparent,
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  enabled: on,
                  autofocus: widget.autofocus,
                  showCursor: false,
                  expands: true,
                  maxLines: null,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  selectionControls: emptyTextSelectionControls,
                  magnifierConfiguration: TextMagnifierConfiguration.disabled,
                  style: const TextStyle(color: Colors.transparent, fontSize: 1),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(widget.length),
                    TextInputFormatter.withFunction((old, now) => _isClosed ? old : now),
                  ],
                  decoration: const InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows someone their own code, sealed in a blister pack until they want to see it. A tap
/// pops the capsules one after another, starting under the finger, or you can run a finger
/// across them. Once open it stays open.
///
/// ```dart
/// CodeBlister(code: order.deliveryCode!, caption: 'Give this code to the rider')
/// ```
class CodeBlister extends StatefulWidget {
  const CodeBlister({
    super.key,
    required this.code,
    this.title,
    required this.caption,
    this.startOpen = false,
    this.used = false,
    this.onSend,
  });

  final String code;

  /// What kind of code it is. With it the words stand around the capsules: the title and the
  /// button above them, and the caption below.
  final String? title;

  /// What to do with the code. Printed on the foil.
  final String caption;

  /// Passes the code on to somebody else. The button for it comes up where the one that shows the
  /// code was, and gets its own context. The digits hop for as long as this takes.
  final Future<void> Function(BuildContext context)? onSend;

  /// Already open when it appears. Turning it true later pops the capsules.
  final bool startOpen;

  /// Somebody typed it, and it was right. Turning it true closes the capsules for good, one
  /// after another and with the digits on them, the way they close where it was typed.
  final bool used;

  @override
  State<CodeBlister> createState() => _CodeBlisterState();
}

class _CodeBlisterState extends State<CodeBlister> {
  static const _step = Duration(milliseconds: 95);

  final _strip = GlobalKey();
  late Set<int> _open = {if (widget.startOpen || widget.used) ..._all};
  final _popping = <Timer>[];

  /// How many capsules have closed after the code was used.
  late int _closed = widget.used ? widget.code.length : 0;
  Timer? _closing;

  /// The capsule under the finger, and the one that was touched last.
  int? _held;
  int _last = 0;

  /// Whether the code is being passed on at this moment.
  bool _sending = false;

  Iterable<int> get _all => Iterable.generate(widget.code.length);
  bool get _isOpen => _open.length == widget.code.length;

  Object get _memory => ValueKey(('blister', widget.code));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Lists forget what scrolls away. This makes a popped strip stay popped.
    if (PageStorage.maybeOf(context)?.readState(context, identifier: _memory) == true) {
      _open = {..._all};
    }
  }

  @override
  void didUpdateWidget(CodeBlister old) {
    super.didUpdateWidget(old);
    if (widget.code != old.code) {
      _stop();
      _open = {if (widget.startOpen) ..._all};
    } else if (widget.startOpen && !old.startOpen) {
      _popFrom(0);
    }
    if (widget.used == old.used) return;
    _closing?.cancel();
    _closed = 0;
    if (!widget.used) return;
    _stop();
    _open = {..._all};
    Motion.reduced(context) ? _closed = widget.code.length : _close();
  }

  /// Closes the first capsule, then the one after it.
  void _close() {
    setState(() => _closed++);
    if (_closed < widget.code.length) _closing = Timer(const Duration(milliseconds: 45), _close);
  }

  @override
  void dispose() {
    _stop();
    _closing?.cancel();
    super.dispose();
  }

  void _stop() {
    for (final timer in _popping) {
      timer.cancel();
    }
    _popping.clear();
  }

  void _pop(int i) {
    if (!mounted || _open.contains(i)) return;
    Haptics.tap();
    setState(() => _open = {..._open, i});
    if (_isOpen) PageStorage.maybeOf(context)?.writeState(context, true, identifier: _memory);
  }

  /// Pops all that are left, nearest first.
  void _popFrom(int first) {
    _stop();
    final left = _all.where((i) => !_open.contains(i)).toList()
      ..sort((a, b) => (a - first).abs().compareTo((b - first).abs()));
    for (final (order, i) in left.indexed) {
      order == 0 || Motion.reduced(context)
          ? _pop(i)
          : _popping.add(Timer(_step * order, () => _pop(i)));
    }
  }

  int _at(Offset global) {
    final box = _strip.currentContext!.findRenderObject()! as RenderBox;
    final along = box.globalToLocal(global).dx / box.size.width;
    return (along * widget.code.length).floor().clamp(0, widget.code.length - 1);
  }

  Future<void> _send(BuildContext context) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await widget.onSend!(context);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _hold(int? i) {
    if (_held == i) return;
    _last = i ?? _last;
    setState(() => _held = i);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, title = widget.title;
    final sealed = _open.isEmpty;
    final show = Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(child: _ShowPill(shown: sealed)),
        if (widget.onSend != null)
          _SendButton(shown: _isOpen && !widget.used, onTap: (button) => _send(button).ignore()),
      ],
    );
    return RepaintBoundary(
      child: Stack(
        children: [
          _Foil(
            // Spaced out, so it is read as four digits and not as thousands.
            spoken: _isOpen ? widget.code.split('').join(', ') : null,
            pockets: [
              for (final i in _all)
                _Pocket(
                  digit: _open.contains(i) ? widget.code[i] : '',
                  look: _Look.bright(pal),
                  lift: _held == i ? -1 : 0,
                  filled: i < _closed,
                  spills: true,
                  wave: _sending ? i : null,
                ),
            ],
            header: title == null
                ? null
                : _beside(Text(title, style: context.text.titleMedium), show),
            caption: title == null
                ? _beside(
                    Text(
                      widget.caption,
                      style: context.text.bodyMedium!.copyWith(
                        color: pal.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    show,
                  )
                : Text(widget.caption, textAlign: TextAlign.center, style: context.text.bodySmall),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: Motion.quick,
                child: sealed ? const _Shine() : const SizedBox.expand(),
              ),
            ),
          ),
          if (!_isOpen)
            Positioned.fill(
              key: _strip,
              child: Listener(
                onPointerDown: (e) => _hold(_at(e.position)),
                onPointerMove: (e) {
                  // The page is being scrolled.
                  if (e.delta.dy.abs() > e.delta.dx.abs()) _hold(null);
                },
                onPointerUp: (_) => _hold(null),
                onPointerCancel: (_) => _hold(null),
                child: GestureDetector(
                  excludeFromSemantics: true,
                  onHorizontalDragUpdate: (drag) {
                    final i = _at(drag.globalPosition);
                    _hold(i);
                    _pop(i);
                  },
                  child: Pressable(
                    label: 'Show code',
                    haptic: false,
                    onTap: () => _popFrom(_last),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// [words] with the button at the end of their line, or below them where letters are very large.
  Widget _beside(Text words, Widget button) => context.roomy
      ? Row(
          spacing: Gap.m,
          children: [
            Expanded(child: words),
            button,
          ],
        )
      : Column(spacing: Gap.m, children: [words, button]);
}

/// Says that the foil can be opened. Keeps its room when it has gone, so the words beside it stay
/// as they are.
class _ShowPill extends StatelessWidget {
  const _ShowPill({required this.shown});

  final bool shown;

  @override
  Widget build(BuildContext context) => Springy(
    target: shown ? 1 : 0,
    builder: (context, t, child) => Opacity(
      opacity: t.clamp(0, 1),
      child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
    ),
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.surface),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Text(
          'Show',
          style: context.text.labelMedium!.copyWith(color: context.pal.primaryText),
        ),
      ),
    ),
  );
}

/// Comes up where the pill was, once there is a code to pass on. Its room is there before that, so
/// the card does not grow.
class _SendButton extends StatelessWidget {
  const _SendButton({required this.shown, required this.onTap});

  final bool shown;
  final ValueChanged<BuildContext> onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: Springy(
          target: shown ? 1 : 0,
          spring: Motion.bouncy,
          builder: (context, t, child) => Opacity(
            opacity: t.clamp(0, 1),
            child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
          ),
          child: Builder(
            builder: (context) => Pressable(
              shape: const StadiumBorder(),
              label: 'Share code',
              onTap: () => onTap(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.surface),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(Icons.ios_share_rounded, size: 18, color: pal.primaryText),
                          Text(
                            'Share',
                            style: context.text.labelMedium!.copyWith(color: pal.primaryText),
                          ),
                        ],
                      ),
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

/// The card the capsules sit in, with a tear line between neighbours.
class _Foil extends StatelessWidget {
  const _Foil({required this.pockets, this.header, this.caption, this.spoken});

  final List<Widget> pockets;

  /// Printed above the pockets, and below them.
  final Widget? header, caption;

  /// Read aloud as soon as it changes. The pockets say nothing by themselves.
  final String? spoken;

  /// Wider cards keep the capsules together in the middle.
  static const _widest = 104.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return CustomPaint(
      painter: _FoilPainter(base: pal.sunken, sheen: pal.surface),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (header != null)
              Padding(padding: const EdgeInsets.fromLTRB(12, 0, 8, 14), child: header),
            Semantics(
              container: true,
              liveRegion: true,
              label: spoken,
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: _widest * pockets.length),
                child: Row(
                  children: [
                    for (final (i, pocket) in pockets.indexed) ...[
                      if (i > 0)
                        CustomPaint(size: const Size(3, 76), painter: _TearPainter(pal.line)),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Center(
                            heightFactor: 1,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 54),
                              child: AspectRatio(aspectRatio: 0.72, child: pocket),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (caption != null)
              Padding(padding: const EdgeInsets.fromLTRB(12, 16, 12, 0), child: caption),
          ],
        ),
      ),
    );
  }
}

class _FoilPainter extends CustomPainter {
  const _FoilPainter({required this.base, required this.sheen});

  final Color base;
  final Color sheen;

  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Corner.l));
    // Two still bands of light, one wide and one narrow.
    final light = Paint()..color = sheen.withValues(alpha: 0.4);
    canvas
      ..drawRRect(card, Paint()..color = base)
      ..save()
      ..clipRRect(card)
      ..drawPath(_band(size, 0.16, 0.2), light)
      ..drawPath(_band(size, 0.4, 0.045), light)
      ..restore();
  }

  @override
  bool shouldRepaint(_FoilPainter old) => base != old.base || sheen != old.sheen;
}

/// A slanted stripe across a card. [at] and [width] are shares of the card's width.
Path _band(Size size, double at, double width) {
  final slant = size.height * 0.5;
  final from = size.width * at, to = size.width * (at + width);
  return Path()
    ..moveTo(from + slant, 0)
    ..lineTo(to + slant, 0)
    ..lineTo(to - slant, size.height)
    ..lineTo(from - slant, size.height)
    ..close();
}

/// Light that runs across the foil every few seconds, to say there is something in there.
class _Shine extends StatelessWidget {
  const _Shine();

  static const _every = 3.4;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Ambient(
      builder: (context, seconds, _) => CustomPaint(
        size: Size.infinite,
        painter: _ShinePainter(
          Motion.travel.transform(((seconds % _every - 0.9) / 1.1).clamp(0, 1)),
          context.pal.isDark ? 0.13 : 0.5,
        ),
      ),
    ),
  );
}

class _ShinePainter extends CustomPainter {
  const _ShinePainter(this.t, this.strength);

  /// Nothing shows at 0 and at 1.
  final double t;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    canvas
      ..clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Corner.l)))
      ..drawPath(
        _band(size, -0.4 + 1.6 * t, 0.12),
        Paint()..color = Colors.white.withValues(alpha: strength),
      );
  }

  @override
  bool shouldRepaint(_ShinePainter old) => t != old.t || strength != old.strength;
}

class _TearPainter extends CustomPainter {
  const _TearPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 7.0;
    final paint = Paint()..color = color;
    final count = (size.height / step).floor();
    final from = (size.height - (count - 1) * step) / 2;
    for (var i = 0; i < count; i++) {
      canvas.drawCircle(Offset(size.width / 2, from + i * step), size.width / 2, paint);
    }
  }

  @override
  bool shouldRepaint(_TearPainter old) => color != old.color;
}

/// The colours of one capsule and of the pocket it leaves behind.
@immutable
final class _Look {
  const _Look({
    required this.top,
    required this.bottom,
    required this.gloss,
    required this.pocket,
    required this.well,
    required this.ink,
    required this.fill,
    required this.onFill,
  });

  _Look._of(Pal pal, {required Color top, required Color bottom, required double gloss, Color? ink})
    : this(
        top: top,
        bottom: bottom,
        gloss: gloss,
        // A pocket is a dent in the card, so it is darker than the card in both themes.
        pocket: pal.isDark ? pal.bg : pal.line,
        well: pal.isDark ? pal.bg : pal.surface,
        ink: ink ?? pal.ink,
        fill: pal.primary,
        onFill: pal.onPrimary,
      );

  _Look.bright(Pal pal) : this._of(pal, top: pal.accent, bottom: pal.primary, gloss: 0.42);

  _Look.quiet(Pal pal)
    : this._of(
        pal,
        top: Color.lerp(pal.surface, pal.primary, pal.isDark ? 0.24 : 0.1)!,
        bottom: Color.lerp(pal.surface, pal.primary, pal.isDark ? 0.34 : 0.2)!,
        gloss: pal.isDark ? 0.16 : 0.5,
      );

  _Look.off(Pal pal)
    : this._of(
        pal,
        top: pal.isDark ? pal.sunken : pal.line,
        bottom: pal.line,
        gloss: pal.isDark ? 0.08 : 0.3,
        ink: pal.muted,
      );

  final Color top, bottom;
  final double gloss;
  final Color pocket;

  /// The pocket once its capsule is gone, and the digit in it.
  final Color well, ink;

  /// The same after the right code.
  final Color fill, onFill;

  _Look copyWith({Color? well, required Color ink}) => _Look(
    top: top,
    bottom: bottom,
    gloss: gloss,
    pocket: pocket,
    well: well ?? this.well,
    ink: ink,
    fill: fill,
    onFill: onFill,
  );

  static _Look lerp(_Look from, _Look to, double t) => _Look(
    top: Color.lerp(from.top, to.top, t)!,
    bottom: Color.lerp(from.bottom, to.bottom, t)!,
    gloss: lerpDouble(from.gloss, to.gloss, t)!,
    pocket: Color.lerp(from.pocket, to.pocket, t)!,
    well: Color.lerp(from.well, to.well, t)!,
    ink: Color.lerp(from.ink, to.ink, t)!,
    fill: Color.lerp(from.fill, to.fill, t)!,
    onFill: Color.lerp(from.onFill, to.onFill, t)!,
  );

  (Color, Color, double, Color, Color, Color, Color, Color) get _all =>
      (top, bottom, gloss, pocket, well, ink, fill, onFill);

  @override
  bool operator ==(Object other) => other is _Look && _all == other._all;

  @override
  int get hashCode => _all.hashCode;
}

class _LookTween extends Tween<_Look> {
  _LookTween({super.end});

  @override
  _Look lerp(double t) => _Look.lerp(begin!, end!, t);
}

/// One capsule in its pocket. When it gets a [digit] the capsule gives, comes apart and
/// leaves the digit behind. Without a digit it closes again.
class _Pocket extends StatefulWidget {
  const _Pocket({
    required this.digit,
    required this.look,
    this.lift = 0,
    this.filled = false,
    this.spills = false,
    this.wave,
  });

  /// Empty while closed.
  final String digit;
  final _Look look;

  /// 1 for the next one to be typed, -1 while a finger is on it.
  final double lift;

  /// Turns the pocket into a solid capsule with the digit on it.
  final bool filled;

  /// Lets some of the medicine fly out.
  final bool spills;

  /// Its place in the wave that runs through the digits while they are being checked.
  final int? wave;

  @override
  State<_Pocket> createState() => _PocketState();
}

class _PocketState extends State<_Pocket> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
    reverseDuration: const Duration(milliseconds: 280),
    value: widget.digit.isEmpty ? 0 : 1,
  );

  /// Stays while the capsule closes over it.
  late String _digit = widget.digit;

  @override
  void didUpdateWidget(_Pocket old) {
    super.didUpdateWidget(old);
    if (widget.digit.isNotEmpty) _digit = widget.digit;
    if (widget.digit.isEmpty == old.digit.isEmpty) return;
    final open = widget.digit.isNotEmpty;
    if (Motion.reduced(context)) {
      _run.value = open ? 1 : 0;
    } else {
      open ? _run.forward() : _run.reverse();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: _LookTween(end: widget.look),
    duration: Motion.quick,
    builder: (context, look, _) => Springy(
      target: widget.lift,
      spring: Motion.bouncy,
      builder: (context, lift, _) => Springy(
        target: widget.filled ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, fill, _) => AnimatedBuilder(
          animation: _run,
          builder: (context, _) {
            final t = _run.value;
            return CustomPaint(
              painter: _PocketPainter(t: t, lift: lift, fill: fill, look: look),
              foregroundPainter: widget.spills ? _SpillPainter(t: t, look: look) : null,
              child: t < 0.16 ? const SizedBox.expand() : _number(look, t, fill),
            );
          },
        ),
      ),
    ),
  );

  Widget _number(_Look look, double t, double fill) {
    final size = Motion.pop.transform(((t - 0.16) / 0.55).clamp(0, 1));
    // Turns light as the halves close behind it.
    final ink = Color.lerp(look.ink, look.onFill, ((fill - 0.6) / 0.35).clamp(0, 1))!;
    return _Wave(
      place: widget.wave,
      child: FractionallySizedBox(
        heightFactor: 0.56,
        child: FittedBox(
          child: Transform.scale(
            scale: 0.3 + 0.7 * size,
            child: Text(
              _digit,
              textScaler: TextScaler.noScaling,
              style: numberStyle(32, color: ink.withValues(alpha: ((t - 0.16) / 0.16).clamp(0, 1))),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lifts its child now and then, a little later than the neighbour on its left.
class _Wave extends StatelessWidget {
  const _Wave({required this.place, required this.child});

  /// Null lets it come to rest.
  final int? place;
  final Widget child;

  @override
  Widget build(BuildContext context) => Springy(
    target: place == null ? 0 : 1,
    builder: (context, much, child) => much == 0
        ? child!
        : Ambient(
            builder: (context, seconds, child) {
              final beat = math.sin((seconds * 1.1 - (place ?? 0) * 0.11) * 2 * math.pi);
              return Transform.translate(
                offset: Offset(0, -6 * much * math.max(beat, 0)),
                child: child,
              );
            },
            child: child,
          ),
    child: child,
  );
}

/// [t] runs from a closed capsule at 0, through a squash, to an empty pocket at 1.
class _PocketPainter extends CustomPainter {
  const _PocketPainter({
    required this.t,
    required this.lift,
    required this.fill,
    required this.look,
  });

  final double t;
  final double lift;
  final double fill;
  final _Look look;

  static final _shade = Paint()..color = Colors.black.withValues(alpha: 0.1);

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final squash = math.sin(math.pi * math.min(t / 0.36, 1)) + math.max(-lift, 0) * 0.7;
    final apart = Motion.out.transform(((t - 0.14) / 0.5).clamp(0, 1));
    // The halves meet at 1. What the spring has left goes into a little bounce.
    final puff = math.max(fill - 1, 0) * 0.7;
    final pocket = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w / 2));
    canvas
      ..save()
      ..translate(w / 2, h / 2)
      ..scale(1 + 0.07 * squash + puff, 1 - 0.1 * squash + puff)
      ..translate(-w / 2, -h / 2)
      ..drawRRect(pocket, Paint()..color = Color.lerp(look.pocket, look.well, apart)!)
      ..clipRRect(pocket)
      // The rim throws a little shade into the dent.
      ..drawPath(_outside(pocket, Offset(w * 0.03, w * 0.07)), _shade);
    if (apart < 1) {
      final capsule = pocket.deflate(w * (0.12 - 0.03 * math.max(lift, 0)));
      _halves(canvas, capsule, h * apart / 2, look.top, look.bottom, look.gloss);
    }
    if (fill > 0) {
      _halves(canvas, pocket, h * math.max(1 - fill, 0) / 2, look.fill, look.fill, 0);
    }
    canvas.restore();
  }

  /// Both halves of [capsule], each moved away from the middle by [apart].
  void _halves(Canvas canvas, RRect capsule, double apart, Color top, Color bottom, double gloss) {
    final w = capsule.width, middle = capsule.center.dy, out = capsule.outerRect.inflate(8);
    final line = Paint()
      ..color = Colors.white.withValues(alpha: gloss)
      ..strokeWidth = w * 0.1
      ..strokeCap = StrokeCap.round;
    for (final (way, color) in [(-1, top), (1, bottom)]) {
      final edge = middle + way * apart;
      final half = capsule.shift(Offset(0, way * apart));
      final x = half.left + w * 0.23;
      canvas
        ..save()
        ..clipRect(
          way < 0
              ? Rect.fromLTRB(out.left, out.top - apart, out.right, edge)
              : Rect.fromLTRB(out.left, edge, out.right, out.bottom + apart),
        )
        ..clipRRect(half)
        ..drawColor(color, BlendMode.srcOver)
        ..drawPath(_outside(half, Offset(-w * 0.15, -w * 0.08)), _shade);
      if (gloss > 0) {
        canvas.drawLine(
          Offset(x, edge + way * w * 0.13),
          Offset(x, way < 0 ? half.top + w * 0.4 : half.bottom - w * 0.4),
          line,
        );
      }
      canvas.restore();
    }
  }

  /// Everything that [shape] no longer covers when it is moved by [by].
  static Path _outside(RRect shape, Offset by) => Path()
    ..addRect(shape.outerRect.inflate(4))
    ..addRRect(shape.shift(by))
    ..fillType = PathFillType.evenOdd;

  @override
  bool shouldRepaint(_PocketPainter old) =>
      t != old.t || lift != old.lift || fill != old.fill || look != old.look;
}

/// Grains of medicine that jump out as the capsule opens.
class _SpillPainter extends CustomPainter {
  const _SpillPainter({required this.t, required this.look});

  final double t;
  final _Look look;

  /// Direction in turns, distance and size as shares of the pocket's width.
  static const _grains = [
    (0.96, 0.86, 0.07),
    (0.5, 0.92, 0.055),
    (0.87, 0.78, 0.045),
    (0.6, 0.8, 0.07),
    (0.04, 0.7, 0.04),
    (0.44, 0.68, 0.045),
    (0.78, 0.86, 0.035),
    (0.69, 0.9, 0.04),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final p = ((t - 0.12) / 0.88).clamp(0.0, 1.0);
    if (p == 0 || p == 1) return;
    final w = size.width, out = Motion.out.transform(p);
    for (final (i, (turn, far, grain)) in _grains.indexed) {
      final at =
          size.center(Offset.zero) +
          Offset.fromDirection(turn * 2 * math.pi, w * far * out) +
          Offset(0, w * 0.55 * p * p);
      canvas.drawCircle(
        at,
        w * grain * (1 - p * p),
        Paint()..color = i.isEven ? look.top : look.bottom,
      );
    }
  }

  @override
  bool shouldRepaint(_SpillPainter old) => t != old.t || look != old.look;
}
