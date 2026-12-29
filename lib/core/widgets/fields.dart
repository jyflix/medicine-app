// The form fields of the app: the plain one, [AppField], with ready-made kinds for passwords,
// phone numbers and money, the check of a whole form, and the search box.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';
import 'numbers.dart';
import 'pressable.dart';

/// A text field for forms. The label rests inside and floats up when you type. When a
/// submit finds a problem the field shakes and says why underneath, and the message folds
/// away the moment it is fixed.
///
/// Put fields in a [Form] and submit with [checkForm]. There are ready-made ones for
/// passwords, phone numbers and money: [PasswordField], [PhoneField], [MobileField] and
/// [MoneyField].
///
/// ```dart
/// AppField(
///   label: 'Full name',
///   icon: Icons.person_rounded,
///   controller: _name,
///   capitalization: TextCapitalization.words,
///   autofillHints: const [AutofillHints.name],
///   textInputAction: TextInputAction.next,
///   validator: (name) => name!.trim().isEmpty ? 'Tell us your name.' : null,
/// )
/// ```
class AppField extends FormField<String> {
  const AppField({
    super.key,
    this.label,
    this.hint,
    this.helper,
    this.icon,
    this.leading,
    this.leadingWidth = 48,
    this.suffix,
    this.controller,
    super.initialValue,
    this.focusNode,
    super.validator,
    super.onSaved,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.keyboardType,
    this.textInputAction,
    this.capitalization = TextCapitalization.none,
    this.autofillHints,
    this.inputFormatters,
    this.maxLines = 1,
    this.maxLength,
    this.style,
    super.enabled,
    this.autofocus = false,
    this.obscure = false,
    String? error,
  }) : assert(controller == null || initialValue == null, 'Give the text to the controller.'),
       super(
         forceErrorText: error,
         autovalidateMode: AutovalidateMode.onUserInteractionIfError,
         builder: _build,
       );

  final String? label;

  /// An example, shown while the field is empty and you are in it.
  final String? hint;

  /// One quiet line underneath. A problem takes its place.
  final String? helper;
  final IconData? icon;

  /// Replaces [icon] with any small widget.
  final Widget? leading;

  /// Where the words begin behind [leading], for one that is wider than an icon.
  final double leadingWidth;

  /// On the right, such as a unit or a round button.
  final Widget? suffix;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Opens something instead of the keyboard, such as a date picker.
  final VoidCallback? onTap;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization capitalization;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;

  /// Above 1 it starts two lines tall and grows with the text up to this many.
  final int maxLines;

  /// Nothing more can be typed after this many. Counts down as you get close.
  final int? maxLength;

  /// Laid over the usual style of the typed text.
  final TextStyle? style;
  final bool autofocus;

  /// Shows dots instead of letters.
  final bool obscure;

  static Widget _build(FormFieldState<String> field) => (field as _AppFieldState)._field();

  @override
  FormFieldState<String> createState() => _AppFieldState();
}

class _AppFieldState extends FormFieldState<String> {
  final _shaker = GlobalKey<ShakerState>();
  TextEditingController? _ownText;
  FocusNode? _ownFocus;

  /// Starts counting down at this many letters left.
  static const _nearlyFull = 20;

  /// Set while one submit goes through all its fields.
  static bool _buzzed = false;

  @override
  AppField get widget => super.widget as AppField;

  TextEditingController get _text =>
      widget.controller ?? (_ownText ??= TextEditingController(text: widget.initialValue));
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    setValue(_text.text);
    _text.addListener(_onText);
  }

  @override
  void didUpdateWidget(AppField old) {
    super.didUpdateWidget(old);
    if (widget.controller != old.controller) {
      (old.controller ?? _ownText)?.removeListener(_onText);
      _text.addListener(_onText);
      setValue(_text.text);
    }
    if (widget.forceErrorText != null && widget.forceErrorText != old.forceErrorText) _refuse();
  }

  @override
  void dispose() {
    _text.removeListener(_onText);
    _ownText?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  /// Typing, autofill and changes made in code all come through here.
  void _onText() {
    if (_text.text != value) didChange(_text.text);
  }

  @override
  void reset() {
    _text.text = widget.initialValue ?? '';
    super.reset();
  }

  @override
  bool validate() {
    final fine = super.validate();
    // Forms that check themselves do so while a frame is made. A submit comes from a tap.
    final asked = switch (SchedulerBinding.instance.schedulerPhase) {
      SchedulerPhase.persistentCallbacks || SchedulerPhase.postFrameCallbacks => false,
      _ => true,
    };
    if (!fine && asked) _refuse();
    return fine;
  }

  void _refuse() {
    _shaker.currentState?.play();
    // Every wrong field shakes, but one buzz is enough.
    if (_buzzed) return;
    _buzzed = true;
    Haptics.error();
    scheduleMicrotask(() => _buzzed = false);
  }

  Widget _field() => _Kept(
    child: ListenableBuilder(
      listenable: _focus,
      builder: (context, _) {
        final field = _editable(active: _focus.hasFocus);
        final note = _note();
        // One thing for a screen reader, as large as it looks. Without a node of its own a text
        // field spreads over the whole form around it.
        return Semantics(
          container: true,
          // A hint that stands in for a label is out of sight as soon as something is typed.
          label: widget.label == null && _text.text.isNotEmpty ? widget.hint : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Shaker(
                key: _shaker,
                child: Semantics(hint: errorText, child: field),
              ),
              Unfold(child: note),
            ],
          ),
        );
      },
    ),
  );

  Widget _editable({required bool active}) {
    final pal = context.pal;
    final theme = InputDecorationTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final base = context.text.bodyLarge!;
    final quiet = base.copyWith(color: pal.muted);
    final tone = hasError
        ? pal.bad
        : active
        ? pal.primaryText
        : pal.muted;
    final lines = math.max(widget.maxLines, 1);
    // Words get help from the keyboard. Addresses, numbers and secrets must stay as typed.
    final prose = switch (widget.keyboardType) {
      null || TextInputType.text || TextInputType.multiline => !widget.obscure,
      _ => false,
    };

    final label = widget.label;
    // What the decorator sets aside for a label that has floated up.
    final above = label == null ? 0.0 : scaler.scale(4 + 0.75 * base.fontSize!);
    final up = active || _text.text.isNotEmpty;
    final (top, bottom) = label == null ? (17.0, 17.0) : (9.0, 8.0);
    InputBorder? edge(InputBorder? border) =>
        label != null && border is OutlineInputBorder ? _Well.of(border) : border;
    final lead =
        widget.leading ??
        (widget.icon == null ? null : Icon(widget.icon, size: _beside(context).scale(22)));

    return Stack(
      children: [
        TextField(
          controller: _text,
          focusNode: _focus,
          style: base
              .merge(widget.style)
              .copyWith(color: widget.enabled ? pal.ink : pal.muted, height: base.height),
          enabled: widget.enabled,
          readOnly: widget.onTap != null,
          showCursor: widget.onTap == null,
          onTap: widget.onTap,
          obscureText: widget.obscure,
          autofocus: widget.autofocus,
          autocorrect: prose,
          enableSuggestions: prose,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          textCapitalization: widget.capitalization,
          autofillHints: widget.enabled ? widget.autofillHints : null,
          inputFormatters: widget.inputFormatters,
          minLines: lines > 1 ? 2 : 1,
          maxLines: lines,
          maxLength: widget.maxLength,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          // Keeps the whole field clear of the keyboard and of a pinned button.
          scrollPadding: EdgeInsets.fromLTRB(20, 44, 20, MediaQuery.paddingOf(context).bottom + 44),
          decoration: InputDecoration(
            label: label == null
                ? null
                : _Label(label, up: up, above: above, tall: scaler.scale(base.fontSize!)),
            hint: widget.hint == null
                ? null
                // Waits until the label has moved out of the way.
                : AnimatedOpacity(
                    opacity: label == null || up ? 1 : 0,
                    duration: Motion.base,
                    curve: const Interval(0.45, 1),
                    child: Text(
                      widget.hint!,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                  ),
            labelStyle: quiet,
            floatingLabelStyle: base.copyWith(color: tone, fontWeight: FontWeight.w600),
            alignLabelWithHint: true,
            contentPadding: EdgeInsetsDirectional.fromSTEB(
              lead == null ? 14 : widget.leadingWidth,
              top,
              14,
              bottom,
            ),
            // Only marks the field as wrong. The words unfold below it.
            error: hasError ? const SizedBox.shrink() : null,
            counterText: '',
            suffixIcon: widget.suffix == null
                ? null
                // The keyboard's Next key should go to the next field, not to a button.
                : ExcludeFocusTraversal(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: widget.suffix,
                    ),
                  ),
            border: edge(theme.border),
            enabledBorder: edge(theme.enabledBorder),
            focusedBorder: edge(theme.focusedBorder),
            errorBorder: edge(theme.errorBorder),
            focusedErrorBorder: edge(theme.focusedErrorBorder),
          ),
        ),
        if (lead != null)
          PositionedDirectional(
            start: 4,
            top: 0,
            width: widget.leadingWidth,
            // As tall as a field of one line, so it stays beside the first one.
            height:
                top +
                above +
                scaler.scale(widget.style?.fontSize ?? base.fontSize!) * base.height! +
                bottom,
            child: IgnorePointer(
              child: _Lead(active: active, color: tone, child: lead),
            ),
          ),
      ],
    );
  }

  /// The line underneath: a problem or the helper, and how many letters are left.
  Widget? _note() {
    final pal = context.pal;
    final words = errorText ?? widget.helper;
    final left = switch (widget.maxLength) {
      final max? => max - _text.text.characters.length,
      null => _nearlyFull + 1,
    };
    final short = left <= _nearlyFull && widget.enabled;
    if (words == null && !short) return null;
    final style = context.text.bodySmall!;
    return Padding(
      key: ValueKey((words, hasError)),
      padding: const EdgeInsets.fromLTRB(18, 7, 18, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasError) ...[
            SizedBox(
              height: MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!,
              child: Icon(Icons.error_rounded, size: 17, color: pal.bad, applyTextScaling: true),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: words == null
                ? const SizedBox.shrink()
                : Semantics(
                    // Where the phone cannot be told what to say, it notices by itself.
                    liveRegion: hasError && !MediaQuery.supportsAnnounceOf(context),
                    child: Text(words, style: hasError ? style.copyWith(color: pal.bad) : style),
                  ),
          ),
          if (short) ...[
            const SizedBox(width: Gap.m),
            RollingNumber(
              value: math.max(left, 0),
              suffix: ' left',
              style: numberStyle(
                13,
                weight: FontWeight.w600,
                color: left > 0 ? pal.muted : pal.bad,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Checks every field in [form]. The ones that need fixing shake and say why, and the
/// first of them gets the cursor. Returns whether everything is fine:
///
/// ```dart
/// CapsuleButton(label: 'Save', onPressed: () => checkForm(_form) ? _save() : null)
/// ```
bool checkForm(GlobalKey<FormState> form) {
  final wrong = form.currentState!.validateGranularly();
  if (wrong.isEmpty) return true;
  final first = wrong.first;
  if (first is _AppFieldState && first.widget.onTap == null) {
    // The field scrolls itself into view when it gets the cursor.
    first._focus.requestFocus();
  } else {
    unawaited(
      Scrollable.ensureVisible(
        first.context,
        alignment: 0.3,
        duration: Motion.reduced(first.context) ? Duration.zero : Motion.base,
        curve: Motion.out,
      ),
    );
  }
  return false;
}

/// For what stands beside the words. It grows with large text, but never crowds it out.
TextScaler _beside(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.45);

/// Keeps a field and what was typed in it when it scrolls out of sight in a long form.
class _Kept extends StatefulWidget {
  const _Kept({required this.child});

  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// The theme's field outline for fields with a label. A normal outline lifts the label
/// onto its edge, which looks torn on a filled field. This one keeps it inside.
class _Well extends OutlineInputBorder {
  const _Well({super.borderSide, super.borderRadius});

  _Well.of(OutlineInputBorder border)
    : super(borderSide: border.borderSide, borderRadius: border.borderRadius);

  @override
  bool get isOutline => false;

  @override
  _Well copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) => _Well(
    borderSide: borderSide ?? this.borderSide,
    borderRadius: borderRadius ?? this.borderRadius,
  );

  @override
  _Well scale(double t) => _Well(borderSide: borderSide.scale(t), borderRadius: borderRadius * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => switch (super.lerpFrom(a, t)) {
    final OutlineInputBorder border => _Well.of(border),
    final other => other,
  };

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => switch (super.lerpTo(b, t)) {
    final OutlineInputBorder border => _Well.of(border),
    final other => other,
  };

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) => super.paint(canvas, rect, textDirection: textDirection);
}

/// The name of a field. Rests in the middle of it and rises to the top. The decorator does
/// the shrinking; left alone it would rest on the line of the typed text, which is lower.
class _Label extends StatelessWidget {
  const _Label(this.text, {required this.up, required this.above, required this.tall});

  final String text;
  final bool up;
  final double above;

  /// Its height in full size. The decorator adds nothing between lines.
  final double tall;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(end: up ? 0.0 : 1.0),
    // In step with the decorator.
    duration: const Duration(milliseconds: 167),
    curve: Curves.fastOutSlowIn,
    builder: (context, t, child) =>
        Transform.translate(offset: Offset(0, -above / 2 * t), child: child),
    // Large letters on a small phone would cut a long name short. It gets smaller instead.
    child: SizedBox(
      height: tall,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(text, maxLines: 1),
      ),
    ),
  );
}

/// The icon at the start of a field. Takes on the field's colour and perks up a little
/// while the cursor is there.
class _Lead extends StatelessWidget {
  const _Lead({required this.active, required this.color, required this.child});

  final bool active;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Springy(
    target: active ? 1.12 : 1,
    spring: Motion.bouncy,
    builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
    child: Center(
      child: TweenAnimationBuilder(
        tween: ColorTween(end: color),
        duration: Motion.quick,
        builder: (context, color, child) => IconTheme.merge(
          data: IconThemeData(color: color),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: color),
            child: child!,
          ),
        ),
        child: child,
      ),
    ),
  );
}

/// A password, hidden behind an eye that opens to show it.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    this.label = 'Password',
    this.helper,
    this.controller,
    this.validator,
    this.onSubmitted,
    this.textInputAction,
    this.isNew = false,
    this.autofocus = false,
  });

  final String label;
  final String? helper;
  final TextEditingController? controller;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  /// True when choosing a password, so the phone offers to make and save a strong one.
  final bool isNew;
  final bool autofocus;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AppField(
      label: widget.label,
      helper: widget.helper,
      icon: Icons.lock_rounded,
      controller: widget.controller,
      validator: widget.validator,
      onSubmitted: widget.onSubmitted,
      textInputAction: widget.textInputAction,
      keyboardType: TextInputType.visiblePassword,
      autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
      autofocus: widget.autofocus,
      obscure: !_shown,
      suffix: Pressable(
        shape: const CircleBorder(),
        depth: 0.9,
        label: _shown ? 'Hide password' : 'Show password',
        onTap: () => setState(() => _shown = !_shown),
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: Springy(
              target: _shown ? 1 : 0,
              spring: Motion.bouncy,
              builder: (context, open, _) => CustomPaint(
                size: Size.square(_beside(context).scale(23)),
                painter: _EyePainter(
                  open: open,
                  color: Color.lerp(pal.muted, pal.primaryText, open.clamp(0, 1))!,
                  behind: pal.sunken,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An eye shaped like a capsule. The lower lid stays where it is and the upper one comes
/// down to meet it. [open] is 0 when shut, a curved line with lashes, and 1 when open.
class _EyePainter extends CustomPainter {
  const _EyePainter({required this.open, required this.color, required this.behind});

  final double open;
  final Color color;
  final Color behind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, r = w * 0.27;
    final wide = math.max(open, 0.0);
    // Shut, all of it hangs below the middle, so it moves up to look centred.
    final y = size.height / 2 - r * 0.72 * (1 - math.min(wide, 1));
    // The upper lid: 1 is its highest point and -1 lies on the lower lid.
    final lid = wide * 2 - 1;
    // Makes a curve pass for a quarter of a circle.
    final k = r * 0.5523;
    final eye = Path()
      ..moveTo(0, y)
      ..cubicTo(0, y + k, r - k, y + r, r, y + r)
      ..lineTo(w - r, y + r)
      ..cubicTo(w - r + k, y + r, w, y + k, w, y)
      ..cubicTo(w, y - k * lid, w - r + k, y - r * lid, w - r, y - r * lid)
      ..lineTo(r, y - r * lid)
      ..cubicTo(r - k, y - r * lid, 0, y - k * lid, 0, y)
      ..close();
    final fill = Paint()..color = color;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.09
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final lash = w * 0.17 * (1 - wide * 2).clamp(0.0, 1.0);
    if (lash > 0) {
      for (final (x, lean) in [(r * 0.55, -0.7), (w / 2, 0.0), (w - r * 0.55, 0.7)]) {
        final root = Offset(x, x == w / 2 ? y + r : y + r * 0.9);
        canvas.drawLine(root, root + Offset(lean * lash, lash), line);
      }
    }
    canvas
      ..drawPath(eye, fill)
      ..drawPath(eye, line);
    if (wide <= 0.05) return;
    final middle = Offset(w / 2, y);
    canvas
      ..save()
      ..clipPath(eye)
      ..drawCircle(middle, w * 0.215, Paint()..color = behind)
      ..drawCircle(middle, w * 0.115, fill)
      ..restore();
  }

  @override
  bool shouldRepaint(_EyePainter old) =>
      open != old.open || color != old.color || behind != old.behind;
}

/// A phone number, grouped as you type: 98765 43210. Checks that it has 8 to 15 digits. To sign in
/// with a mobile number there is [MobileField].
class PhoneField extends StatelessWidget {
  const PhoneField({
    super.key,
    this.label = 'Mobile number',
    this.helper,
    this.controller,
    this.initialValue,
    this.validator = check,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
  });

  final String label;
  final String? helper;
  final TextEditingController? controller;
  final String? initialValue;

  /// Replaces [check], for example when the number may be left out.
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  /// What is wrong with [phone], or null when it has the 8 to 15 digits of a phone number.
  static String? check(String? phone) => switch (_Grouped.only(phone ?? '', '0123456789').length) {
    >= 8 && <= 15 => null,
    _ => 'Enter a valid phone number',
  };

  @override
  Widget build(BuildContext context) => AppField(
    label: label,
    helper: helper,
    icon: Icons.phone_rounded,
    style: numberStyle(17, weight: FontWeight.w500),
    controller: controller,
    initialValue: switch (initialValue) {
      final phone? => _phone(_Grouped.only(phone, _dialled)),
      null => null,
    },
    validator: validator,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    textInputAction: textInputAction,
    keyboardType: TextInputType.phone,
    autofillHints: const [AutofillHints.telephoneNumber],
    inputFormatters: const [_Grouped(_dialled, _phone)],
  );

  static const _dialled = '0123456789+';

  static String _phone(String typed) {
    final withCode = typed.startsWith('+');
    var digits = typed.replaceAll('+', '');
    if (digits.length > 15) digits = digits.substring(0, 15);
    // Other countries have codes of other lengths, and group their numbers in other ways.
    if (withCode && (digits.length <= 2 || !digits.startsWith('91'))) return '+$digits';
    // Only the last ten are the number itself. What comes before is a country code or a 0.
    final code = withCode ? 2 : math.max(digits.length - 10, 0);
    return [
      if (withCode) '+${digits.substring(0, code)}' else if (code > 0) digits.substring(0, code),
      if (digits.length <= code + 5)
        digits.substring(code)
      else ...[
        digits.substring(code, code + 5),
        digits.substring(code + 5),
      ],
    ].join(' ');
  }
}

/// The mobile number somebody signs in with. The +91 stands in front already, so there are ten
/// digits to type, grouped as you go: 98765 43210.
class MobileField extends StatelessWidget {
  const MobileField({
    super.key,
    this.helper,
    this.controller,
    this.validator = check,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
  });

  final String? helper;
  final TextEditingController? controller;

  /// Replaces [check], for example when there is more that may be wrong.
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  /// What is wrong with [phone], or null when it has the ten digits of a mobile number.
  static String? check(String? phone) =>
      _Grouped.only(phone ?? '', _digits).length == 10 ? null : 'Enter a 10-digit mobile number';

  static const _digits = '0123456789', _size = 19.0;

  /// The first ten of the [typed] digits, without a code or a 0 that came along with a number that
  /// was pasted or filled in by the phone.
  static String _group(String typed) {
    final code = switch (typed.length) {
      12 when typed.startsWith('91') => 2,
      11 when typed.startsWith('0') => 1,
      _ => 0,
    };
    final digits = typed.substring(code, math.min(typed.length, code + 10));
    return digits.length <= 5 ? digits : '${digits.substring(0, 5)} ${digits.substring(5)}';
  }

  @override
  Widget build(BuildContext context) {
    final style = numberStyle(_size, weight: FontWeight.w600);
    final scaler = _beside(context);
    return AppField(
      hint: 'Mobile number',
      helper: helper,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Gap.m,
        children: [
          Text('+91', textScaler: scaler, style: style),
          SizedBox(width: 1.5, height: 24, child: ColoredBox(color: context.pal.line)),
        ],
      ),
      leadingWidth: scaler.scale(_size) * 1.8 + 44,
      style: style,
      controller: controller,
      validator: validator,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: textInputAction,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.telephoneNumber],
      inputFormatters: const [_Grouped(_digits, _group)],
    );
  }
}

/// An amount of money. Shows the currency, groups thousands as you type and hands you
/// [Money], never text.
///
/// ```dart
/// MoneyField(label: 'Price', value: _price, onChanged: (price) => _price = price)
/// ```
class MoneyField extends StatefulWidget {
  const MoneyField({
    super.key,
    this.value,
    this.onChanged,
    this.label = 'Amount',
    this.helper,
    this.focusNode,
    this.validator,
    this.onSubmitted,
    this.textInputAction,
    this.autofocus = false,
    this.large = false,
  });

  /// Null when empty.
  final Money? value;
  final ValueChanged<Money?>? onChanged;
  final String label;
  final String? helper;
  final FocusNode? focusNode;

  /// Null means the field is empty.
  final String? Function(Money? amount)? validator;
  final ValueChanged<Money?>? onSubmitted;
  final TextInputAction? textInputAction;
  final bool autofocus;

  /// For an amount that is what a page is about, such as a price.
  final bool large;

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final _text = TextEditingController(text: _write(widget.value));

  static String _write(Money? amount) =>
      amount == null ? '' : amount.format().replaceFirst(Money.symbol, '');

  static Money? _read(String? text) {
    final amount = double.tryParse((text ?? '').replaceAll(',', ''));
    return amount == null ? null : Money.of(amount);
  }

  /// Groups the whole part and allows two digits after the point.
  static String _group(String typed) {
    final [whole, ...rest] = typed.split('.');
    final digits = whole.replaceFirst(RegExp('^0+(?=.)'), '');
    // Nine digits, so 99,99,99,999 at most. Anything longer is a slip of the finger.
    final amount = int.tryParse(digits.substring(0, math.min(digits.length, 9)));
    final paise = rest.join();
    return [
      amount == null ? (rest.isEmpty ? '' : '0') : _write(Money.of(amount)),
      if (rest.isNotEmpty) paise.substring(0, math.min(paise.length, 2)),
    ].join('.');
  }

  @override
  void didUpdateWidget(MoneyField old) {
    super.didUpdateWidget(old);
    if (widget.value == old.value) return;
    // After this frame: a form around it must not hear of a change while it is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Someone halfway through "12.5" must not have it rewritten under their thumbs.
      if (mounted && widget.value != _read(_text.text)) _text.text = _write(widget.value);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppField(
    label: widget.label,
    hint: '0',
    helper: widget.helper,
    leading: Text(
      Money.symbol,
      textScaler: _beside(context),
      style: numberStyle(widget.large ? 22 : 19, weight: FontWeight.w600),
    ),
    leadingWidth: widget.large ? 42 : 48,
    style: numberStyle(widget.large ? 22 : 17, weight: FontWeight.w600),
    controller: _text,
    focusNode: widget.focusNode,
    validator: widget.validator == null ? null : (text) => widget.validator!(_read(text)),
    onChanged: (text) => widget.onChanged?.call(_read(text)),
    onSubmitted: (text) => widget.onSubmitted?.call(_read(text)),
    textInputAction: widget.textInputAction,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: const [_Grouped('0123456789.', _group)],
    autofocus: widget.autofocus,
  );
}

/// Puts spaces or commas into what is typed and keeps the cursor beside the same digit.
class _Grouped extends TextInputFormatter {
  const _Grouped(this.typed, this.write);

  /// Characters that come from the person. [write] adds the others.
  final String typed;
  final String Function(String typed) write;

  static String only(String text, String wanted) => text.split('').where(wanted.contains).join();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = write(only(newValue.text, typed));
    final cursor = newValue.selection.isValid ? newValue.selection.end : newValue.text.length;
    var before = only(newValue.text.substring(0, cursor), typed).length;
    var at = 0;
    while (at < text.length && before > 0) {
      if (typed.contains(text[at++])) before--;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
  }
}

/// The search box. It is a real text field, or with [onTap] a button that looks the same.
/// The one on the home screen and the one on the search page are a [Hero] together, so the
/// box glides from page to page.
///
/// ```dart
/// SearchPill(hint: 'Search for', examples: names, onTap: () => context.push(Paths.search))
/// SearchPill(hint: 'Name, ingredient or use', autofocus: true, onChanged: search)
/// ```
class SearchPill extends StatefulWidget {
  const SearchPill({
    super.key,
    this.controller,
    this.focusNode,
    this.hint = 'Search',
    this.examples = const [],
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.autofocus = false,
    this.trailing,
    this.heroTag = 'search',
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hint;

  /// Rotate after [hint], such as "Dolo 650" and "vitamin C" after "Search for".
  final List<String> examples;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Makes it a button that opens the search page.
  final VoidCallback? onTap;
  final bool autofocus;

  /// On the right, such as a [Pressable] camera icon.
  final Widget? trailing;

  /// Only counts with [onTap] or [autofocus], so a box that filters a list stays put.
  final Object? heroTag;

  @override
  State<SearchPill> createState() => _SearchPillState();
}

class _SearchPillState extends State<SearchPill> {
  /// Keeps the cursor and the keyboard while the box is in flight.
  final _field = GlobalKey();
  final _hint = GlobalKey<_SmoothHintState>();
  TextEditingController? _ownText;
  FocusNode? _ownFocus;

  TextEditingController get _text => widget.controller ?? (_ownText ??= TextEditingController());
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  /// Read aloud. Changing examples would only be noise.
  String get _name => widget.examples.isEmpty ? widget.hint : 'Search';

  @override
  void dispose() {
    _ownText?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    _focus.requestFocus();
    widget.onChanged?.call('');
  }

  @override
  Widget build(BuildContext context) {
    final pill = switch (widget.onTap) {
      final onTap? => Pressable(
        onTap: onTap,
        label: _name,
        depth: 0.98,
        shape: const StadiumBorder(),
        child: _PillShell(ring: 0, child: _inside(_padded(_examples()))),
      ),
      null => KeyedSubtree(key: _field, child: _editable()),
    };
    final glides =
        widget.heroTag != null &&
        (widget.onTap != null || widget.autofocus) &&
        context.findAncestorWidgetOfExactType<Hero>() == null;
    if (!glides) return pill;
    return Hero(
      tag: widget.heroTag!,
      createRectTween: (from, to) => RectTween(begin: from, end: to),
      placeholderBuilder: (context, size, child) => Visibility(
        visible: false,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        maintainInteractivity: true,
        child: child,
      ),
      flightShuttleBuilder: _fly,
      child: pill,
    );
  }

  Widget _editable() => Material(
    type: MaterialType.transparency,
    child: ListenableBuilder(
      listenable: Listenable.merge([_text, _focus]),
      builder: (context, _) => Springy(
        target: _focus.hasFocus ? 1 : 0,
        builder: (context, ring, child) => _PillShell(ring: ring, child: child!),
        child: _inside(
          TextField(
            controller: _text,
            focusNode: _focus,
            autofocus: widget.autofocus,
            autocorrect: false,
            textInputAction: TextInputAction.search,
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
            style: context.text.bodyLarge,
            decoration: InputDecoration(
              hint: Semantics(label: _name, excludeSemantics: true, child: _examples()),
              isCollapsed: true,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(vertical: 15),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _examples() => SmoothHint(
    key: _hint,
    lead: widget.hint,
    examples: widget.examples,
    style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
  );

  static Widget _padded(Widget words) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: words);

  /// Everything to the right of the magnifying glass.
  Widget _inside(Widget words) => Row(
    children: [
      Expanded(child: words),
      const SizedBox(width: 4),
      if (widget.onTap == null) _ClearButton(shown: _text.text.isNotEmpty, onTap: _clear),
      ?widget.trailing,
      SizedBox(width: widget.onTap == null || widget.trailing != null ? 4 : 18),
    ],
  );

  /// The box as it is this moment, for the flight.
  Widget _still() {
    final typed = _text.text;
    return _inside(
      _padded(
        Text(
          typed.isEmpty ? _hint.currentState?.words ?? widget.hint : typed,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodyLarge!.copyWith(
            color: typed.isEmpty ? context.pal.muted : context.pal.ink,
          ),
        ),
      ),
    );
  }

  /// The words of one page make way for those of the other. The ring comes with the cursor.
  static Widget _fly(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    Widget? still(BuildContext hero) => hero.findAncestorStateOfType<_SearchPillState>()?._still();
    final push = direction == HeroFlightDirection.push;
    final below = still(push ? from : to), above = still(push ? to : from);
    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) => _PillShell(
          ring: animation.value,
          child: Stack(
            children: [
              Opacity(opacity: 1 - const Interval(0, 0.4).transform(animation.value), child: below),
              Opacity(opacity: const Interval(0.4, 0.9).transform(animation.value), child: above),
            ],
          ),
        ),
      ),
    );
  }
}

/// The white capsule with the magnifying glass. [ring] goes to 1 when the cursor is in it.
class _PillShell extends StatelessWidget {
  const _PillShell({required this.ring, required this.child});

  final double ring;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = ring.clamp(0.0, 1.0);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: pal.surface,
        shape: StadiumBorder(
          side: on == 0
              ? BorderSide.none
              : BorderSide(
                  color: pal.primaryText.withValues(alpha: on),
                  width: 2 * on,
                ),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 18),
          Transform.scale(
            scale: 1 + 0.12 * ring,
            child: Icon(
              Icons.search_rounded,
              size: _beside(context).scale(24),
              color: Color.lerp(pal.muted, pal.primaryText, on),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Pops in as soon as there is something to clear.
class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.shown, required this.onTap});

  final bool shown;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ExcludeFocusTraversal(
    child: Springy(
      target: shown ? 1 : 0,
      spring: shown ? Motion.bouncy : Motion.snappy,
      builder: (context, t, child) => t <= 0.01
          ? const SizedBox(width: 48)
          : Opacity(
              opacity: t.clamp(0, 1),
              child: Transform.rotate(
                angle: (1 - t) * -math.pi / 2,
                child: Transform.scale(scale: t, child: child),
              ),
            ),
      child: Pressable(
        onTap: shown ? onTap : null,
        label: 'Clear',
        shape: const CircleBorder(),
        depth: 0.86,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.sunken),
              child: SizedBox.square(
                dimension: 28,
                child: Icon(Icons.close_rounded, size: 18, color: context.pal.muted),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A hint that quietly changes its last words every few seconds, to show what can be
/// typed: "Search for Dolo 650", "Search for vitamin C". Part of [SearchPill].
class SmoothHint extends StatefulWidget {
  const SmoothHint({super.key, this.lead = '', this.examples = const [], this.style});

  /// Stays in front of every example. Two or three words at most. Large text leaves no
  /// room for both, so then the examples stand alone.
  final String lead;
  final List<String> examples;
  final TextStyle? style;

  @override
  State<SmoothHint> createState() => _SmoothHintState();
}

class _SmoothHintState extends State<SmoothHint> {
  /// How long each example is shown.
  static const _stay = Duration(milliseconds: 3200);

  int _at = 0;
  Timer? _next;

  /// Waits on a timer, as a ticker would draw thousands of frames in which nothing changes.
  void _plan() {
    _next?.cancel();
    final still = Motion.reduced(context) || !TickerMode.valuesOf(context).enabled;
    if (still || widget.examples.length < 2) return;
    _next = Timer.periodic(_stay, (_) => setState(() => _at++));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _plan();
  }

  @override
  void didUpdateWidget(SmoothHint old) {
    super.didUpdateWidget(old);
    if (widget.examples.length != old.examples.length) _plan();
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  String get _example =>
      widget.examples.isEmpty ? '' : widget.examples[_at % widget.examples.length];

  String get _lead => widget.examples.isNotEmpty && MediaQuery.textScalerOf(context).scale(10) > 14
      ? ''
      : widget.lead;

  /// What it says right now.
  String get words => [_lead, _example].where((w) => w.isNotEmpty).join(' ');

  @override
  Widget build(BuildContext context) {
    Text line(String text, {Key? key}) =>
        Text(text, key: key, maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);
    if (widget.examples.isEmpty) return line(widget.lead);
    return Row(
      children: [
        if (_lead.isNotEmpty) line('$_lead '),
        Flexible(
          child: ClipRect(
            // The old words and the new ones move up together, like lines on a drum.
            child: AnimatedSwitcher(
              duration: Motion.slow,
              switchInCurve: Motion.out,
              switchOutCurve: Motion.out.flipped,
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, child) {
                  final away = 1 - animation.value;
                  final up = animation.status == AnimationStatus.reverse ? -away : away;
                  return FractionalTranslation(
                    translation: Offset(0, up),
                    child: Opacity(opacity: animation.value.clamp(0, 1), child: child),
                  );
                },
                child: child,
              ),
              child: line(_example, key: ValueKey(_at)),
            ),
          ),
        ),
      ],
    );
  }
}
