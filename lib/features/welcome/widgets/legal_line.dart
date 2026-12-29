import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/policies.dart';

/// What somebody agrees to by signing in. Both pages open with a tap on their name.
class LegalLine extends ConsumerWidget {
  const LegalLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The server is asked for the pharmacy's own page now, so that it opens at once later.
    ref.watch(privacyUrlProvider);
    final style = context.text.bodySmall!;
    return Column(
      children: [
        Text('By continuing, you agree to the', textAlign: TextAlign.center, style: style),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            _Link('Terms of use', onTap: () => openTermsOfUse(context, ref)),
            Padding(
              padding: _Link.around,
              child: Text('and', style: style),
            ),
            _Link('Privacy policy', onTap: () => openPrivacyPolicy(context, ref)),
          ],
        ),
      ],
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.words, {required this.onTap});

  final String words;
  final VoidCallback onTap;

  /// Close to the line above, with the room for a finger below.
  static const around = EdgeInsets.fromLTRB(3, 2, 3, 22);

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    shape: const RoundedRectangleBorder(borderRadius: Corner.small),
    child: Padding(
      padding: around,
      child: Text(
        words,
        style: context.text.bodySmall!.copyWith(
          color: context.pal.primaryText,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
