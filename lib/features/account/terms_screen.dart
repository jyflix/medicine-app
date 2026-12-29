import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/brand.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import 'widgets/folds.dart';

/// The app's own terms of use, for when whoever publishes it has none on the web. Everybody says
/// yes to them on the page for a new account.
class TermsScreen extends ConsumerWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDemo = ref.watch(backendProvider).isDemo;
    final serverName = ref.watch(settingsProvider.select((s) => s.serverName));
    final name = ref.row(Col.settings, 'shop')?.name ?? serverName;
    final seller = isDemo ? 'The pharmacy named in the app' : name;
    return AppPage(
      title: 'Terms of use',
      children: [
        ReadFirst(
          icon: Icons.handshake_rounded,
          isDemo
              ? 'This is a demo. Nothing is sold and nobody comes to your door.'
                    '\n\nThe rest is for real pharmacies.'
              : '$seller is the seller. This is what you agree on when you order there with '
                    '$appName.',
        ),
        Folds([
          (icon: Icons.person_rounded, title: 'Your account', child: const Points(_account)),
          (icon: Icons.shopping_bag_rounded, title: 'Orders', child: Points(_orders(seller))),
          (icon: Icons.forum_rounded, title: 'Chats and reviews', child: const Points(_words)),
          (
            icon: Icons.health_and_safety_rounded,
            title: 'Your health',
            child: const Points(_health),
          ),
        ]),
        Text('Version $appVersion', textAlign: TextAlign.center, style: context.text.bodySmall),
      ],
    );
  }

  static const _account = [
    (
      'Age',
      'You have to be 18 or older. You can order for your children and for others you look after.',
    ),
    ('Your details', 'Use your real name and your own mobile number. Keep your password secret.'),
    ('Staff', 'What the app shows you about customers is for your work only. Do not pass it on.'),
    (
      'Delete or block',
      'You can delete your account in "Settings" once nothing is open, such as an order on its '
          'way. The pharmacy can block an account that breaks these terms.',
    ),
  ];

  static List<(String, String)> _orders(String seller) => [
    (
      'Seller',
      '$seller sets the prices, packs your order and brings it. $appName only passes your order '
          'on.',
    ),
    const (
      'When an order counts',
      'Your order is an offer to buy. It counts once the pharmacy accepts it. The pharmacy can '
          'decline, for example when something is out of stock or may not be safe for you.',
    ),
    const (
      'Prescription medicines',
      'Only with a valid prescription from a doctor. A pharmacist checks it before anything is '
          'packed.',
    ),
    const (
      'Payment',
      'You see the whole bill before you order. Pay with cash, UPI or card at your door, or from '
          'your wallet.',
    ),
    const (
      'Cancellations and returns',
      'You can cancel until the order is packed. The pharmacy does not have to take back medicines '
          'that were delivered. If something is wrong, damaged or missing, tell the pharmacy. The '
          'rights that the law gives you stay as they are.',
    ),
  ];

  static const _words = [
    ('What you write', 'You answer for the messages, reviews, notes and photos that you send.'),
    (
      'What is not allowed',
      'Insults, threats, hate, sexual content, anything illegal, advertising, personal details of '
          'other people and false claims about medicines.',
    ),
    (
      'What happens to it',
      'None of that is tolerated, and you can report it. The pharmacy removes such reviews and '
          'blocks whoever does it again.',
    ),
  ];

  static const _health = [
    (
      'No medical advice',
      '$appName gives information and reminds you. It is not a medical device, and it does not '
          'replace your doctor or the pharmacist. Ask one of them before you start, stop or change '
          'a medicine.',
    ),
    (
      'Reminders can fail',
      'A phone may be off, silent or empty. Do not rely on it alone for a medicine that you cannot '
          'do without.',
    ),
    ('Emergency', 'Call your local emergency number. Do not wait for an answer in the app.'),
  ];
}
