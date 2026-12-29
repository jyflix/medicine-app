import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../common/policies.dart';
import '../../common/tick_mark.dart';

/// The privacy policy and the terms of use, with the tick that says yes to both. The form around it
/// is not complete without that. It never starts out ticked, because a yes counts only when
/// somebody gives it.
class AcceptTerms extends ConsumerStatefulWidget {
  const AcceptTerms({super.key, required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  ConsumerState<AcceptTerms> createState() => _AcceptTermsState();
}

class _AcceptTermsState extends ConsumerState<AcceptTerms> {
  static const _missing = 'Please accept both to go on.';

  late final _terms = TapGestureRecognizer()..onTap = () => _read(openTermsOfUse);
  late final _privacy = TapGestureRecognizer()..onTap = () => _read(openPrivacyPolicy);

  void _read(void Function(BuildContext context, WidgetRef ref) open) {
    Haptics.tap();
    open(context, ref);
  }

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.m,
    children: [
      const PanelGroup(children: [PrivacyRow(), TermsRow()]),
      FormField<bool>(
        initialValue: false,
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        validator: (accepts) => accepts! ? null : _missing,
        builder: (field) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelGroup(children: [_tick(field)]),
            // This has its room from the start. A page that grows after the form has scrolled to its
            // end would leave these words out of sight.
            Visibility(
              visible: field.hasError,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: const FaultNote(_missing),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _tick(FormFieldState<bool> field) {
    final accepts = field.value!;
    final link = TextStyle(
      color: context.pal.primaryText,
      decoration: TextDecoration.underline,
      decorationColor: context.pal.primaryText,
    );
    return MergeSemantics(
      child: Semantics(
        checked: accepts,
        child: Pressable(
          onTap: () {
            field.didChange(!accepts);
            widget.onChanged(!accepts);
          },
          // One thing to tick for a screen reader. The two rows above open the same pages.
          label: 'I accept the terms of use and the privacy policy',
          depth: 0.985,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              spacing: 14,
              children: [
                // As wide as the pictures of the rows above, for as long as these are there.
                SizedBox(
                  width: context.roomy ? 42 : 32,
                  child: Center(child: TickMark(accepts)),
                ),
                Expanded(
                  child: Text.rich(
                    style: context.text.titleMedium,
                    TextSpan(
                      children: [
                        const TextSpan(text: 'I accept the '),
                        TextSpan(text: 'terms of use', style: link, recognizer: _terms),
                        const TextSpan(text: ' and the '),
                        TextSpan(text: 'privacy policy', style: link, recognizer: _privacy),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
