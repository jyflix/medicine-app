import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../common/policies.dart';
import '../../common/tick_mark.dart';

/// The tick that says yes to the terms of use and the privacy policy. Both open with a tap on their
/// name. The form around it is not complete without that. It never starts out ticked, because a yes
/// counts only when somebody gives it.
class AcceptTerms extends ConsumerStatefulWidget {
  const AcceptTerms({super.key, required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  ConsumerState<AcceptTerms> createState() => _AcceptTermsState();
}

class _AcceptTermsState extends ConsumerState<AcceptTerms> {
  static const _missing = 'Tick the box to continue';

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
  Widget build(BuildContext context) {
    // The server is asked for the pharmacy's own page now, so that it opens at once later.
    ref.watch(privacyUrlProvider);
    return FormField<bool>(
      initialValue: false,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      validator: (accepts) => accepts! ? null : _missing,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tick(field),
          // This has its room from the start. A page that grows after the form has scrolled to its
          // end would leave these words out of sight.
          Visibility(
            visible: field.hasError,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: const Padding(
              padding: EdgeInsets.only(left: Gap.l),
              child: FaultNote(_missing),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tick(FormFieldState<bool> field) {
    final accepts = field.value!;
    void change() {
      field.didChange(!accepts);
      widget.onChanged(!accepts);
    }

    final link = TextStyle(color: context.pal.primaryText, fontWeight: FontWeight.w700);
    return Row(
      children: [
        MergeSemantics(
          child: Semantics(
            checked: accepts,
            child: Pressable(
              onTap: change,
              label: 'I agree to the Terms of use and Privacy policy',
              depth: 0.9,
              child: SizedBox.square(dimension: 48, child: Center(child: TickMark(accepts))),
            ),
          ),
        ),
        const SizedBox(width: Gap.xs),
        Expanded(
          // A tap beside the two names counts for the tick as well.
          child: GestureDetector(
            onTap: change,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.m),
              child: Text.rich(
                style: context.text.bodyMedium,
                TextSpan(
                  children: [
                    const TextSpan(text: 'I agree to the '),
                    TextSpan(text: 'Terms\u00A0of\u00A0use', style: link, recognizer: _terms),
                    const TextSpan(text: ' and\u00A0'),
                    TextSpan(text: 'Privacy\u00A0policy', style: link, recognizer: _privacy),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
