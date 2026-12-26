import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'capsule_button.dart';
import 'empty.dart' show wholeWords;
import 'fields.dart';
import 'motion.dart';
import 'page.dart';
import 'pressable.dart';

/// Springs a sheet up from the bottom edge. Completes with what it was closed with, or
/// null when the person put it away.
///
/// Use it for things that belong to the screen behind it: a choice, a filter, a short
/// form. Close it from inside with `Navigator.pop(context, result)`, with the context the
/// [builder] is given.
///
/// The sheet is as tall as its content and scrolls when that does not fit. With [tall] it
/// takes nearly the whole screen and the content fills it, for a search field over a long
/// list: return a [ListView], or a [Column] with an [Expanded] list.
///
/// [padding] is the margin beside the content. Set it to zero for rows that run edge to
/// edge.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool tall = false,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: Gap.page),
}) => _open(context, builder: builder, title: title, tall: tall, padding: padding);

/// Closes the sheet or page that [context] is on, with [result], once its work is done. When that
/// took a moment, somebody may have put it away already: it is on its way out then, and another
/// pop would close whatever is behind it.
void popIfOnTop<T extends Object?>(BuildContext context, [T? result]) {
  if (isOnTop(context)) Navigator.pop(context, result);
}

/// Whether nothing lies over the sheet or page that [context] is on, and it is not on its way out.
bool isOnTop(BuildContext context) => ModalRoute.isCurrentOf(context) ?? false;

/// Asks before something that matters. True only when the person says yes.
///
/// Word [confirm] and [cancel] as what will happen: "Cancel order" and "Keep order".
/// Set [danger] when it cannot be undone.
Future<bool> askFirst(
  BuildContext context, {
  required String title,
  String body = '',
  required String confirm,
  String cancel = 'Go back',
  bool danger = false,
}) async =>
    await _open<bool>(
      context,
      title: title,
      closable: false,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (body.isNotEmpty) _Body(body),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: confirm,
            tone: danger ? ButtonTone.danger : ButtonTone.primary,
            onPressed: () => Navigator.pop(context, true),
          ),
          const SizedBox(height: 10),
          CapsuleButton(
            label: cancel,
            tone: ButtonTone.soft,
            onPressed: () => Navigator.pop(context, false),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for a few words, such as why an order is being cancelled. Completes with the
/// trimmed text, or null when the person changed their mind.
///
/// [suggestions] show above the field as quick answers: one tap fills it in. With
/// [required] the button waits until there is something to send, otherwise an empty text
/// is a valid answer. Pass [initial] to edit words that already exist. Set [secret] to ask
/// for a password: it stays hidden and comes back exactly as typed.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String body = '',
  required String hint,
  required String confirm,
  List<String> suggestions = const [],
  bool required = true,
  int maxLength = 200,
  String initial = '',
  bool danger = false,
  bool secret = false,
}) => _open<String>(
  context,
  title: title,
  scrolls: false,
  builder: (context) => _TextQuestion(
    body: body,
    hint: hint,
    confirm: confirm,
    suggestions: suggestions,
    required: required,
    maxLength: maxLength,
    initial: initial,
    danger: danger,
    secret: secret,
  ),
);

Future<T?> _open<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required String? title,
  bool tall = false,
  bool? scrolls,
  bool closable = true,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: Gap.page),
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _SheetRoute<T>(
      builder: builder,
      title: title,
      tall: tall,
      scrolls: scrolls ?? !tall,
      closable: closable,
      padding: padding,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierColor: context.pal.scrim,
    ),
  );
}

class _SheetRoute<T> extends PopupRoute<T> {
  _SheetRoute({
    required this.builder,
    required this.title,
    required this.tall,
    required this.scrolls,
    required this.closable,
    required this.padding,
    required this.themes,
    required this.barrierColor,
  });

  final WidgetBuilder builder;
  final String? title;
  final bool tall;

  /// The sheet scrolls its content. Off when the content has a list of its own, which gets
  /// the sheet's scroll controller as the primary one.
  final bool scrolls;

  /// Show a close button beside the title. Off when the content has its own way out.
  final bool closable;
  final EdgeInsets padding;
  final CapturedThemes themes;

  @override
  final Color barrierColor;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => 'Close';
  @override
  Curve get barrierCurve => Curves.linear;
  @override
  Duration get transitionDuration => Motion.slow;

  static final _spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 430),
    bounce: 0.2,
  );

  /// How far up the sheet is: 0 below the edge, 1 in place, a little more while it
  /// overshoots.
  Animation<double> get rise => controller!.view;

  /// Sheet heights a second, downwards, at the moment it was let go.
  double _speed = 0;

  bool get _still => Motion.reduced(navigator!.context);

  @override
  AnimationController createAnimationController() =>
      AnimationController.unbounded(vsync: navigator!, debugLabel: 'sheet');

  /// The barrier only understands 0 to 1.
  @override
  Animation<double> createAnimation() =>
      controller!.drive(Animatable.fromCallback((v) => v.clamp(0.0, 1.0)));

  @override
  Simulation createSimulation({required bool forward}) {
    if (_still) return _Fade(rise.value, forward ? 1 : 0);
    return forward ? _settling(0) : _Fall(rise.value, _speed);
  }

  Simulation _settling(double speed) =>
      SpringSimulation(_spring, rise.value, 1, speed, snapToEnd: true);

  void moveTo(double value) => controller!.value = value;

  void settle(double speed) =>
      controller!.animateWith(_still ? _Fade(rise.value, 1) : _settling(speed));

  Future<void> leave(double speed) async {
    _speed = speed;
    await navigator!.maybePop();
    if (!isActive) return;
    // Something inside wants to stay, for example to ask about words not saved yet.
    _speed = 0;
    settle(0);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(_Sheet(route: this));
}

/// Drops out of sight and keeps the speed the hand gave it.
class _Fall extends Simulation {
  // Closed by a button it starts with a nudge, so it is already moving on the first frame.
  _Fall(this.from, double speed) : speed = math.max(speed, 1.2);

  final double from;
  final double speed;

  /// Clears a full sheet in a little over 0.2 seconds.
  static const _gravity = 32.0;

  @override
  double x(double time) => math.max(0, from - speed * time - _gravity * time * time / 2);

  @override
  double dx(double time) => -speed - _gravity * time;

  @override
  bool isDone(double time) => x(time) <= 0;
}

/// Goes there evenly in a short, fixed time. Stands in for the spring when less movement
/// is asked for.
class _Fade extends Simulation {
  _Fade(this.from, this.to);

  final double from, to;

  static final _seconds = Motion.quick.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  double x(double time) => lerpDouble(from, to, (time / _seconds).clamp(0, 1))!;

  @override
  double dx(double time) => (to - from) / _seconds;

  @override
  bool isDone(double time) => time >= _seconds;
}

class _Sheet extends StatefulWidget {
  const _Sheet({required this.route});

  final _SheetRoute<Object?> route;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  late final _scroll = _SheetScroll(this);
  final _box = GlobalKey();

  final _content = GlobalKey();

  /// Letting go now closes the sheet.
  final _past = ValueNotifier(false);

  final _more = ValueNotifier<_More>((above: false, below: false, top: 0, bottom: 0));

  /// The finger is moving the sheet rather than the list in it.
  bool pulled = false;

  double get _height => (_box.currentContext!.findRenderObject()! as RenderBox).size.height;

  /// Moves the sheet with the finger, [dy] pixels down.
  void pull(double dy, {bool fromList = false}) {
    final rise = widget.route.rise.value;
    // Above its place it gives a little, like a rubber band.
    var to = rise - dy * (dy < 0 && rise >= 1 ? 0.2 : 1) / _height;
    pulled = true;
    if (fromList && to >= 1) {
      to = 1;
      pulled = false;
    }
    widget.route.moveTo(to);
    final past = (1 - to) * _height > math.min(150, _height * 0.4);
    if (past == _past.value) return;
    _past.value = past;
    past ? Haptics.snap() : Haptics.tick();
  }

  /// Lets go at [speed] pixels a second, down.
  void release(double speed) {
    pulled = false;
    final leaves = speed > 700 || (_past.value && speed > -300);
    leaves ? widget.route.leave(speed / _height) : widget.route.settle(-speed / _height);
    _past.value = false;
  }

  bool _look(ViewportNotificationMixin note, ScrollMetrics metrics, BuildContext? list) {
    if (note.depth > 0 || metrics.axis != Axis.vertical) return false;
    // A long text field scrolls too, but has edges of its own.
    if (list?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final box = list?.findRenderObject(), room = _content.currentContext?.findRenderObject();
    if (box is! RenderBox || room is! RenderBox) return false;
    final top = box.localToGlobal(Offset.zero, ancestor: room).dy;
    _more.value = (
      above: metrics.extentBefore > 1,
      below: metrics.extentAfter > 1,
      top: math.max(0, top),
      bottom: math.max(0, room.size.height - top - box.size.height),
    );
    return false;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _past.dispose();
    _more.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final pal = context.pal;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // The keyboard already covers the home indicator.
    final foot = math.max(math.max(media.viewPadding.bottom, 12) + Gap.s - keyboard, Gap.m);
    final room = media.size.height - media.viewPadding.top - Gap.l;
    final still = Motion.reduced(context);

    final content = MediaQuery(
      data: media
          .removePadding(removeTop: true, removeBottom: true)
          .removeViewInsets(removeBottom: true),
      child: Builder(builder: route.builder),
    );

    final body = Column(
      mainAxisSize: route.tall ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: route.title,
          closable: route.closable,
          past: _past,
          // With the keyboard up on a small phone, huge words would leave no room to type.
          most: ((room - keyboard) / 280).clamp(1, 1.6),
        ),
        Flexible(
          fit: route.tall ? FlexFit.tight : FlexFit.loose,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) => _look(n, n.metrics, n.context),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (n) => _look(n, n.metrics, n.context),
              child: _Edges(
                more: _more,
                buttons: route.scrolls ? ButtonGround.heightOf(context) : 0,
                child: KeyedSubtree(
                  key: _content,
                  child: route.scrolls
                      ? SingleChildScrollView(
                          controller: _scroll,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: route.padding + EdgeInsets.only(bottom: foot),
                          child: content,
                        )
                      : PrimaryScrollController(
                          controller: _scroll,
                          child: Padding(padding: route.padding, child: content),
                        ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: keyboard + (route.scrolls ? 0 : foot)),
      ],
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: AnimatedBuilder(
        animation: route.rise,
        builder: (context, child) => still
            ? Opacity(opacity: route.rise.value.clamp(0, 1), child: child)
            : FractionalTranslation(translation: Offset(0, 1 - route.rise.value), child: child),
        child: RepaintBoundary(
          key: _box,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: kReadable,
              maxHeight: room,
              minHeight: route.tall ? room : 0,
            ),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: route.title,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onVerticalDragUpdate: (d) => pull(d.delta.dy),
                onVerticalDragEnd: (d) => release(d.primaryVelocity ?? 0),
                onVerticalDragCancel: () => pulled ? release(0) : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Reaches below the screen, so no gap shows when the spring overshoots.
                    Positioned.fill(
                      bottom: -120,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: pal.surface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(Corner.sheet),
                          ),
                        ),
                      ),
                    ),
                    Material(type: MaterialType.transparency, child: body),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.closable,
    required this.past,
    required this.most,
  });

  final String? title;
  final bool closable;
  final ValueNotifier<bool> past;

  /// How far the title follows the reader's text size.
  final double most;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    void close() => Navigator.maybePop(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          // Beside a title there is a real button for this, or an answer that does it.
          button: title == null,
          label: title == null ? 'Close' : null,
          onTap: title == null ? close : null,
          child: SizedBox(
            height: 28,
            child: Center(
              child: ValueListenableBuilder(
                valueListenable: past,
                builder: (context, past, _) => Springy(
                  target: past ? 1 : 0,
                  spring: Motion.bouncy,
                  builder: (context, t, _) => CustomPaint(
                    size: const Size(44, 5),
                    painter: _GripPainter(
                      part: t,
                      rest: Color.lerp(pal.line, pal.muted, 0.4)!,
                      a: pal.primary,
                      b: pal.accent,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (title case final title?)
          Padding(
            // The button's circle is 2 smaller than its touch area on every side.
            padding: EdgeInsets.fromLTRB(Gap.page, 2, closable ? Gap.page - 2 : Gap.page, Gap.s),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: Semantics(
                        header: true,
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final style = context.text.headlineMedium!;
                            return Text(
                              title,
                              style: style,
                              textScaler: wholeWords(
                                context,
                                title,
                                style: style,
                                room: box.maxWidth,
                                most: most,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                if (closable) ...[
                  const SizedBox(width: Gap.s),
                  RoundButton(
                    icon: Icons.close_rounded,
                    label: 'Close',
                    onTap: close,
                    color: pal.sunken,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// The handle: one quiet capsule. Pulled far enough to close the sheet, it comes apart
/// into its two colours.
class _GripPainter extends CustomPainter {
  const _GripPainter({required this.part, required this.rest, required this.a, required this.b});

  final double part;
  final Color rest, a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final t = part.clamp(0.0, 1.0);
    if (t == 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = rest);
      return;
    }
    final gap = math.max(0.0, part) * 4, mid = size.width / 2;
    canvas
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(-gap, 0, mid - gap, size.height),
          topLeft: r,
          bottomLeft: r,
        ),
        Paint()..color = Color.lerp(rest, a, t)!,
      )
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(mid + gap, 0, size.width + gap, size.height),
          topRight: r,
          bottomRight: r,
        ),
        Paint()..color = Color.lerp(rest, b, t)!,
      );
  }

  @override
  bool shouldRepaint(_GripPainter old) =>
      part != old.part || rest != old.rest || a != old.a || b != old.b;
}

/// Whether the list in a sheet runs on past its top and its bottom, and how far those are
/// from the edges of the space below the title.
typedef _More = ({bool above, bool below, double top, double bottom});

/// A hairline where content has slipped under what is above it, and a short fade where it
/// is cut off below.
class _Edges extends StatelessWidget {
  const _Edges({required this.more, required this.buttons, required this.child});

  final ValueNotifier<_More> more;

  /// Room at the lower end that the phone's own buttons need for themselves.
  final double buttons;
  final Widget child;

  static const _fade = 28.0;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: more,
    builder: (context, more, child) {
      final pal = context.pal;
      return Stack(
        children: [
          child!,
          Positioned(
            left: 0,
            right: 0,
            top: more.top,
            height: 1,
            child: AnimatedContainer(
              duration: Motion.quick,
              color: pal.line.withValues(alpha: more.above ? 1 : 0),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: more.bottom,
            height: _fade + buttons,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: Motion.quick,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, _fade / (_fade + buttons)],
                    colors: [
                      pal.surface.withValues(alpha: 0),
                      pal.surface.withValues(alpha: more.below ? 1 : 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    child: child,
  );
}

/// Hands a drag over to the sheet while the list in it is already at the top.
class _SheetScroll extends ScrollController {
  _SheetScroll(this.sheet);

  final _SheetState sheet;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SheetPosition(sheet, physics: physics, context: context, oldPosition: oldPosition);
}

class _SheetPosition extends ScrollPositionWithSingleContext {
  _SheetPosition(this.sheet, {required super.physics, required super.context, super.oldPosition});

  final _SheetState sheet;

  @override
  void applyUserOffset(double delta) {
    if (sheet.pulled || (delta > 0 && pixels <= minScrollExtent)) {
      sheet.pull(delta, fromList: true);
    } else {
      super.applyUserOffset(delta);
    }
  }

  @override
  void goBallistic(double velocity) {
    if (!sheet.pulled) return super.goBallistic(velocity);
    // Scroll speed counts upwards, the sheet's downwards.
    sheet.release(-velocity);
    super.goBallistic(0);
  }
}

class _Body extends StatelessWidget {
  const _Body(this.words);

  final String words;

  @override
  Widget build(BuildContext context) =>
      Text(words, style: context.text.bodyLarge!.copyWith(color: context.pal.muted));
}

class _TextQuestion extends StatefulWidget {
  const _TextQuestion({
    required this.body,
    required this.hint,
    required this.confirm,
    required this.suggestions,
    required this.required,
    required this.maxLength,
    required this.initial,
    required this.danger,
    required this.secret,
  });

  final String body;
  final String hint;
  final String confirm;
  final List<String> suggestions;
  final bool required;
  final int maxLength;
  final String initial;
  final bool danger;
  final bool secret;

  @override
  State<_TextQuestion> createState() => _TextQuestionState();
}

class _TextQuestionState extends State<_TextQuestion> {
  late final _words = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  String get _answer => widget.secret ? _words.text : _words.text.trim();
  bool get _ready => !widget.required || _answer.isNotEmpty;

  void _send() {
    if (_ready) Navigator.pop(context, _answer);
  }

  void _pick(String words) {
    final same = _answer == words;
    _words.value = same
        ? TextEditingValue.empty
        : TextEditingValue(
            text: words,
            selection: TextSelection.collapsed(offset: words.length),
          );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          primary: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.body.isNotEmpty) ...[
                _Body(widget.body),
                const SizedBox(height: Gap.xl - Gap.xs),
              ] else
                const SizedBox(height: Gap.s),
              if (widget.suggestions.isNotEmpty) ...[
                ValueListenableBuilder(
                  valueListenable: _words,
                  builder: (context, _, _) => Wrap(
                    spacing: Gap.s,
                    runSpacing: Gap.s,
                    children: [
                      for (final (i, s) in widget.suggestions.indexed)
                        Arrive(
                          index: i + 1,
                          child: _Answer(s, chosen: _answer == s, onTap: () => _pick(s)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Gap.l),
              ],
              _field(),
            ],
          ),
        ),
      ),
      const SizedBox(height: Gap.l),
      // Stays in sight however long the words get and however tall the keyboard is.
      ValueListenableBuilder(
        valueListenable: _words,
        builder: (context, _, _) => CapsuleButton(
          label: widget.confirm,
          tone: widget.danger ? ButtonTone.danger : ButtonTone.primary,
          onPressed: _ready ? _send : null,
        ),
      ),
    ],
  );

  Widget _field() {
    // With quick answers on show, let the person see them before the keyboard.
    final autofocus = widget.suggestions.isEmpty;
    return widget.secret
        ? PasswordField(
            label: widget.hint,
            controller: _words,
            autofocus: autofocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _send(),
          )
        : AppField(
            hint: widget.hint,
            controller: _words,
            autofocus: autofocus,
            maxLines: 5,
            maxLength: widget.maxLength,
            capitalization: TextCapitalization.sentences,
            // One thought, not a letter: the Enter key sends it.
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _send(),
          );
  }
}

/// One quick answer above the field.
class _Answer extends StatelessWidget {
  const _Answer(this.words, {required this.chosen, required this.onTap});

  final String words;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    // A capsule on one line, and still a calm shape when large words need more.
    const shape = RoundedRectangleBorder(borderRadius: Corner.large);
    return Pressable(
      onTap: onTap,
      selected: chosen,
      depth: 0.94,
      shape: shape,
      child: AnimatedContainer(
        duration: Motion.quick,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: ShapeDecoration(shape: shape, color: chosen ? pal.primary : pal.soft),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            words,
            style: context.text.labelLarge!.copyWith(color: chosen ? pal.onPrimary : pal.onSoft),
          ),
        ),
      ),
    );
  }
}
