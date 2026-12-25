import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The top of a conversation: the way back, who it is with, and on the right what is needed
/// all the time, always in the same place.
class ChatBar extends StatelessWidget {
  const ChatBar({
    super.key,
    required this.title,
    required this.short,
    this.subtitle = '',
    this.face,
    this.actions = const [],
    this.onTitle,
    this.titleHint,
  });

  final String title, subtitle;

  /// Stands for the [title] when letters are very large: a first name, an order number.
  final String short;

  /// A picture of the other side, 42 wide. Makes way on narrow phones and for large text.
  final Widget? face;

  /// Up to two round buttons.
  final List<Widget> actions;

  /// Opens the page of whoever the title names.
  final VoidCallback? onTitle;
  final String? titleHint;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, scale = MediaQuery.textScalerOf(context).scale(1);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.6,
      child: ColoredBox(
        color: pal.bg,
        child: LayoutBuilder(
          builder: (context, box) {
            final side = math.max(12.0, pageInset(box.maxWidth) - 8);
            final words = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    context.roomy ? title : short,
                    semanticsLabel: title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleLarge,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall,
                  ),
              ],
            );
            final names = Row(
              children: [
                if (face != null && box.maxWidth / scale > 300) ...[
                  ExcludeSemantics(child: face),
                  const SizedBox(width: 10),
                ],
                Expanded(child: words),
              ],
            );
            return Padding(
              padding: EdgeInsets.fromLTRB(side, MediaQuery.paddingOf(context).top + 6, side, 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    if (ModalRoute.canPopOf(context) ?? false)
                      RoundButton(
                        icon: Icons.arrow_back_rounded,
                        label: 'Back',
                        onTap: () => Navigator.maybePop(context),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: onTitle == null
                          ? names
                          : Pressable(
                              onTap: onTitle,
                              depth: 0.98,
                              hint: titleHint,
                              shape: const StadiumBorder(),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: names,
                              ),
                            ),
                    ),
                    for (final action in actions) ...[const SizedBox(width: 4), action],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
