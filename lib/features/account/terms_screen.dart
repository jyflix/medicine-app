import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/brand.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import 'widgets/topic.dart';

/// The app's own terms of use, for when whoever publishes it has none on the web. Everybody says yes
/// to them on the page for a new account.
class TermsScreen extends ConsumerWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDemo = ref.watch(backendProvider).isDemo;
    final serverName = ref.watch(settingsProvider.select((s) => s.serverName));
    final name = ref.row(Col.settings, 'shop')?.name ?? serverName;
    return AppPage(
      title: 'Terms of use',
      children: [
        TopicsStart(
          isDemo
              ? 'You are in the demo. Its pharmacy is made up, so nothing is sold and nobody comes '
                    'to your door.\n\nBelow you can read what counts once you use $appName with a '
                    'real pharmacy.'
              : 'This is what you and $name, the pharmacy you are connected to, agree on when you '
                    'use $appName.',
        ),
        const Topic('Your account', [
          (
            'For adults',
            'You need to be 18 or older. You can order for your children and for others you look '
                'after.',
          ),
          (
            'Your details',
            'Give your real name and a mobile number that reaches you. Keep your password to '
                'yourself.',
          ),
          (
            'If you work for the pharmacy',
            'What the app shows you about customers is for your work only. Do not pass it on.',
          ),
          (
            'Leaving',
            'You can delete your account in "Settings" as soon as nothing is open between you and '
                'the pharmacy, such as an order on its way. The pharmacy can block an account that '
                'breaks these terms.',
          ),
        ]),
        Topic('Ordering', [
          (
            'Who sells',
            '${isDemo ? 'The pharmacy named in the app' : name} is the seller. It sets the prices, '
                'packs your order and brings it. $appName only passes your order on.',
          ),
          (
            'When an order counts',
            'Your order is an offer to buy. It counts once the pharmacy accepts it. The pharmacy '
                'can also say no, for example when something has run out or may not be safe for '
                'you.',
          ),
          (
            'Medicines on prescription',
            'You only get them with a valid prescription from a doctor. A pharmacist checks it '
                'before anything is packed.',
          ),
          (
            'Paying',
            'You see the whole bill before you order. You pay with cash, UPI or card when it is at '
                'your door, or from your wallet.',
          ),
          (
            'Changing your mind',
            'You can cancel until the order is packed. Once medicines are delivered, the pharmacy '
                'does not have to take them back. If something is wrong, damaged or missing, tell '
                'the pharmacy. The rights that the law gives you stay as they are.',
          ),
        ]),
        const Topic('Messages and reviews', [
          (
            'What you write',
            'You answer for what you write in messages, reviews and notes, and for the photos you '
                'send.',
          ),
          (
            'What is not allowed',
            'Insults, threats, hate, sexual content, anything illegal, advertising, personal '
                'details of other people, and false statements about medicines.',
          ),
          (
            'What happens to it',
            'None of that is tolerated, and you can report it. The pharmacy takes such reviews '
                'away and blocks whoever does it again.',
          ),
        ]),
        const Topic('Your health', [
          (
            'No medical advice',
            '$appName gives information and reminds you. It is not a medical device, and it does '
                'not replace your doctor or the pharmacist. Ask one of them before you start, stop '
                'or change a medicine.',
          ),
          (
            'Reminders can fail',
            'A phone may be off, silent or empty. Do not rely on it alone for a medicine that you '
                'cannot do without.',
          ),
          (
            'In an emergency',
            'Call your local emergency number. Do not wait for an answer in the app.',
          ),
        ]),
        Text(
          'These terms belong to version $appVersion of $appName.',
          textAlign: TextAlign.center,
          style: context.text.bodySmall,
        ),
      ],
    );
  }
}
