import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'legal_line.dart';
import 'rest_of_page.dart';

/// The page of every way to sign in: a picture, "Sign in", the form and the small print.
///
/// The form keeps to the lower end, near the thumb and right above the keyboard. The picture has
/// the room that is left above it, and goes while that is too little.
class SignInFrame extends StatelessWidget {
  const SignInFrame({
    super.key,
    required this.art,
    this.beside,
    this.action,
    required this.children,
  });

  /// Draws the picture. It gets the room that there is.
  final Widget Function(BuildContext context, Size room) art;

  /// Stands right behind the title.
  final Widget? beside;

  /// Stands in the corner at the top.
  final Widget? action;

  /// The form, below the title.
  final List<Widget> children;

  /// Without a keyboard there is always a picture, even if the page has to scroll for it.
  static const _least = 120.0;

  @override
  Widget build(BuildContext context) {
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AppPage(
      actions: [
        // In line with the fields. Round buttons may stand a little further out.
        if (action != null)
          Padding(
            padding: const EdgeInsets.only(right: Gap.s),
            child: action,
          ),
      ],
      slivers: [
        RestOfPage(
          builder: (context, room) => ConstrainedBox(
            constraints: BoxConstraints(minHeight: room.height),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: typing ? 0 : _least),
                      child: _Picture(art),
                    ),
                  ),
                  const SizedBox(height: Gap.xl),
                  Wrap(
                    spacing: Gap.m,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Sign in', style: context.text.displaySmall),
                      ),
                      ?beside,
                    ],
                  ),
                  const SizedBox(height: Gap.l),
                  ...children,
                  const SizedBox(height: Gap.xl),
                  const LegalLine(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// As tall as its place, which it does not ask to be any taller.
class _Picture extends StatelessWidget {
  const _Picture(this.art);

  final Widget Function(BuildContext context, Size room) art;

  /// Nobody would make out anything in a picture that is any lower. It is gone before it gets as
  /// low as a line of text.
  static const _tooLow = 88.0, _gone = 32.0;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) => box.maxHeight < _gone
              ? const SizedBox.shrink()
              : AnimatedOpacity(
                  opacity: box.maxHeight < _tooLow ? 0 : 1,
                  duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
                  child: Center(child: art(context, box.biggest)),
                ),
        ),
      ),
    ],
  );
}
